import AppKit
import ExplorerCore
import Quartz

extension BrowserController {
  func chooseDirectory() { guard let window = view.window else { return }; let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.beginSheetModal(for: window) { [weak self] result in if result == .OK, let url = panel.url { self?.navigate(to: url) } } }
  func editFinderTags() {
    let urls = selectedEntries().map(\.url)
    guard !busy, !urls.isEmpty, let window = view.window else { return }
    Task { @MainActor [weak self] in
      let initial = (try? await Task.detached(priority: .utility) { try FinderTags.commonNames(in: urls) }.value) ?? []
      guard let self else { return }
      ExplorerDialogs.finderTags(in: window, initial: initial, count: urls.count) { [weak self] names in
        self?.runAsyncOperation(recordUndo: false, selectResults: false) {
          await Task.detached(priority: .utility) { FinderTags.set(names, on: urls, replacing: initial) }.value
        }
      }
    }
  }
  func askName(title: String, value: String, completion: @escaping (String) -> Void) {
    guard let window = view.window else { return }
    ExplorerDialogs.name(in: window, title: title, value: value, submit: completion)
  }
  func createEntry(directory isDirectory: Bool) { createEntry(kind: isDirectory ? "folder" : "txt") }
  func createEntry(kind: String) {
    guard !busy, writable else { return }
    let stem = ["folder": NL("新建文件夹"), "txt": NL("新建文本文档"), "docx": NL("新建 Word 文档"), "xlsx": NL("新建 Excel 工作簿"), "pptx": NL("新建 PowerPoint 演示文稿")][kind] ?? NL("新建文本文档")
    let suffix = kind == "folder" ? "" : "." + kind, parent = directory
    let names = Set((snapshot?.entries ?? entries).map(\.name)); var name = stem + suffix; var number = 2
    while names.contains(name) { name = "\(stem) (\(number))\(suffix)"; number += 1 }
    let template = ["docx", "xlsx", "pptx"].contains(kind) ? Bundle.main.url(forResource: "blank", withExtension: kind, subdirectory: "templates") : nil
    if ["docx", "xlsx", "pptx"].contains(kind) && template == nil { lastError = NL("文档模板不可用"); render(); return }
    let destinationName = name
    runSingle(beginRename: true) { try FileActions.create(in: parent, name: destinationName, directory: kind == "folder", template: template) }
  }
  func renameSelected() {
    guard !busy, !viewingTrash, let entry = selectedEntries().first, selectedPaths.count == 1, let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
    guard let index = displayRows.firstIndex(where: { $0.entry == index }) else { return }
    cancelInlineRename()
    let field: NSTextField?
    if mode == .details {
      let nameColumn = table.column(withIdentifier: .init("name"))
      table.scrollRowToVisible(index); table.scrollColumnToVisible(nameColumn); field = (table.view(atColumn: nameColumn, row: index, makeIfNecessary: true) as? NameCell)?.nameLabel
    } else {
      let path = IndexPath(item: index, section: 0)
      collection.scrollToItems(at: [path], scrollPosition: .top); collection.layoutSubtreeIfNeeded()
      field = (collection.item(at: path) as? IconItem)?.nameLabel
    }
    guard let field else { return }
    renamingEntry = entry; renameField = field; field.identifier = NSUserInterfaceItemIdentifier(entry.id)
    field.stringValue = entry.name; field.isEditable = true; field.isSelectable = true; field.isBordered = true; field.drawsBackground = true; field.backgroundColor = ExplorerPalette.surface; field.textColor = ExplorerPalette.text; field.focusRingType = .none
    field.cell?.usesSingleLineMode = true
    field.delegate = self; field.target = self; field.action = #selector(commitInlineRename)
    field.superview?.needsLayout = true; field.superview?.layoutSubtreeIfNeeded()
    view.window?.makeFirstResponder(field)
    let stem = entry.isDirectory || entry.url.pathExtension.isEmpty ? entry.name : entry.url.deletingPathExtension().lastPathComponent
    if let editor = field.currentEditor() as? NSTextView {
      editor.setSelectedRange(NSRange(location: 0, length: (stem as NSString).length))
    }
  }
  func batchRenameSelected() {
    guard !busy, !viewingTrash, let window = view.window else { return }
    let sources = selectedEntries().map(\.url)
    guard sources.count >= 2 else { return }
    ExplorerDialogs.batchRename(in: window, sources: sources) { [weak self] options in
      Task { [weak self] in
        let result = await Task.detached { Result { try FileActions.batchRenameConflicts(sources, options: options) } }.value
        guard case .success(let conflicts) = result else {
          if case .failure(let error) = result { self?.operationError = error.localizedDescription; self?.render() }; return
        }
        guard let self else { return }
        if conflicts.isEmpty {
          self.runOperation { FileActions.batchRename(sources, options: options) }
          return
        }
        ExplorerDialogs.batchRenameCollision(in: window, conflicts: conflicts) { [weak self] in
          self?.runOperation { FileActions.batchRename(sources, options: options, collisionPolicy: .keepBoth) }
        }
      }
    }
  }
  func cancelInlineRename() {
    guard let field = renameField else { renamingEntry = nil; return }
    renamingEntry = nil; renameField = nil; field.delegate = nil; field.target = nil; field.action = nil
    field.abortEditing(); field.cell?.usesSingleLineMode = false; field.isEditable = false; field.isSelectable = false; field.isBordered = false; field.drawsBackground = false; field.superview?.needsLayout = true
  }
  @objc func commitInlineRename() {
    guard let entry = renamingEntry, let field = renameField, field.identifier?.rawValue == entry.id else { cancelInlineRename(); return }
    let name = field.stringValue
    cancelInlineRename(); view.window?.makeFirstResponder(mode == .details ? table : collection)
    guard name != entry.name else { render(); return }
    runSingle { try FileActions.rename(entry.url, to: name) }
  }
  func controlTextDidEndEditing(_ notification: Notification) {
    if let field = notification.object as? NSTextField, field === renameField { commitInlineRename() }
  }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
    if control === renameField && commandSelector == #selector(NSResponder.cancelOperation(_:)) { cancelInlineRename(); render(); view.window?.makeFirstResponder(mode == .details ? table : collection); return true }
    return false
  }
  func readClipboard() {
    guard filePasteboard.changeCount != clipboardChange else { return }
    clipboard = (filePasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    isCut = false
    if let data = filePasteboard.data(forType: Self.filesType), data.count <= 4 * 1024 * 1024,
       let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let paths = payload["paths"] as? [String], paths == clipboard.map(\.path), payload["cut"] as? Bool == true { isCut = true }
    clipboardChange = filePasteboard.changeCount
  }
  func writeClipboard() {
    filePasteboard.clearContents()
    if !clipboard.isEmpty {
      filePasteboard.writeObjects(clipboard as [NSURL])
      if let data = try? JSONSerialization.data(withJSONObject: ["paths": clipboard.map(\.path), "cut": isCut]) { filePasteboard.setData(data, forType: Self.filesType) }
    }
    clipboardChange = filePasteboard.changeCount
  }
  func copySelection(cut: Bool) {
    let sources = selectedEntries().map(\.url); guard !sources.isEmpty, !cut || !viewingTrash else { return }
    clipboard = sources; isCut = cut; writeClipboard(); render()
  }
  func pasteFiles() {
    guard !busy, writable else { return }; readClipboard()
    let sources = clipboard, target = directory, move = isCut, version = clipboardChange
    guard !sources.isEmpty else { return }
    runFileTransfer(sources, to: target, move: move, completion: { [weak self] result in
      guard let self, move, self.clipboardChange == version else { return }
      let moved = Set((result.consumedMoveSources + result.succeeded.filter { sources.contains($0) }).map(\.path))
      self.clipboard.removeAll { moved.contains($0.path) }; if self.clipboard.isEmpty { self.isCut = false }
      if self.filePasteboard.changeCount == version { self.writeClipboard() }
    })
  }
#if EXPLORER_DELETION_TESTS
  var prepareDeletionItems: @Sendable ([URL]) throws -> [PreparedDeletion] = PreparedDeletion.prepare
#endif
  func networkRows(in rows: IndexSet) -> IndexSet {
    guard !rows.isEmpty else { return [] }
    let networkLocation = deletionNetworkLocation ?? NativeFileFailure.networkLocationSnapshot()
    return IndexSet(rows.filter { row in entryIndex(at: row).map { networkLocation(entries[$0].url) == true } ?? false })
  }
  func updateHiddenNetwork() {
    guard !selectedHiddenEntries.isEmpty else { selectedHiddenNetwork = false; return }
    let networkLocation = deletionNetworkLocation ?? NativeFileFailure.networkLocationSnapshot()
    selectedHiddenNetwork = selectedHiddenEntries.contains { networkLocation(entries[$0].url) == true }
  }
  var networkDeletionHint: Bool { selectedHiddenNetwork || !selectedNetworkRows.isEmpty }
  var deletionTitle: String { NL("删除") }
  func trashSelected() {
    let sources = selectedEntries().map(\.url)
    guard !busy, !sources.isEmpty, !viewingTrash, let window = view.window else { return }
    let origin = tabs[activeTab].id, originDirectory = directory
    let perform: ([PreparedDeletion]) -> Void = { [weak self, weak window] plans in
      guard let self, let window else { return }
      self.readClipboard(); let version = self.clipboardChange
      let store = self.trashStore, cloud = self.cloudDrive, testTrash = self.testTrashDirectory
      var removed = Set<String>()
      self.runAsyncOperation(selectResults: false, completion: { [weak self] result in
        guard let self else { return }
        if self.clipboardChange == version, self.filePasteboard.changeCount == version {
          self.clipboard.removeAll { removed.contains($0.path) }
          if self.clipboard.isEmpty { self.isCut = false }
          if !removed.isEmpty { self.writeClipboard() }
        }
        if let index = self.tabs.firstIndex(where: { $0.id == origin }), self.tabs[index].directory == originDirectory {
          self.recordOperationSelection(Set(sources.filter { !removed.contains($0.path) }.map(\.path)), tab: index)
        }
      }) {
        var succeeded: [URL] = [], errors: [String] = [], changes: [FileActionChange] = []
        for plan in plans {
          let source = plan.source
          do {
            let actual = try await Task.detached { try plan.validateForRecycle() }.value
            let trashed: URL
            if let testTrash {
              let result = await Task.detached { FileActions.trash([actual], testTrash: testTrash) }.value
              guard let change = result.changes.first else { throw NSError(domain: "NativeRecycle", code: 1, userInfo: [NSLocalizedDescriptionKey: result.errors.joined(separator: "\n")]) }
              trashed = change.destination
            } else { trashed = try await self.recycleItem(actual, cloud, window) }
            changes.append(FileActionChange(source: source, destination: trashed, kind: .trash)); succeeded.append(trashed); removed.insert(source.path)
            do { try store.remember(trashed, original: actual) } catch { errors.append(NL("文件已移入回收站，但无法保存原位置。请使用“还原到…”恢复。")) }
          } catch {
            let described = NativeFileFailure.deletion(error, at: source, volume: plan.volume)
            self.needsFullDiskAccess = described.offersPrivacySettings
            let message = described.message
            errors.append(message.contains(source.lastPathComponent) ? message : message + "：" + source.lastPathComponent)
            if error is CancellationError || (error as NSError).code == NSUserCancelledError { break }
          }
        }
        return FileActionResult(succeeded: succeeded, errors: errors, changes: changes)
      }
    }
#if EXPLORER_DELETION_TESTS
    let prepare = prepareDeletionItems
#else
    let prepare: @Sendable ([URL]) throws -> [PreparedDeletion] = { try PreparedDeletion.prepare($0) }
#endif
    busy = true; operationError = nil; needsFullDiskAccess = false; updateStatus()
    Task { @MainActor [weak self, weak window] in
      do {
        let plans = try await Task.detached { try prepare(sources) }.value
        guard plans.allSatisfy({ $0.volume == .local }) else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOTSUP), userInfo: [NSLocalizedDescriptionKey: NL("暂不支持删除网络项目。")]) }
        guard let self else { return }; self.busy = false
        guard let window, !self.stopped, self.tabs[self.activeTab].id == origin, self.directory == originDirectory else { self.updateStatus(); return }
        self.updateStatus()
        if self.defaults.bool(forKey: "skipTrashConfirmation") { perform(plans) }
        else { ExplorerDialogs.confirm(in: window, title: NL("移到回收站"), detail: NL("将 {0} 个项目移到回收站？", sources.count), confirmTitle: NL("移到回收站"), remember: { [weak self] in self?.defaults.set($0, forKey: "skipTrashConfirmation") }) { perform(plans) } }
      } catch {
        guard let self else { return }; self.busy = false
        let e = error as NSError
        if e.domain == NSPOSIXErrorDomain && e.code == Int(ENXIO) { self.operationError = NL("无法确认删除目标所在的文件系统，已停止。") }
        else if e.domain == NSPOSIXErrorDomain && e.code == Int(E2BIG) { self.operationError = NL("所选项目过多或文件夹过大，已停止删除。") }
        else if e.domain == NSPOSIXErrorDomain && e.code == Int(ELOOP) { self.operationError = NL("目录过深，已停止删除。") }
        else { let described = NativeFileFailure.deletion(error, at: sources.first, volume: nil); self.needsFullDiskAccess = described.offersPrivacySettings; self.operationError = described.message }
        self.render()
      }
    }
  }
  func recordChanges(_ changes: [FileActionChange]) {
    guard !changes.isEmpty else { return }
    redoChanges.removeAll(); undoChanges.append(changes)
    if undoChanges.count > 100 { undoChanges.removeFirst(undoChanges.count - 100) }
  }
  @objc func undo(_ sender: Any?) {
    if let editor = NSApp.keyWindow?.firstResponder as? NSTextView { if editor.undoManager?.canUndo == true { editor.undoManager?.undo() }; return }
    undoFiles()
  }
  @objc func redo(_ sender: Any?) {
    if let editor = NSApp.keyWindow?.firstResponder as? NSTextView { if editor.undoManager?.canRedo == true { editor.undoManager?.redo() }; return }
    redoFiles()
  }
  @objc func undoFiles() { replayHistory(redo: false) }
  @objc func redoFiles() { replayHistory(redo: true) }
  func replayHistory(redo: Bool) {
    guard !busy, view.window.map({ !ExplorerDialogs.isPresenting(in: $0) && $0.attachedSheet == nil }) == true else { return }
    guard let changes = redo ? redoChanges.popLast() : undoChanges.popLast() else { return }
    let testTrash = testTrashDirectory
    runTransferOperation(recordUndo: false, completion: { [weak self] result in
      guard let self else { return }
      // Replaying the recorded inverse restores the same object. It never recopies
      // a possibly changed original source or overwrites a newly occupied path.
      if !result.changes.isEmpty {
        if redo { self.undoChanges.append(result.changes) } else { self.redoChanges.append(result.changes) }
      }
      let completed = Set((result.changes.compactMap(\.source) + result.succeeded + result.consumedMoveSources).map(\.path))
      let remaining = changes.filter { !completed.contains($0.destination.path) }
      if !remaining.isEmpty {
        if redo { self.redoChanges.append(remaining) } else { self.undoChanges.append(remaining) }
      }
    }) { control in FileActions.undo(changes, testTrash: testTrash, control: control) }
  }
  func runSingle(beginRename: Bool = false, _ operation: @escaping @Sendable () throws -> FileActionChange) {
    guard !busy else { return }; busy = true; operationError = nil; needsFullDiskAccess = false; message = NL("正在处理…"); updateStatus()
    let origin = tabs[activeTab].id, originDirectory = directory
    Task { @MainActor [weak self] in
      do {
        let change = try await Task.detached { try operation() }.value; guard let self else { return }
        self.recordChanges([change]); self.message = NL("已完成"); self.busy = false
        if let index = self.tabs.firstIndex(where: { $0.id == origin }), self.tabs[index].directory == originDirectory { self.recordOperationSelection([change.destination.path], tab: index) }
        if self.tabs[self.activeTab].id == origin && self.directory == originDirectory { self.pendingRename = beginRename ? change.destination.path : nil; self.reload() } else { self.updateStatus() }
      }
      catch { self?.busy = false; self?.operationError = self?.errorMessage(error); self?.message = ""; self?.render() }
    }
  }
  func runOperation(recordUndo: Bool = true, completion: ((FileActionResult) -> Void)? = nil, _ operation: @escaping @Sendable () -> FileActionResult) {
    runAsyncOperation(recordUndo: recordUndo, completion: completion) { await Task.detached { operation() }.value }
  }
  func runAsyncOperation(recordUndo: Bool = true, selectResults: Bool = true, completion: ((FileActionResult) -> Void)? = nil, _ operation: @escaping () async -> FileActionResult) {
    guard !busy else { return }; busy = true; operationError = nil; needsFullDiskAccess = false; message = NL("正在处理…"); updateStatus()
    let origin = tabs[activeTab].id, originDirectory = directory
    Task { @MainActor [weak self] in
      let result = await operation(); guard let self else { return }
      if recordUndo { self.recordChanges(result.changes) }
      completion?(result)
      self.operationError = result.errors.isEmpty ? nil : result.errors.joined(separator: "\n")
      self.busy = false; self.message = result.errors.isEmpty ? (result.transfers.contains { $0.method == .serverSideCopy } ? NL("已完成（服务端复制）") : NL("已完成")) : result.errors.prefix(2).joined(separator: "；")
      if selectResults, let index = self.tabs.firstIndex(where: { $0.id == origin }), self.tabs[index].directory == originDirectory { self.recordOperationSelection(Set(result.succeeded.map(\.path)), tab: index) }
      if self.tabs[self.activeTab].id == origin && self.directory == originDirectory { self.reload() } else { self.updateStatus() }
    }
  }
  func sendAirDrop() { let urls = selectedEntries().map(\.url); guard !urls.isEmpty else { return }; NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls) }
  func openTerminal(at url: URL? = nil) {
    let selected = selectedEntries(); let target = url ?? (selected.count == 1 && selected[0].isDirectory ? selected[0].url : directory)
    do {
      let request = try NativeTerminal.request(directory: target, selected: defaults.string(forKey: NativeTerminal.preferenceKey) ?? "", custom: NativeTerminal.savedApplication(in: defaults))
      NSWorkspace.shared.open([request.directory], withApplicationAt: request.application, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
        if let error { DispatchQueue.main.async { self?.lastError = error.localizedDescription; self?.render() } }
      }
    } catch { lastError = error.localizedDescription; render() }
  }
  func openSystemLocation(_ name: String) {
    if name == "airdrop" { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app")) }
    else { askName(title: NL("连接服务器"), value: "smb://") { [weak self] value in self?.connectServer(value) } }
  }
  func connectServer(_ address: String) {
    guard !busy else { return }
    Task { @MainActor [weak self] in
      do { if let destination = try await NativeNetwork.shared.connection(address) { self?.rememberServer(address); self?.navigate(to: destination) } }
      catch { self?.operationError = error.localizedDescription; self?.render() }
    }
  }
  func rememberServer(_ input: String) {
    guard let url = try? NativeNetwork.validate(input) else { return }
    let address = url.absoluteString
    var addresses = (defaults.stringArray(forKey: "recentSMBServers") ?? []).compactMap { try? NativeNetwork.validate($0).absoluteString }
    addresses.removeAll { $0 == address }
    addresses.insert(address, at: 0)
    defaults.set(Array(addresses.prefix(20)), forKey: "recentSMBServers")
  }
  func reconnectSavedServers() {
    guard defaults.bool(forKey: "autoReconnectSMB"), reconnectTask == nil, !stopped else { return }
    let addresses = (defaults.stringArray(forKey: "recentSMBServers") ?? []).prefix(20)
      .compactMap { try? NativeNetwork.validate($0).absoluteString }
    let connect = reconnectServer
    reconnectTask = Task { @MainActor [weak self] in
      for address in addresses {
        guard !Task.isCancelled, self?.stopped == false, self?.defaults.bool(forKey: "autoReconnectSMB") == true else { break }
        do {
          if try await connect(address) != nil, !Task.isCancelled { self?.rebuildSidebar() }
        } catch { /* Keep the saved address for the next launch; network may be offline. */ }
      }
      self?.reconnectTask = nil
    }
  }
  func ejectVolume(_ url: URL) {
    guard !busy, !stopped, ejectingVolumes.insert(url.path).inserted else { return }
    updateStatus()
    Task { @MainActor [weak self] in
      do {
        _ = try await Task.detached { try NativeVolumes.eject(url) }.value
        guard let self, !self.stopped else { return }
        self.ejectingVolumes.remove(url.path); self.rebuildSidebar()
        if self.directory.isFileURL && (self.directory.path == url.path || self.directory.path.hasPrefix(url.path + "/")) { self.navigate(to: URL(string: "explorer://computer")!) }
        else if self.directory.scheme == "explorer", ["computer", "network"].contains(self.directory.host ?? "") { self.reload() }
      } catch {
        guard let self, !self.stopped else { return }
        self.ejectingVolumes.remove(url.path); self.operationError = error.localizedDescription; self.render()
      }
    }
  }
}

