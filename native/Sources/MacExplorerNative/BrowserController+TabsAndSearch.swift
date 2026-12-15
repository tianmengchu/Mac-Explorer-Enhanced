import AppKit
import ExplorerCore
import Quartz

extension BrowserController {
  var canDetachTab: Bool {
    !stopped && !busy && renamingEntry == nil && view.window.map { !ExplorerDialogs.isPresenting(in: $0) && $0.attachedSheet == nil } == true
  }
  @discardableResult
  func detachTab(id: UUID, at point: NSPoint) -> Bool {
    guard canDetachTab, let index = tabs.firstIndex(where: { $0.id == id }), let window = view.window else { return false }
    ExplorerMenu.dismiss()
    if tabs.count == 1 { ApplicationDelegate.position(window, at: point); window.makeKeyAndOrderFront(nil); return true }
    if index == activeTab { rememberLocationState() }
    guard onDetachTab?(tabs[index], point) == true else { return false }
    closeTab(at: index)
    return true
  }
  func adopt(_ tab: BrowserTab) {
    guard !tab.history.isEmpty, tab.history.indices.contains(tab.index) else { return }
    tabs = [tab]; activeTab = 0
    if isViewLoaded { activateCurrentTab() }
    else { prepareLocationState(tab.locationStates[tab.index] ?? BrowserLocationState()); restoreView(tab.directory, touch: true) }
  }
  func openTab(at url: URL) {
    if let desktop { desktop.openFolder(url); return }
    rememberLocationState()
    tabs.append(BrowserTab(history: [url])); activeTab = tabs.count - 1; prepareLocationState(BrowserLocationState()); search.stringValue = ""; searchActive = false; restoreView(directory, touch: true); reload()
    view.layoutSubtreeIfNeeded(); tabsDocument.subviews.last?.scrollToVisible(tabsDocument.subviews.last!.bounds)
  }
  @objc func newTab() { openTab(at: NativeStartLocation.load(defaults).url(home: home, defaults: defaults)) }
  @objc func closeTab() { if desktop != nil { return }; closeTab(at: activeTab) }
  func activateCurrentTab() {
    let idx = tabs[activeTab].index
    let state = tabs[activeTab].locationStates[idx] ?? BrowserLocationState()
    prepareLocationState(state)
    if let record = tabs[activeTab].searchStates[idx] {
      search.stringValue = record.query
      searchFilters = FileSearchFilters(propertyList: record.filters)
      searchBox.filtersActive = !searchFilters.isDefault
      searchBox.update()
      restoreView(directory, touch: true)
      performSearch(recordHistory: false)
    } else {
      search.stringValue = ""; searchActive = false; searchBox.update()
      restoreView(directory, touch: true); reload()
    }
  }
  func closeTab(at index: Int) {
    guard tabs.indices.contains(index) else { return }
    if tabs.count == 1 {
      if isSecondaryPane { parentBrowser?.setDualPane(false); return }
      view.window?.close(); return
    }
    let wasActive = index == activeTab
    rememberLocationState()
    tabs.remove(at: index)
    if index < activeTab || wasActive { activeTab = max(0, activeTab - 1) }
    if wasActive { activateCurrentTab() } else { rebuildTabs() }
  }
  func switchTab(to index: Int) {
    guard tabs.indices.contains(index), index != activeTab else { return }
    rememberLocationState(); activeTab = index
    activateCurrentTab()
  }
  @objc func back() { travelHistory(-1) }
  @objc func forward() { travelHistory(1) }
  @objc func up() { navigate(to: directory.deletingLastPathComponent()) }
  @objc func focusAddress() { if let desktop { desktop.openFolder(directory); return }; addressBar._SetFocusAndEditMode() }
  @objc func focusSearch() { if let desktop { desktop.openFolder(directory); return }; view.window?.makeFirstResponder(search); search.selectText(nil) }
  func openAddressDestination(_ destination: AddressDestination) throws {
    switch destination {
    case .location(let url):
      navigate(to: url)
    case .mountedShare(let url, let address):
      rememberServer(address)
      navigate(to: url)
    case .item(let url):
      if NativeArchives.isArchive(url), let window = view.window {
        NativeArchiveWindow.present(archive: url, parent: window) { [weak self] in self?.acceptExternalResult($0) }
      } else if !NSWorkspace.shared.open(url) {
        throw NativeNetwork.failure("无法打开此项目。")
      }
    }
  }