extension BrowserController {
  var trashStore: TrashStore {
    let roots: [URL]
    if let testTrashDirectory { roots = [testTrashDirectory] }
    else {
      roots = [home.appendingPathComponent(".Trash")] + (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []).filter { $0.path.hasPrefix("/Volumes/") }.map { $0.appendingPathComponent(".Trashes/\(getuid())") }
    }
    let records = testTrashDirectory?.deletingLastPathComponent().appendingPathComponent("native-trash-origins") ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Mac Explorer Native/trash-origins")
    return TrashStore(roots: roots, records: records)
  }
  func restoreFromTrash(choose: Bool) {
    let urls = selectedEntries().map(\.url); guard !urls.isEmpty, let window = view.window, !busy else { return }
    let store = trashStore
    if choose {
      let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.prompt = NL("还原到此处")
      panel.beginSheetModal(for: window) { [weak self] response in if response == .OK, let destination = panel.url { self?.runTransferOperation(recordUndo: false, completion: { [weak self] result in if !result.succeeded.isEmpty { self?.redoChanges.removeAll() } }) { control in store.restore(urls, to: destination, control: control) } } }
    } else { runTransferOperation(recordUndo: false, completion: { [weak self] result in if !result.succeeded.isEmpty { self?.redoChanges.removeAll() } }) { control in store.restore(urls, control: control) } }
  }
  func emptySystemTrash() {
    guard !busy, let window = view.window else { return }
    let store = trashStore
    do {
      let snapshot = try store.snapshot(); guard !snapshot.isEmpty else { return }
      ExplorerDialogs.confirm(in: window, title: NL("清空回收站"), detail: NL("永久删除 {0} 个项目？此操作无法撤销。", snapshot.count), confirmTitle: NL("永久删除")) { [weak self] in self?.runOperation(recordUndo: false, completion: { [weak self] _ in self?.redoChanges.removeAll() }) { store.empty(snapshot) } }
    } catch { operationError = error.localizedDescription; render() }
  }
}