  @objc func toggleHidden() { showHidden.toggle(); defaults.set(showHidden, forKey: "showHidden"); addressBar.showHidden = showHidden; recompute(); for path in expanded { readFolderChildren(URL(fileURLWithPath: path)) }; rebuildSidebar() }
  @objc func selectAllFiles() { selectionManager.SelectionChange(.all) }
  @objc func openSelected() {
    guard let entry = selectedEntries().first, selectedPaths.count == 1 else { return }
    if entry.isDirectory && !entry.isPackage { navigate(to: entry.url) }
    else if NativeArchives.isArchive(entry.url), let window = view.window { NativeArchiveWindow.present(archive: entry.url, parent: window) { [weak self] in self?.acceptExternalResult($0) } }
    else { NSWorkspace.shared.open(entry.url) }
  }
  @objc func revealSelected() { NSWorkspace.shared.activateFileViewerSelecting(selectedEntries().map(\.url)) }
  @objc func copyPaths() { let paths = selectedEntries().map { $0.url.path }; guard !paths.isEmpty else { return }; filePasteboard.clearContents(); filePasteboard.setString(paths.joined(separator: "\n"), forType: .string) }
  @objc func previewSelected() { previewURLs = selectedEntries().map { $0.url as NSURL }; guard !previewURLs.isEmpty, let panel = QLPreviewPanel.shared() else { return }; panel.makeKeyAndOrderFront(nil); panel.reloadData() }
  override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { !previewURLs.isEmpty }
  override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = self; panel.delegate = self }
  override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { panel.dataSource = nil; panel.delegate = nil }
  func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewURLs.count }
  func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { previewURLs[index] }

  func clearActiveSearch() {
    let cur = tabs[activeTab].index
    if tabs[activeTab].searchStates[cur] != nil {
      if cur > 0, tabs[activeTab].searchStates[cur - 1] == nil, sameLocation(tabs[activeTab].history[cur - 1], directory) {
        travelHistory(-1)
        return
      }
      tabs[activeTab].searchStates.removeValue(forKey: cur)
    }
    searchActive = false
    reload()
  }

  func performSearch(recordHistory: Bool = true) {
    if !directory.isFileURL { specialView.filter(search.stringValue); return }
    let query = search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty || !searchFilters.isDefault else {
      clearActiveSearch(); return
    }
    let record = BrowserSearchRecord(query: query, filters: searchFilters.propertyList)
    if recordHistory {
      let cur = tabs[activeTab].index
      if tabs[activeTab].searchStates[cur] == nil {
        rememberLocationState()
        tabs[activeTab].history = Array(tabs[activeTab].history.prefix(cur + 1)) + [directory]
        tabs[activeTab].locationStates = tabs[activeTab].locationStates.filter { $0.key <= cur }
        tabs[activeTab].searchStates = tabs[activeTab].searchStates.filter { $0.key <= cur }
        tabs[activeTab].index = tabs[activeTab].history.count - 1
      }
      tabs[activeTab].searchStates[tabs[activeTab].index] = record
      pendingLocationState = nil
    }
    directoryWatcher.stop(); automaticRead?.cancel(); automaticRead = nil; refreshWork?.cancel(); refreshWork = nil; refreshPending = false
    generation += 1; queryGeneration += 1; loadTask?.cancel(); queryTask?.cancel(); searchTask?.cancel()
    let token = generation, target = directory, hidden = showHidden
    let mode = FileSearchMode(rawValue: defaults.string(forKey: "searchMode") ?? "") ?? .text, filters = searchFilters
    loading = true; loadingReplacesContents = true; lastError = nil; snapshot = nil; entries = []; searchActive = true
    if recordHistory { selectedPaths = [] }
    addressBar.homeDirectory = home
    addressBar.SetNavigationState(AddressNavigationState(location: target, title: target.isFileURL ? nil : locationLabel(target), tab: tabs[activeTab].id))
    backButton.isEnabled = tabs[activeTab].index > 0; forwardButton.isEnabled = tabs[activeTab].index + 1 < tabs[activeTab].history.count; upButton.isEnabled = target.path != "/"
    rebuildTabs(); render()
    let task = Task.detached(priority: .userInitiated) { try FileSearch.search(in: target, query: query, showHidden: hidden, mode: mode, filters: filters) }; searchTask = task
    Task { @MainActor [weak self] in
      do { let result = try await task.value; guard let self, self.generation == token else { return }; self.snapshot = DirectorySnapshot(directory: target, entries: result.entries, skippedCount: result.skipped, elapsedMilliseconds: 0); self.message = result.truncated ? NL("已达到搜索上限") : ""; self.recompute() }
      catch { guard let self, self.generation == token else { return }; self.loading = false; self.lastError = self.errorMessage(error); self.render() }
    }
  }

  func showSearchFilters() {
    guard view.window != nil else { return }
    func set(_ update: (inout FileSearchFilters) -> Void) {
      update(&searchFilters); defaults.set(searchFilters.propertyList, forKey: "searchFilters"); searchBox.filtersActive = !searchFilters.isDefault
      if !search.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !searchFilters.isDefault { performSearch() } else { searchActive = false; reload() }
    }
    func choices<T: CaseIterable & RawRepresentable>(_ values: T.AllCases, title: (T) -> String, selected: T, update: @escaping (T) -> Void) -> [ExplorerMenuItem] where T.RawValue == String {
      values.map { value in ExplorerMenuItem(title: title(value), checked: value == selected, radio: true, action: { update(value) }) }
    }
    let scope = choices(FileSearchScope.allCases, title: { $0 == .descendants ? NL("包含子文件夹") : NL("当前文件夹") }, selected: searchFilters.scope) { value in set { $0.scope = value } }
    let kinds = choices(FileSearchKind.allCases, title: { value in [FileSearchKind.any: NL("所有项目"), .file: NL("文件"), .folder: NL("文件夹"), .image: NL("图像"), .video: NL("视频"), .document: NL("文档"), .archive: NL("压缩文件")][value]! }, selected: searchFilters.kind) { value in set { $0.kind = value } }
    let dates = choices(FileSearchDate.allCases, title: { value in [FileSearchDate.any: NL("任意时间"), .today: NL("今天"), .week: NL("最近 7 天"), .month: NL("最近 30 天")][value]! }, selected: searchFilters.date) { value in set { $0.date = value } }
    let sizes = choices(FileSearchSize.allCases, title: { value in [FileSearchSize.any: NL("任意大小"), .empty: NL("空文件"), .small: NL("小于 10 MB"), .medium: NL("10–100 MB"), .large: NL("大于 100 MB")][value]! }, selected: searchFilters.size) { value in set { $0.size = value } }
    let tagTitle = searchFilters.tag.isEmpty ? NL("Finder 标签…") : NL("Finder 标签：{0}", searchFilters.tag)
    let items = [
      ExplorerMenuItem(title: NL("搜索范围"), icon: "folder", children: scope),
      ExplorerMenuItem(title: NL("类型"), icon: "document", children: kinds),
      ExplorerMenuItem(title: NL("修改日期"), icon: "sort", children: dates),
      ExplorerMenuItem(title: NL("大小"), icon: "document", children: sizes),
      ExplorerMenuItem(title: NL("包含文件内容"), checked: searchFilters.searchContent, action: { set { $0.searchContent.toggle() } }),
      ExplorerMenuItem(title: tagTitle, icon: "tag", action: { [weak self] in self?.editSearchTag() }),
      ExplorerMenuItem(title: NL("清除筛选"), icon: "close", enabled: !searchFilters.isDefault, divider: true, action: { set { $0 = FileSearchFilters() } })
    ]
    ExplorerMenu.present(items, below: searchBox)
  }

  func editSearchTag() {
    guard let window = view.window else { return }
    ExplorerDialogs.searchTag(in: window, initial: searchFilters.tag) { [weak self] tag in
      guard let self else { return }; self.searchFilters.tag = tag
      self.defaults.set(self.searchFilters.propertyList, forKey: "searchFilters"); self.searchBox.filtersActive = !self.searchFilters.isDefault
      self.performSearch()
    }
  }

}

extension BrowserController {
  func changeLanguage(_ mode: String) { onLanguageChange?(mode) }
  func copySession(from source: BrowserController) {
    source.rememberLocationState()
    tabs = source.tabs; activeTab = source.activeTab; home = source.home
    prepareLocationState(tabs[activeTab].locationStates[tabs[activeTab].index] ?? BrowserLocationState())
    testTrashDirectory = source.testTrashDirectory; filePasteboard = source.filePasteboard
    undoChanges = source.undoChanges; redoChanges = source.redoChanges; paneMode = source.paneMode; operationError = source.operationError
    restoreView(directory)
  }
}



struct ExternalOpenGroup {
  let directory: URL
  var selection: [URL] = []

  var initialTab: BrowserTab {
    BrowserTab(history: [directory.standardizedFileURL], locationStates: [0: locationState()])
  }

  func locationState(preserving state: BrowserLocationState = BrowserLocationState()) -> BrowserLocationState {
    let parent = directory.standardizedFileURL
    let paths = selection.map { parent.appendingPathComponent($0.lastPathComponent).path }
    guard let first = paths.first else { return state }
    var state = state
    state.requestedPaths = Set(paths); state.revealPath = first
    return state
  }
}

extension BrowserController {
  // Files sharing a folder stay together in one tab; a folder opens on its own.
  // Packages such as .app bundles behave as files: reveals must not enter them.
  static func externalGroups(_ urls: [URL]) -> (groups: [ExternalOpenGroup], unavailable: Int) {
    var groups: [ExternalOpenGroup] = [], unavailable = 0
    for url in urls {
      guard url.isFileURL, !url.path.contains("\0"), let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else { unavailable += 1; continue }
      if values.isDirectory == true && values.isPackage != true { groups.append(ExternalOpenGroup(directory: url)); continue }
      let parent = url.deletingLastPathComponent()
      if let index = groups.firstIndex(where: { !$0.selection.isEmpty && $0.directory.path == parent.path }) { groups[index].selection.append(url) }
      else { groups.append(ExternalOpenGroup(directory: parent, selection: [url])) }
    }
    return (groups, unavailable)
  }
  func openExternal(_ group: ExternalOpenGroup) {
    navigate(to: group.directory)
    guard !group.selection.isEmpty else { return }
    // Replaces the state navigate prepared, which would otherwise reveal the previous folder.
    let state = group.locationState(preserving: pendingLocationState ?? BrowserLocationState())
    tabs[activeTab].locationStates[tabs[activeTab].index] = state
    prepareLocationState(state)
  }
  func reportUnavailableExternalItems() { operationError = NL("项目不存在或无法访问"); render() }
}