extension BrowserController {
  func setVersionControl(_ enabled: Bool) {
    defaults.set(enabled, forKey: "versionControl"); versionControl?.setEnabled(enabled)
    NotificationCenter.default.post(name: Self.placesChanged, object: defaults)
    refreshVCS(force: true)
  }
  func refreshVCS(force: Bool = false) {
    guard !stopped else { return }
    guard let service = versionControl, service.isEnabled, directory.isFileURL, !viewingTrash else {
      vcsGeneration += 1; vcsTask?.cancel(); vcsPendingRefresh = nil
      vcsStatus = nil; for index in entries.indices { entries[index].vcsMark = nil }; render(); return
    }
    guard vcsReads == 0 else { vcsPendingRefresh = (vcsPendingRefresh ?? false) || force; return }
    vcsGeneration += 1; let token = vcsGeneration, target = directory
    vcsReads = 1
    let task = Task.detached(priority: .utility) { try Task.checkCancellation(); return try service.status(directory: target, force: force) }
    vcsTask = task
    Task { @MainActor [weak self] in
      defer {
        if let self {
          self.vcsReads = 0; self.vcsTask = nil
          let pending = self.vcsPendingRefresh; self.vcsPendingRefresh = nil
          if let force = pending { self.refreshVCS(force: force) }
        }
      }
      do {
        let state = try await task.value
        guard let self, !task.isCancelled, self.directory == target, self.vcsGeneration == token, !self.stopped, service.isEnabled else { return }
        guard self.vcsStatus != state || self.entries.contains(where: { $0.vcsMark != state?.statesByPath[$0.id]?.mark }) else { return }
        self.vcsStatus = state
        for index in self.entries.indices { self.entries[index].vcsMark = state?.statesByPath[self.entries[index].id]?.mark }
        if let error = state?.error { self.operationError = error }
        self.render()
      } catch { guard let self, !task.isCancelled, !self.stopped, self.directory == target, self.vcsGeneration == token, service.isEnabled else { return }; self.operationError = error.localizedDescription; self.render() }
    }
  }
  func showVCS(_ action: NativeVCSAction) {
    guard let service = versionControl, let window = view.window else { return }
    NativeVCSWindow.present(service: service, directory: directory, paths: selectedEntries().map(\.url), action: action, parent: window) { [weak self] in self?.reload(); self?.refreshVCS(force: true) }
  }
  func acceptExternalResult(_ result: FileActionResult) {
    recordChanges(result.changes)
    operationError = result.errors.isEmpty ? nil : result.errors.joined(separator: "\n")
    message = result.errors.isEmpty ? NL("已完成") : ""; reload()
  }
  func compressSelection() {
    let urls = selectedEntries().map(\.url); guard !urls.isEmpty, !busy, !viewingTrash else { return }
    runSingle { let output = try NativeArchives.compress(urls); return FileActionChange(source: nil, destination: output, kind: .create) }
  }
  func extract(_ archive: URL, mode: String) {
    guard !busy, let window = view.window else { return }
    let perform: (URL) -> Void = { [weak self] destination in
      self?.runOperation {
        do { return try NativeArchives.extract(archive, to: destination, namedFolder: mode == "folder") }
        catch { return FileActionResult(succeeded: [], errors: [error.localizedDescription], changes: []) }
      }
    }
    if mode == "choose" {
      let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.prompt = NL("解压到此处")
      panel.beginSheetModal(for: window) { if $0 == .OK, let directory = panel.url { perform(directory) } }
    } else { perform(archive.deletingLastPathComponent()) }
  }
}