extension BrowserController {
  func savedTabs() -> [NativeSavedTab] {
    rememberLocationState()
    return tabs.map { tab in
      let state = tab.locationStates[tab.index]
      let searchRecord = tab.searchStates[tab.index]
      let selected = state?.savedSelectedPaths ?? (state?.requestedPaths.map { Array($0) } ?? [])
      return NativeSavedTab(
        history: tab.history.map(\.absoluteString),
        index: tab.index,
        selectedPaths: selected,
        scrollX: Double(state?.origin.x ?? 0),
        scrollY: Double(state?.origin.y ?? 0),
        layout: state?.layout ?? "",
        anchor: state?.anchor,
        searchQuery: searchRecord?.query,
        searchFilters: searchRecord?.filters
      )
    }
  }

  func restoreSavedTabs(_ saved: [NativeSavedTab], activeIndex: Int) {
    var restoredTabs: [BrowserTab] = []
    for item in saved {
      let urls = item.history.compactMap(NativeSessions.validLocation)
      guard !urls.isEmpty else { continue }
      let idx = max(0, min(item.index, urls.count - 1))
      var tab = BrowserTab(history: urls, index: idx)
      var loc = BrowserLocationState()
      if !item.selectedPaths.isEmpty { loc.requestedPaths = Set(item.selectedPaths) }
      loc.origin = NSPoint(x: item.scrollX, y: item.scrollY)
      loc.layout = item.layout
      loc.anchor = item.anchor
      tab.locationStates[idx] = loc
      if let q = item.searchQuery, !q.isEmpty || (item.searchFilters != nil && !FileSearchFilters(propertyList: item.searchFilters).isDefault) {
        tab.searchStates[idx] = BrowserSearchRecord(query: q, filters: item.searchFilters ?? [:])
      }
      restoredTabs.append(tab)
    }
    guard !restoredTabs.isEmpty else { return }
    tabs = restoredTabs
    activeTab = max(0, min(activeIndex, tabs.count - 1))
    activateCurrentTab()
  }

  func restoreSession(_ windowState: NativeSavedWindow) {
    if let saved = windowState.tabs, !saved.isEmpty {
      restoreSavedTabs(saved, activeIndex: windowState.activeTab ?? 0)
    } else {
      restoreLocations(windowState.locations)
    }
    if windowState.dualPane == true, !isSecondaryPane, desktop == nil {
      let ratio = windowState.dualPaneRatio.map { CGFloat($0) }
      let initialSecondary = windowState.secondaryTabs?.first?.history.first.flatMap(NativeSessions.validLocation)
      setDualPane(true, initialURL: initialSecondary, savedTabs: windowState.secondaryTabs, savedActiveTab: windowState.secondaryActiveTab, ratio: ratio)
    }
  }

  func restoreLocations(_ locations: [String]) {
    var seen = Set<String>()
    let urls = [home] + locations.compactMap(NativeSessions.validLocation).filter { $0 != home }
    tabs = urls.filter { seen.insert($0.absoluteString).inserted }.map { BrowserTab(history: [$0]) }
    activeTab = 0; prepareLocationState(BrowserLocationState()); restoreView(home, touch: true)
    if isViewLoaded { reload() }
  }
}
