import AppKit
import ExplorerCore
import Quartz
import UniformTypeIdentifiers

struct BrowserLocationState {
  var selection = SelectionState()
  var requestedPaths: Set<String>?
  var savedSelectedPaths: [String] = []
  var origin = NSPoint.zero
  var layout = ""
  var anchor: String?
  var anchorOffset = NSPoint.zero
  var revealPath: String?
}

struct BrowserSearchRecord: Codable, Equatable {
  var query: String
  var filters: [String: String]
}

struct BrowserTab {
  var id = UUID()
  var history: [URL]
  var index = 0
  var locationStates: [Int: BrowserLocationState] = [:]
  var searchStates: [Int: BrowserSearchRecord] = [:]
  var directory: URL { history[index] }
}

final class BrowserController: NSViewController, NSMenuItemValidation, NSTableViewDataSource, NSTableViewDelegate, NSCollectionViewDataSource, NSCollectionViewDelegate, NSTextFieldDelegate, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
  weak var desktop: NativeDesktop?
  var isSecondaryPane = false
  var dualPane = false
  var dualPaneRatio: CGFloat = 0.5
  var secondaryPaneWasFocused = false
  var secondaryBrowser: BrowserController?
  var dualPaneDivider: DualPaneDividerView?
  let paneFocusIndicator = SurfaceView()
  weak var parentBrowser: BrowserController?
  var versionControl: NativeVersionControl?
  var systemIntegration: NativeSystemIntegration?
  var vcsStatus: NativeVCSStatus?
  var vcsGeneration = 0
  var vcsReads = 0
  var vcsTask: Task<NativeVCSStatus?, Error>?
  var vcsPendingRefresh: Bool?
  var vcsTimer: Timer?
  var groupingTimer: Timer?
  var reconnectTask: Task<Void, Never>?
  var groupingDay = Calendar.current.startOfDay(for: Date())
  var focusObserver: NSObjectProtocol?
  var onLanguageChange: ((String) -> Void)?
  var onDetachTab: ((BrowserTab, NSPoint) -> Bool)?
  var tabs: [BrowserTab]
  var activeTab = 0
  var snapshot: DirectorySnapshot?
  var entries: [FileEntry] = []
  var loading = false
  var loadingReplacesContents = false
  var loadingPlaceholderGeneration: Int?
  var loadingWithoutContents: Bool { loading && loadingReplacesContents }
  var lastError: String?
  var displayedMilliseconds = 0.0
  var pendingLocationState: BrowserLocationState?
  var directory: URL { tabs[activeTab].directory }
  var viewingTrash: Bool { directory.absoluteString == "explorer://trash" || directory.isFileURL && (directory.path == home.appendingPathComponent(".Trash").path || directory.path.hasPrefix(home.appendingPathComponent(".Trash").path + "/") || directory.pathComponents.contains(".Trashes")) }
  var writable: Bool { directory.isFileURL && !searchActive && !viewingTrash }
  var selectedPaths: Set<String> {
    get { Set(selectedEntries().map(\.id)) }
    set { selectionManager.replaceSelection(paths: newValue) }
  }
  var showHidden = false, ascending = true, foldersFirst = true, compact = false, extensions = true, navigationPane = true
  var checkboxes = false {
    didSet { if oldValue != checkboxes { updateNameHeader() } }
  }
  var groupMode: EntryGroupMode = .none
  var groupNewestFirst = true, groupFoldersFirst = true
  var groups: [EntryGroup] = []
  var displayRows: [ExplorerDisplayRow] = []
  var collapsedGroups = Set<String>()
  var groupingSource: [FileEntry]?
  var groupingSignature = ""
  var groupingIndexes: [String: Int] = [:]
  var displayedCollapsedGroups = Set<String>()
  var sort: EntrySort = .name
  var mode: ExplorerLayoutMode = .icons
  var iconSize: CGFloat = 64
  var iconMode: Bool { get { mode == .icons } set { mode = newValue ? .icons : .details } }
  var paneMode = ""
  var home: URL
  let defaults: UserDefaults
  var generation = 0, queryGeneration = 0
  var startedAt = Date()
  var loadTask: Task<DirectorySnapshot, Error>?
  var queryTask: Task<[FileEntry], Never>?
  var searchTask: Task<FileSearchResult, Error>?
  var syncingSortDescriptors = false
  var syncingSelection = false
  let selectionManager = SelectionManager()
  let itemActionsManager = ItemActionsManager()
  var selectedRows = IndexSet()
  var selectedHiddenEntries = IndexSet()
  var selectedNetworkRows = IndexSet()
  var selectedHiddenNetwork = false
  var selectedBytes: Int64 = 0
  var selectedEntryCount: Int { selectedRows.count + selectedHiddenEntries.count }
  var projectedFocusRow: Int?
  var previewURLs: [NSURL] = []
  var searchActive = false
  var searchFilters = FileSearchFilters()
  static let filesType = NSPasteboard.PasteboardType("electron application/osclipboard;format=\"local.macexplorer.files\"")
  var clipboard: [URL] = []
  var isCut = false
  var clipboardChange = -1
  var shortcutOverrides: [String: String] = [:]
  var toolbarOrder = ["cut", "copy", "paste", "rename", "trash"]
  var fileErrorNetworkLocation: (URL) -> Bool? = NativeFileFailure.networkLocation
  var recycleItem: (URL, URL?, NSWindow) async throws -> URL = { try await NativeRecycle.recycle($0, cloudRoot: $1, window: $2) }
  var detailColumns = DetailColumns()
  var syncingColumns = false
  var undoChanges: [[FileActionChange]] = []
  var redoChanges: [[FileActionChange]] = []
  var busy = false
  var filePasteboard = NSPasteboard.general
  var renamingEntry: FileEntry?
  weak var renameField: NSTextField?
  var pendingRename: String?
  var testTrashDirectory: URL?
  var message = ""
  var operationError: String?
  var needsFullDiskAccess = false
  var cloudDrive: URL? { let url = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs"); return (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? url : nil }
  var providerCloudDrives: [NativeCloudDrive] = []
  var providerCloudDrivesCheckedAt = Date.distantPast
  var providerCloudDrivesHomePath = ""
  var virtualLocation = ""
  var savedFolderViews: [String: [String: Any]] = [:]
  var expanded = Set<String>()
  var folderChildren: [String: [FileEntry]] = [:]
  var folderErrors: [String: String] = [:]
  var sidebarRows: [(URL, ExplorerSidebarRow)] = []
  var ejectingVolumes = Set<String>()
  var places: QuickAccessState
  var placeRows: [(URL, ExplorerSidebarRow, CGFloat)] = []
  let placeMarker = SurfaceView()
  var dragValidation: (Int, Int, Bool)?
  var settingsObserver: NSObjectProtocol?
  var preferencesObserver: NSObjectProtocol?
  var preferencesWork: DispatchWorkItem?
  var preferenceSnapshot: NSDictionary = [:]
  var appliedFontSize: CGFloat = 13
  var preferredRowHeight: CGFloat { max(compact ? 28 : 32, appliedFontSize + (compact ? 15 : 19)) }
  var detailHeaderHeight: CGFloat { max(32, ExplorerTypography.lineHeight + 8) }
  var inputNavigation: NativeInputNavigation?
  static let placesChanged = Notification.Name("NativeExplorerPlacesChanged")
  var stopped = false
  let directoryWatcher = DirectoryWatcher()
  var automaticRead: Task<(DirectorySnapshot, [FileEntry]), Error>?
  var refreshWork: DispatchWorkItem?
  var refreshPending = false
  var automaticRefreshCount = 0
  var inputMonitor: Any?
  var paletteObserver: NSObjectProtocol?

  let table = FileTableView(), collection = FileCollectionView()
  let content = FilePaneSurface()
  var fileScroll: NSScrollView { content.scroll }
  lazy var specialView = ExplorerSpecialView(defaults: defaults)
  let addressBar = AddressBand(), searchBox = ExplorerSearchBox()
  var search: NSTextField { searchBox.field }
  let status = label("", size: 12, color: ExplorerPalette.secondary)
  let emptyLabel = label("", size: 15, color: ExplorerPalette.secondary)
  let spinner = NSProgressIndicator()
  let loadingView = ExplorerLoadingView()
  let tabsBar = ExplorerTabBar(), navigationBar = SurfaceView(), commandBar = SurfaceView(), footer = SurfaceView(), sidebar = SurfaceView(), pane = SurfaceView()
  let tabsDocument = SurfaceView(), tabsScroll = NSScrollView(), sidebarScroll = ExplorerSidebarScrollView(), sidebarDocument = SurfaceView()
  let errorBar = SurfaceView(), errorLabel = label("", size: 12)
  let errorClose = ExplorerButton(icon: "close"), exitSearch = ExplorerButton(title: NL("退出搜索"))
  let privacySettings = ExplorerButton(title: NL("前往设置"))
  let emptyIcon = NSImageView()
  let emptyState = ExplorerEmptyStateView()
  var collectionLayout = ExplorerCollectionLayout()
  let addTabButton = ExplorerButton(icon: "plus")
  let backButton = ExplorerButton(icon: "arrowLeft"), forwardButton = ExplorerButton(icon: "arrowRight"), upButton = ExplorerButton(icon: "arrowUp"), refreshButton = ExplorerButton(icon: "refresh")
  let newButton = ExplorerButton(title: NL("新建"), icon: "plus", dropdown: true)
  let sortButton = ExplorerButton(title: NL("排序"), icon: "sort", dropdown: true), viewButton = ExplorerButton(title: NL("查看"), icon: "list", dropdown: true), moreButton = ExplorerButton(icon: "more"), previewButton = ExplorerButton(title: NL("预览"), icon: "panelRight")
  let detailViewButton = ExplorerButton(icon: "list"), iconViewButton = ExplorerButton(icon: "grid")
  let sizeLabel = label(NL("图标大小"), size: 11), sizeValue = label("64", size: 11)
  let sizeSlider = NSSlider(value: 64, minValue: 32, maxValue: 128, target: nil, action: nil)
  var commands: [String: ExplorerButton] = [:]
  let commandTools = SurfaceView(), commandToolsScroll = ExplorerScrollView()
  let firstDivider = SurfaceView(), secondDivider = SurfaceView()
  let byteFormatter = ByteCountFormatter(), dateFormatter = DateFormatter()
  var detailsPreview: QLPreviewView?
  let paneScroll = ExplorerScrollView(), paneBody = SurfaceView()
  var paneEntry: FileEntry?
  var paneReadEntry: FileEntry?
  var paneReadTask: Task<NativeFilePreview, Error>?
  var panePreview: (FileEntry, NativeFilePreview)?

  init(initial: URL, defaults: UserDefaults, desktop: NativeDesktop? = nil) {
    self.desktop = desktop
    self.defaults = defaults; places = QuickAccessState(defaults: defaults); tabs = [BrowserTab(history: [initial])]
    home = ProcessInfo.processInfo.environment["EXPLORER_NATIVE_HOME"].map { URL(fileURLWithPath: $0) } ?? FileManager.default.homeDirectoryForCurrentUser
    super.init(nibName: nil, bundle: nil)
    appliedFontSize = ExplorerTypography.baseSize
    shortcutOverrides = defaults.dictionary(forKey: "shortcuts") as? [String: String] ?? [:]
    searchFilters = FileSearchFilters(propertyList: defaults.dictionary(forKey: "searchFilters"))
    if let saved = defaults.stringArray(forKey: "toolbar") {
      let allowed = Set(["cut", "copy", "paste", "rename", "batchRename", "trash", "airdrop", "terminal", "undo", "refresh"])
      var seen = Set<String>(); toolbarOrder = saved.filter { allowed.contains($0) && seen.insert($0).inserted }
    }
    showHidden = defaults.bool(forKey: "showHidden")
    compact = defaults.bool(forKey: "compact"); checkboxes = defaults.bool(forKey: "checkboxes")
    extensions = defaults.object(forKey: "extensions") as? Bool ?? true
    paneMode = defaults.string(forKey: "paneMode").flatMap { ["details", "preview"].contains($0) ? $0 : nil } ?? ""
    navigationPane = defaults.object(forKey: "navigationPane") as? Bool ?? true
    savedFolderViews = defaults.dictionary(forKey: "folderViews") as? [String: [String: Any]] ?? [:]
    if defaults.object(forKey: "iconMode") != nil { mode = defaults.bool(forKey: "iconMode") ? .icons : .details }
    restoreView(initial, touch: true)
    byteFormatter.countStyle = .file; byteFormatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
    dateFormatter.dateFormat = "yyyy/M/d HH:mm"; dateFormatter.locale = NativeLanguage.formatLocale
  }
  required init?(coder: NSCoder) { fatalError() }

  override func loadView() {
    let root = ExplorerRootView(frame: NSRect(x: 0, y: 0, width: 1180, height: 780)); view = root
    root.onLayout = { [weak self] in self?.layoutChrome() }
    [tabsBar, navigationBar, commandBar, sidebar, content, pane, errorBar, footer].forEach(root.addSubview)
    tabsBar.color = ExplorerPalette.mica; tabsDocument.color = ExplorerPalette.mica
    navigationBar.color = ExplorerPalette.surface; commandBar.color = ExplorerPalette.toolbar; commandBar.bottomBorder = true
    sidebar.color = ExplorerPalette.sidebar; sidebarDocument.color = ExplorerPalette.sidebar
    pane.color = ExplorerPalette.sidebar; footer.color = ExplorerPalette.sidebar
    sidebar.rightBorder = true; pane.leftBorder = true; footer.topBorder = true
    status.font = ExplorerTypography.font(ofSize: 12)
    for scroll in [tabsScroll, sidebarScroll] { scroll.automaticallyAdjustsContentInsets = false }
    tabsScroll.drawsBackground = false; tabsScroll.hasHorizontalScroller = false; tabsScroll.documentView = tabsDocument
    tabsBar.addSubview(tabsScroll); tabsBar.addSubview(addTabButton)
    addTabButton.onPress = { [weak self] in self?.newTab() }; addTabButton.toolTip = NL("新建选项卡 ⌘T")
    for item in [backButton, forwardButton, upButton, refreshButton] { navigationBar.addSubview(item) }
    refreshButton.iconDimension = 14
    navigationBar.addSubview(addressBar); navigationBar.addSubview(searchBox)
    backButton.onPress = { [weak self] in self?.back() }; forwardButton.onPress = { [weak self] in self?.forward() }
    upButton.onPress = { [weak self] in self?.up() }; refreshButton.onPress = { [weak self] in IconLoader.shared.clear(); self?.reload() }
    for (control, tip) in [(backButton, NL("后退 ⌘[")), (forwardButton, NL("前进 ⌘]")), (upButton, NL("向上一级 ⌘↑")), (refreshButton, NL("刷新 ⌘R"))] { control.toolTip = tip }
    addressBar.recentPaths = defaults.stringArray(forKey: "typedPaths") ?? []
    addressBar.onHistoryChanged = { [weak self] in self?.defaults.set($0, forKey: "typedPaths") }
    addressBar.onAddressDestination = { [weak self] in try self?.openAddressDestination($0) }
    addressBar.labelForPath = { [weak self] in self?.locationLabel($0) ?? $0.lastPathComponent }
    addressBar.onCopyAddress = { [weak self] location, asItem in
      guard let self else { return }
      let item = NSPasteboardItem()
      item.setString(location.isFileURL ? location.path : self.locationLabel(location), forType: .string)
      if asItem, location.isFileURL { item.setString(location.absoluteString, forType: .fileURL) }
      self.filePasteboard.clearContents()
      self.filePasteboard.writeObjects([item])
    }
    addressBar.onError = { [weak self] error in self?.lastError = self?.errorMessage(error); self?.render() }
    addressBar.onFileDragValidate = { [weak self] info, target in self?.dropOperation(info, target: target, fromTab: true) ?? [] }
    addressBar.onFileDrop = { [weak self] info, target in self?.acceptFiles(info, at: target, fromTab: true) ?? false }
    search.delegate = self; searchBox.onSearch = { [weak self] in self?.performSearch() }; searchBox.onClear = { [weak self] in self?.searchActive = false; self?.reload() }; searchBox.onFilters = { [weak self] in self?.showSearchFilters() }; searchBox.filtersActive = !searchFilters.isDefault
    buildCommands(); buildFileViews()
    if desktop != nil {
      root.color = .clear; content.color = .clear; collection.backgroundColors = [.clear]
      fileScroll.drawsBackground = false; fileScroll.contentView.drawsBackground = false
      [tabsBar, navigationBar, commandBar, sidebar, pane, footer].forEach { $0.isHidden = true }
    }
    content.addSubview(specialView); specialView.isHidden = true
    specialView.onNavigate = { [weak self] in self?.navigate(to: $0) }
    specialView.onVolumesChanged = { [weak self] in self?.refreshProviderCloudDrives(force: true); self?.rebuildSidebar() }
    specialView.onConnected = { [weak self] address in self?.rememberServer(address) }
    sidebarScroll.drawsBackground = false; sidebarScroll.hasVerticalScroller = true; sidebarScroll.autohidesScrollers = true; sidebarScroll.documentView = sidebarDocument; sidebar.addSubview(sidebarScroll)
    errorBar.color = ExplorerPalette.errorSurface; errorBar.addSubview(errorLabel); errorBar.addSubview(errorClose); errorBar.addSubview(exitSearch); errorBar.addSubview(privacySettings)
    errorClose.onPress = { [weak self] in self?.lastError = nil; self?.operationError = nil; self?.needsFullDiskAccess = false; self?.render() }
    privacySettings.toolTip = NL("打开系统设置中的完全磁盘访问权限")
    privacySettings.onPress = { if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) } }
    exitSearch.onPress = { [weak self] in self?.search.stringValue = ""; self?.searchActive = false; self?.reload() }
    [status, sizeLabel, sizeSlider, sizeValue, detailViewButton, iconViewButton].forEach(footer.addSubview)
    sizeSlider.isContinuous = true; sizeSlider.target = self; sizeSlider.action = #selector(resizeIcons)
    sizeSlider.setAccessibilityLabel(NL("图标大小"))
    detailViewButton.onPress = { [weak self] in self?.setView(.details) }; detailViewButton.toolTip = NL("详细信息视图")
    iconViewButton.onPress = { [weak self] in self?.setView(.icons, size: 64) }; iconViewButton.toolTip = NL("大图标视图")
    emptyIcon.imageScaling = .scaleProportionallyUpOrDown; content.addSubview(emptyState); emptyState.addSubview(emptyIcon); emptyState.addSubview(emptyLabel)
    spinner.style = .spinning; spinner.controlSize = .small; spinner.isDisplayedWhenStopped = false; content.addSubview(spinner)
    content.addSubview(loadingView); loadingView.isHidden = true; loadingView.setAccessibilityLabel(NL("正在读取文件"))
    emptyLabel.alignment = .center
    settingsObserver = NotificationCenter.default.addObserver(forName: Self.placesChanged, object: defaults, queue: .main) { [weak self] _ in
      guard let self, !self.stopped else { return }; self.places = QuickAccessState(defaults: self.defaults); self.rebuildSidebar(); self.refreshVCS(force: true)
    }
    preferenceSnapshot = preferences()
    preferencesObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: defaults, queue: .main) { [weak self] _ in self?.schedulePreferences() }
    placeMarker.color = ExplorerPalette.accent; placeMarker.isHidden = true
    paneFocusIndicator.color = .clear; paneFocusIndicator.isHidden = true; view.addSubview(paneFocusIndicator)
    rebuildTabs(); rebuildSidebar(); layoutChrome(); updateMode(persist: false)
    inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .flagsChanged, .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]) { [weak self] event in
      guard let self else { return event }
      if !self.isSecondaryPane, self.dualPane, event.window === self.view.window,
         event.type == .leftMouseDown || event.type == .rightMouseDown,
         let secondary = self.secondaryBrowser {
        let pt = self.view.convert(event.locationInWindow, from: nil)
        if secondary.view.frame.contains(pt) {
          self.secondaryPaneWasFocused = true
          self.updateDualPaneFocusHighlight()
        } else if self.content.frame.contains(pt) {
          self.secondaryPaneWasFocused = false
          self.updateDualPaneFocusHighlight()
        }
      }
      if self.handleFileInput(self.selectionManager.HandleInputEvent(event)) { return nil }
      if event.type == .keyDown || event.type == .scrollWheel { return self.handleKey(event) }
      return event
    }
    vcsTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
      guard let self, self.vcsStatus != nil, self.view.window?.isKeyWindow == true, !self.automaticRefreshBlocked else { return }; self.refreshVCS()
    }
    groupingTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      guard let self, !self.stopped, self.groupMode == .modified || self.groupMode == .created else { return }
      if Calendar.current.startOfDay(for: Date()) != self.groupingDay && !self.automaticRefreshBlocked { self.render() }
    }
    groupingTimer?.tolerance = 10
    focusObserver = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
      guard let self, note.object as? NSWindow === self.view.window else { return }
      self.refreshVisibleIcons()
      if !self.automaticRefreshBlocked { self.refreshVCS(force: true) }
    }
    paletteObserver = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.view.needsLayout = true }
  }
  override func viewDidAppear() {
    super.viewDidAppear()
    if inputNavigation == nil {
      inputNavigation = NativeInputNavigation.bind(to: content, blocked: { [weak self] in
        guard let self else { return true }; return self.busy || self.loading || self.renamingEntry != nil || self.addressBar.editing || self.view.window?.firstResponder is NSTextView || self.view.window.map { ExplorerDialogs.isPresenting(in: $0) || $0.attachedSheet != nil } == true
      }, context: { [weak self] in self?.directory.absoluteString ?? "" }, navigate: { [weak self] direction in if direction < 0 { self?.back() } else { self?.forward() } })
    }
    if snapshot == nil && !loading { reload() }
  }
  func preferences() -> NSDictionary {
    var result: [String: Any] = [:]
    for key in ["theme", "toolbar", "shortcuts", "showHidden", "compact", "checkboxes", "extensions", "navigationPane", "folderViews", "defaultFolderView", "versionControl", "typedPaths", "paneMode", ExplorerTypography.preferenceKey] { if let value = defaults.object(forKey: key) { result[key] = value } }
    return result as NSDictionary
  }
  func schedulePreferences() {
    preferencesWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self, !self.stopped else { return }
      if self.automaticRefreshBlocked || self.view.window?.firstResponder is NSTextView { self.schedulePreferences(); return }
      let current = self.preferences(); guard current != self.preferenceSnapshot else { return }
      let folderChanged = !NSDictionary(dictionary: self.preferenceSnapshot["folderViews"] as? [String: Any] ?? [:]).isEqual(to: current["folderViews"] as? [String: Any] ?? [:]) || !NSDictionary(dictionary: self.preferenceSnapshot["defaultFolderView"] as? [String: Any] ?? [:]).isEqual(to: current["defaultFolderView"] as? [String: Any] ?? [:])
      self.preferenceSnapshot = current
      self.refreshTypography()
      self.shortcutOverrides = self.defaults.dictionary(forKey: "shortcuts") as? [String: String] ?? [:]
      if let saved = self.defaults.stringArray(forKey: "toolbar") { var seen = Set<String>(); self.toolbarOrder = saved.filter { self.commands[$0] != nil && seen.insert($0).inserted } }
      self.showHidden = self.defaults.bool(forKey: "showHidden"); self.compact = self.defaults.bool(forKey: "compact"); self.checkboxes = self.defaults.bool(forKey: "checkboxes")
      self.extensions = self.defaults.object(forKey: "extensions") as? Bool ?? true; self.navigationPane = self.defaults.object(forKey: "navigationPane") as? Bool ?? true
      self.paneMode = self.defaults.string(forKey: "paneMode").flatMap { ["details", "preview"].contains($0) ? $0 : nil } ?? ""
      self.addressBar.showHidden = self.showHidden; self.addressBar.recentPaths = self.defaults.stringArray(forKey: "typedPaths") ?? []
      if folderChanged { self.restoreView(self.directory) }
      self.collectionLayout.mode = self.mode; self.collectionLayout.iconSize = self.iconSize; self.collectionLayout.compact = self.compact; self.collectionLayout.invalidateLayout(); self.table.rowHeight = self.preferredRowHeight
      self.versionControl?.setEnabled(self.defaults.object(forKey: "versionControl") as? Bool ?? true)
      self.syncMenuShortcuts(); self.rebuildSidebar(); self.view.needsLayout = true; self.recompute(); self.render(); self.refreshVCS(force: true)
    }
    preferencesWork = work; DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
  }

  func refreshTypography() {
    let stored = defaults.integer(forKey: ExplorerTypography.preferenceKey)
    let next = CGFloat(ExplorerTypography.validSize(stored))
    guard next != appliedFontSize else { return }
    let delta = next - appliedFontSize
    appliedFontSize = next; ExplorerTypography.baseSize = next
    ExplorerTypography.resizeControls(in: view, by: delta)
    if let window = view.window { ExplorerDialogs.refreshTypography(in: window, by: delta) }
    table.rowHeight = preferredRowHeight
    table.headerView?.frame.size.height = detailHeaderHeight
    collectionLayout.invalidateLayout(); view.needsLayout = true
  }

  func buildCommands() {
    commandTools.color = ExplorerPalette.toolbar; commandToolsScroll.documentView = commandTools; commandToolsScroll.drawsBackground = false; commandToolsScroll.hasHorizontalScroller = true; commandToolsScroll.autohidesScrollers = true; commandToolsScroll.automaticallyAdjustsContentInsets = false; commandBar.addSubview(commandToolsScroll)
    [newButton, firstDivider, sortButton, viewButton, moreButton, secondDivider, previewButton].forEach(commandBar.addSubview)
    newButton.iconColor = ExplorerPalette.commandAccent
    newButton.onPress = { [weak self] in guard let self else { return }; ExplorerMenu.present(self.activePaneBrowser.newMenu(), below: self.newButton) }
    let definitions: [(String, String, String, () -> Void)] = [
      ("cut", "scissors", NL("剪切 ⌘X"), { [weak self] in self?.activePaneBrowser.copySelection(cut: true) }),
      ("copy", "copy", NL("复制 ⌘C"), { [weak self] in self?.activePaneBrowser.copySelection(cut: false) }),
      ("paste", "paste", NL("粘贴 ⌘V"), { [weak self] in self?.activePaneBrowser.pasteFiles() }),
      ("rename", "rename", NL("重命名 F2"), { [weak self] in self?.activePaneBrowser.renameSelected() }),
      ("batchRename", "rename", NL("批量重命名"), { [weak self] in self?.activePaneBrowser.batchRenameSelected() }),
      ("trash", "trash", NL("删除 ⌘⌫"), { [weak self] in self?.activePaneBrowser.trashSelected() }),
      ("airdrop", "airdrop", NL("隔空投送"), { [weak self] in self?.activePaneBrowser.sendAirDrop() }),
      ("terminal", "terminal", NL("在终端中打开"), { [weak self] in self?.activePaneBrowser.openTerminal() }),
      ("undo", "undo", NL("撤销"), { [weak self] in self?.activePaneBrowser.undoFiles() }),
      ("refresh", "refresh", NL("刷新"), { [weak self] in self?.activePaneBrowser.executeAction("refresh") }),
    ]
    for (key, icon, tip, action) in definitions {
      let control = ExplorerButton(icon: icon, action: action); control.toolTip = tip; commands[key] = control; commandTools.addSubview(control)
      if ["cut", "copy", "rename", "batchRename"].contains(key) { control.iconColor = ExplorerPalette.commandAccent }
    }
    firstDivider.color = ExplorerPalette.border; secondDivider.color = ExplorerPalette.border
    sortButton.onPress = { [weak self] in guard let self else { return }; ExplorerMenu.present(self.activePaneBrowser.sortMenu(), below: self.sortButton) }
    viewButton.onPress = { [weak self] in guard let self else { return }; ExplorerMenu.present(self.activePaneBrowser.viewMenu(), below: self.viewButton) }
    moreButton.onPress = { [weak self] in guard let self else { return }; ExplorerMenu.present(self.activePaneBrowser.moreMenu(), below: self.moreButton) }
    previewButton.onPress = { [weak self] in self?.togglePane("preview") }
  }
  @discardableResult
  func handleFileInput(_ result: SelectionManager.InputResult) -> Bool {
    switch result {
    case .ignored: return false
    case .handled: return true
    case let .itemAction(input):
      itemActionsManager.HandleInputEvent(input)
      return true
    }
  }

  func buildFileViews() {
    table.style = .plain; table.floatsGroupRows = false
    selectionManager.itemsView = content
    selectionManager.onSelectionChanged = { [weak self] in self?.selectionDidChange(affected: $0) }
    selectionManager.onGroupClick = { [weak self] in self?.toggleGroup(at: $0) }
    itemActionsManager.openSelection = { [weak self] in self?.openSelected() }
    itemActionsManager.showContext = { [weak self] in self?.showContext(at: $0) }
    itemActionsManager.draggedURLs = { [weak self] in self?.selectedEntries().map(\.url) ?? [] }
    itemActionsManager.finishedDragging = { [weak self] in self?.finishedDragging($0) }
    table.selectionManager = selectionManager; collection.selectionManager = selectionManager
    table.showFileContextMenu = { [weak self] event in
      guard let self else { return }
      self.handleFileInput(self.selectionManager.HandleContextMenu(event))
    }
    collection.showFileContextMenu = table.showFileContextMenu
    table.isFileRow = { [weak self] in self?.entryIndex(at: $0) != nil }
    collection.isFileRow = table.isFileRow
    collection.listFileName = { [weak self] row in
      guard let self, let index = self.entryIndex(at: row) else { return nil }
      return self.displayName(self.entries[index])
    }
    collection.listCheckboxesEnabled = { [weak self] in self?.checkboxes == true }
    table.dataSource = self; table.delegate = self; table.rowHeight = preferredRowHeight; table.intercellSpacing = .zero
    table.allowsMultipleSelection = true; table.backgroundColor = ExplorerPalette.surface
    table.columnAutoresizingStyle = .noColumnAutoresizing; table.target = self; table.doubleAction = #selector(openSelected)
    table.setAccessibilityLabel(NL("文件列表"))
    let header = ExplorerTableHeaderView(frame: NSRect(x: 0, y: 0, width: 900, height: detailHeaderHeight))
    header.onMenu = { [weak self] event in
      guard let self, let window = self.view.window else { return }
      ExplorerMenu.show(self.columnMenu(), at: window.convertPoint(toScreen: event.locationInWindow), owner: window)
    }
    table.headerView = header; table.allowsColumnReordering = true; table.allowsColumnResizing = true
    for (id, title, width) in [("name", NL("名称"), 450.0), ("modified", NL("修改日期"), 165.0), ("created", NL("创建日期"), 165.0), ("added", NL("添加日期"), 165.0), ("kind", NL("类型"), 132.0), ("size", NL("大小"), 100.0)] {
      let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
      let headerCell = ExplorerHeaderCell(textCell: title)
      headerCell.alignment = id == "size" ? .right : .left
      column.headerCell = headerCell
      column.width = width; column.minWidth = DetailColumns.minimumWidth(id); column.maxWidth = 2000; column.sortDescriptorPrototype = NSSortDescriptor(key: id, ascending: true); table.addTableColumn(column)
    }
    updateNameHeader()
    collection.collectionViewLayout = collectionLayout; collection.isSelectable = true; collection.allowsMultipleSelection = true
    collection.backgroundColors = [ExplorerPalette.surface]; collection.dataSource = self; collection.delegate = self
    collection.register(ExplorerGroupItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("group"))
    collection.register(IconItem.self, forItemWithIdentifier: NSUserInterfaceItemIdentifier("file")); collection.setAccessibilityLabel(NL("文件图标"))
    content.install(mode == .details ? table : collection)
    let dropTypes = [.fileURL] + ArchiveDrag.dropTypes
    table.registerForDraggedTypes(dropTypes); collection.registerForDraggedTypes(dropTypes)
    table.setDraggingSourceOperationMask([.copy, .move], forLocal: true); table.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
    collection.setDraggingSourceOperationMask([.copy, .move], forLocal: true); collection.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
    table.previewSelection = { [weak self] in self?.previewSelected() }; collection.previewSelection = table.previewSelection
    table.renameSelection = { [weak self] in self?.renameSelected() }; collection.renameSelection = table.renameSelection
    table.trashSelection = { [weak self] in self?.trashSelected() }; collection.trashSelection = table.trashSelection
  }

  func updateNameHeader() {
    guard let header = table.tableColumn(withIdentifier: .init("name"))?.headerCell as? ExplorerHeaderCell else { return }
    header.textLeading = NameCell.textLeading(checkboxes: checkboxes)
    table.headerView?.needsDisplay = true
  }

  func layoutChrome() {
    if desktop != nil { layoutDesktop(); return }
    let width = view.bounds.width, height = view.bounds.height
    let sidebarWidth: CGFloat = (!isSecondaryPane && navigationPane) ? (width <= 900 ? 175 : width <= 1100 ? 185 : 208) : 0
    let paneWidth: CGFloat = (!isSecondaryPane && !paneMode.isEmpty) ? (width <= 900 ? 242 : 276) : 0
    let tabSize = ExplorerTabView.size
    let tabTopInset: CGFloat = isSecondaryPane ? 4 : 8
    tabsBar.frame = NSRect(x: 0, y: 0, width: width, height: tabTopInset + tabSize.height)
    navigationBar.frame = NSRect(x: 0, y: tabsBar.frame.maxY, width: width, height: 48)
    let commandHeight: CGFloat = isSecondaryPane ? 0 : 48
    commandBar.frame = NSRect(x: 0, y: navigationBar.frame.maxY, width: width, height: commandHeight)
    commandBar.isHidden = isSecondaryPane
    let bodyTop = commandBar.frame.maxY
    let footerHeight = max(25, ExplorerTypography.lineHeight + 7)
    footer.frame = NSRect(x: 0, y: height - footerHeight, width: width, height: footerHeight)
    let bodyHeight = max(0, height - bodyTop - footerHeight), errorHeight: CGFloat = lastError == nil && !searchActive ? 0 : 35
    sidebar.frame = NSRect(x: 0, y: bodyTop, width: sidebarWidth, height: bodyHeight); sidebar.isHidden = isSecondaryPane || !navigationPane
    sidebarScroll.frame = NSRect(x: 0, y: 0, width: max(0, sidebarWidth - 1), height: bodyHeight)
    layoutSidebarRows()
    let availableBodyWidth = max(0, width - sidebarWidth - paneWidth)
    let primaryBodyWidth: CGFloat
    if !isSecondaryPane, dualPane, let secondary = secondaryBrowser, let divider = dualPaneDivider, availableBodyWidth >= 520 {
      let dividerWidth: CGFloat = 6
      let leftW = max(260, min(availableBodyWidth - dividerWidth - 260, floor((availableBodyWidth - dividerWidth) * dualPaneRatio)))
      let rightW = max(260, availableBodyWidth - dividerWidth - leftW)
      primaryBodyWidth = leftW
      divider.isHidden = false
      divider.frame = NSRect(x: sidebarWidth + leftW, y: bodyTop, width: dividerWidth, height: bodyHeight)
      secondary.view.isHidden = false
      secondary.view.frame = NSRect(x: sidebarWidth + leftW + dividerWidth, y: bodyTop, width: rightW, height: bodyHeight)
      secondary.layoutChrome()
    } else {
      primaryBodyWidth = availableBodyWidth
      dualPaneDivider?.isHidden = true
      secondaryBrowser?.view.isHidden = true
    }
    content.frame = NSRect(x: sidebarWidth, y: bodyTop + errorHeight, width: primaryBodyWidth, height: bodyHeight - errorHeight)
    if isSecondaryPane {
      paneFocusIndicator.frame = NSRect(x: 0, y: 0, width: width, height: 2)
    } else if dualPane && secondaryBrowser?.view.isHidden == false {
      paneFocusIndicator.frame = NSRect(x: sidebarWidth, y: bodyTop, width: primaryBodyWidth, height: 2)
    } else {
      paneFocusIndicator.isHidden = true
    }
    errorBar.frame = NSRect(x: sidebarWidth, y: bodyTop, width: primaryBodyWidth, height: errorHeight); errorBar.isHidden = errorHeight == 0
    errorLabel.frame = NSRect(x: 16, y: 9, width: max(0, errorBar.bounds.width - (privacySettings.isHidden ? 110 : 150)), height: 18)
    errorClose.frame = NSRect(x: errorBar.bounds.width - 35, y: 4, width: 27, height: 27)
    privacySettings.frame = NSRect(x: errorBar.bounds.width - 128, y: 4, width: 88, height: 27)
    exitSearch.frame = NSRect(x: errorBar.bounds.width - 91, y: 4, width: 80, height: 27)
    pane.frame = NSRect(x: width - paneWidth, y: bodyTop, width: paneWidth, height: bodyHeight); pane.isHidden = isSecondaryPane || paneMode.isEmpty
    let tabDocumentWidth = tabs.isEmpty ? 0 : CGFloat(tabs.count - 1) * ExplorerTabView.bodyWidth + tabSize.width
    let tabsLeading: CGFloat = isSecondaryPane ? 10 : 94
    let tabsWidth = min(tabDocumentWidth, max(0, width - tabsLeading - 64))
    tabsScroll.frame = NSRect(x: tabsLeading, y: tabTopInset, width: tabsWidth, height: tabSize.height)
    tabsDocument.frame.size = NSSize(width: tabDocumentWidth, height: tabSize.height)
    let addTabHeight: CGFloat = 24
    addTabButton.frame = NSRect(x: tabsScroll.frame.maxX + 8, y: tabsScroll.frame.midY - addTabHeight / 2, width: 32, height: addTabHeight)
    let navGap: CGFloat = width <= 900 ? 8 : 14, left: CGFloat = width <= 900 ? 10 : 14
    let historyGap: CGFloat = width <= 900 ? 3 : 9
    let navButtonHeight: CGFloat = 34
    let navButtonY = navigationBar.bounds.midY - navButtonHeight / 2
    var x = left
    for control in [backButton, forwardButton, upButton, refreshButton] { control.frame = NSRect(x: x, y: navButtonY, width: 30, height: navButtonHeight); x += 30 + historyGap }
    x += navGap - historyGap
    let searchWidth: CGFloat = width <= 900 ? 182 : width <= 1100 ? 200 : 245
    let fieldHeight: CGFloat = 35
    let fieldY = navigationBar.bounds.midY - fieldHeight / 2
    searchBox.frame = NSRect(x: width - 18 - searchWidth, y: fieldY, width: searchWidth, height: fieldHeight)
    addressBar.frame = NSRect(x: x, y: fieldY, width: max(100, searchBox.frame.minX - navGap - x), height: fieldHeight)
    let gap: CGFloat = width <= 900 ? 4 : width <= 1100 ? 6 : 10
    x = width <= 900 ? 12 : 17
    let newWidth = max(90, newButton.intrinsicContentSize.width), menuWidth = max(90, sortButton.intrinsicContentSize.width, viewButton.intrinsicContentSize.width)
    let toolsX = x + newWidth + 2 * gap + 1
    let fullWidth = max(0, CGFloat(toolbarOrder.count * 45 - 10))
    let groupWidth = min(fullWidth, max(35, width - toolsX - (2 * gap + 1 + menuWidth + gap + menuWidth + gap + 35 + gap + (width <= 900 ? 35 : 73) + 17)))
    let trackHeight = fullWidth > groupWidth ? ExplorerScroller.thickness : 0
    let commandButtonHeight: CGFloat = 34
    let commandY = commandBar.bounds.midY - (commandButtonHeight + trackHeight) / 2
    let dividerY = commandY + (commandButtonHeight - 20) / 2
    newButton.frame = NSRect(x: x, y: commandY, width: newWidth, height: commandButtonHeight); x += newWidth + gap
    for (key, button) in commands { button.isHidden = !toolbarOrder.contains(key) }
    firstDivider.isHidden = toolbarOrder.isEmpty; secondDivider.isHidden = toolbarOrder.isEmpty; commandToolsScroll.isHidden = toolbarOrder.isEmpty
    if !toolbarOrder.isEmpty {
      firstDivider.frame = NSRect(x: x, y: dividerY, width: 1, height: 20)
      commandToolsScroll.frame = NSRect(x: toolsX, y: commandY, width: groupWidth, height: commandButtonHeight + trackHeight)
      commandTools.frame = NSRect(x: 0, y: 0, width: fullWidth, height: commandButtonHeight)
      for (index, key) in toolbarOrder.enumerated() { commands[key]?.frame = NSRect(x: CGFloat(index) * 45, y: 0, width: 35, height: commandButtonHeight) }
      x = toolsX + groupWidth + gap; secondDivider.frame = NSRect(x: x, y: dividerY, width: 1, height: 20); x += 1 + gap
    }
    sortButton.frame = NSRect(x: x, y: commandY, width: menuWidth, height: commandButtonHeight); x += menuWidth + gap
    viewButton.frame = NSRect(x: x, y: commandY, width: menuWidth, height: commandButtonHeight); x += menuWidth + gap
    moreButton.frame = NSRect(x: x, y: commandY, width: 35, height: commandButtonHeight)
    previewButton.frame = NSRect(x: width - (width <= 900 ? 47 : 90), y: commandY, width: width <= 900 ? 35 : 73, height: commandButtonHeight)
    previewButton.title = width <= 900 ? "" : NL("预览")
    specialView.frame = content.bounds; loadingView.frame = content.bounds
    content.layoutViewport(filesVisible: !fileScroll.isHidden && specialView.isHidden && !entries.isEmpty) {
      if mode == .details {
        layoutDetailColumns(windowWidth: width)
        table.tile()
      } else {
        collectionLayout.invalidateLayout(); collectionLayout.prepare()
        collection.frame.size = collectionLayout.collectionViewContentSize
      }
    }
    if mode != .details { layoutDetailColumns(windowWidth: width) }
    emptyState.frame = content.bounds
    emptyIcon.frame = NSRect(x: (content.bounds.width - 68) / 2, y: max(40, content.bounds.height * 0.35 - 60), width: 68, height: 68)
    emptyLabel.frame = NSRect(x: 20, y: emptyIcon.frame.maxY + 18, width: content.bounds.width - 40, height: 24)
    spinner.frame = NSRect(x: (content.bounds.width - 16) / 2, y: emptyIcon.frame.minY, width: 16, height: 16)
    let footerContent = NSRect(x: 0, y: 1, width: width, height: footerHeight - 1)
    func layoutStatusLabel(_ label: NSTextField, x: CGFloat, width: CGFloat) {
      let height = label.intrinsicContentSize.height
      label.frame = NSRect(x: x, y: footerContent.midY - height / 2, width: width, height: height)
    }
    layoutStatusLabel(status, x: 22, width: max(100, width - 360))
    iconViewButton.frame = NSRect(x: width - 36, y: footerContent.minY, width: 30, height: footerContent.height)
    detailViewButton.frame = NSRect(x: width - 68, y: footerContent.minY, width: 30, height: footerContent.height)
    layoutStatusLabel(sizeValue, x: width - 100, width: 27)
    layoutStatusLabel(sizeLabel, x: width - 267, width: 52)
    let sliderHeight: CGFloat = 18
    sizeSlider.frame = NSRect(x: width - 210, y: footerContent.midY - sliderHeight / 2, width: 100, height: sliderHeight)
    for item in [sizeValue, sizeSlider, sizeLabel] { item.isHidden = mode != .icons }
    layoutPane()
  }

  func layoutDetailColumns(windowWidth width: CGFloat) {
    let insets = FilePaneSurface.detailsInsets
    let available = max(0, fileScroll.contentSize.width - insets.left - insets.right)
    let dateWidth: CGFloat = width <= 900 ? 150 : width <= 1100 ? 153 : 165
    let metadata: [String: CGFloat] = ["modified": dateWidth, "created": dateWidth, "added": dateWidth, "kind": width <= 1100 ? 110 : 132, "size": width <= 900 ? 80 : width <= 1100 ? 85 : 100]
    let used = metadata.filter { detailColumns.visible.contains($0.key) }.values.reduce(0, +)
    syncingColumns = true
    for (index, id) in detailColumns.order.enumerated() {
      if let old = table.tableColumns.firstIndex(where: { $0.identifier.rawValue == id }), old != index { table.moveColumn(old, toColumn: index) }
    }
    for column in table.tableColumns {
      let id = column.identifier.rawValue
      column.isHidden = !detailColumns.visible.contains(id)
      column.width = detailColumns.automatic ? (id == "name" ? max(column.minWidth, available - used) : metadata[id] ?? 100) : detailColumns.widths[id] ?? 100
    }
    syncingColumns = false
  }

  func layoutDesktop() {
    let width = view.bounds.width, height = view.bounds.height
    let banner: CGFloat = lastError == nil ? 0 : 35
    content.frame = NSRect(x: 0, y: banner, width: width, height: max(0, height - banner))
    errorBar.frame = NSRect(x: 0, y: 0, width: width, height: banner); errorBar.isHidden = banner == 0
    errorLabel.frame = NSRect(x: 16, y: 9, width: max(0, width - 160), height: 18)
    errorClose.frame = NSRect(x: width - 35, y: 4, width: 27, height: 27)
    privacySettings.frame = NSRect(x: width - 128, y: 4, width: 88, height: 27)
    content.layoutViewport(filesVisible: !entries.isEmpty) {
      collectionLayout.invalidateLayout(); collectionLayout.prepare()
      collection.frame.size = collectionLayout.collectionViewContentSize
    }
  }

  func rebuildTabs() {
    tabsDocument.subviews.forEach { $0.removeFromSuperview() }
    var previousItem: ExplorerTabView?
    for (index, tab) in tabs.enumerated() {
      let id = tab.id
      let item = ExplorerTabView()
      item.header = locationLabel(tab.directory)
      item.isSelected = index == activeTab
      item.previousTab = previousItem
      previousItem?.nextTab = item
      previousItem = item
      item.onSelect = { [weak self] in
        guard let self, let index = self.tabs.firstIndex(where: { $0.id == id }) else { return }
        self.switchTab(to: index)
      }
      item.onClose = { [weak self] in
        guard let self, let index = self.tabs.firstIndex(where: { $0.id == id }) else { return }
        self.closeTab(at: index)
      }
      item.onDragValidate = { [weak self] info in self?.dropOperation(info, target: tab.directory, fromTab: true) ?? [] }
      item.onDrop = { [weak self] info in self?.acceptFiles(info, at: tab.directory, fromTab: true) ?? false }
      item.canDetach = { [weak self] in self?.canDetachTab == true }
      item.onDetach = { [weak self] point in self?.detachTab(id: id, at: point) ?? false }
      let badge: String?
      if tab.directory.deletingLastPathComponent().path == home.path || tab.directory.path == "/Applications" {
        badge = ["Applications": "applications", "Desktop": "desktop", "Documents": "document",
                 "Downloads": "download", "Pictures": "image", "Music": "music", "Movies": "video"][tab.directory.lastPathComponent]
      } else {
        badge = nil
      }
      let locationIcon = tab.directory == home.appendingPathComponent(".Trash") ? "trash"
        : tab.directory.scheme == "explorer" ? tab.directory.host : nil
      item.iconSource = { ExplorerTabView.makeLocationIcon(named: locationIcon, badge: badge) }
      item.frame = NSRect(origin: NSPoint(x: CGFloat(index) * ExplorerTabView.bodyWidth, y: 0), size: ExplorerTabView.size)
      tabsDocument.addSubview(item)
    }
    view.needsLayout = true
  }
  func locationLabel(_ url: URL) -> String {
    if url.scheme == "explorer" { return ["computer": NL("此电脑"), "airdrop": NL("隔空投送"), "network": NL("网络"), "trash": NL("回收站")][url.host ?? ""] ?? NL("此电脑") }
    if url == cloudDrive { return "iCloud Drive" }
    if let drive = providerCloudDrives.first(where: { $0.url == url.resolvingSymlinksInPath().standardizedFileURL }) { return drive.name }
    if let name = places.importedNames[url.path] { return name }
    if url.path == "/" { return "Macintosh HD" }; if url.path == home.path { return NL("个人文件夹") }
    if url == home.appendingPathComponent(".Trash") { return NL("回收站") }
    let localized = ["Applications": NL("应用程序"), "Desktop": NL("桌面"), "Downloads": NL("下载"), "Documents": NL("文档"), "Pictures": NL("图片"), "Music": NL("音乐"), "Movies": NL("视频")]
    if url.deletingLastPathComponent().path == home.path || url.path == "/Applications" { return localized[url.lastPathComponent] ?? url.lastPathComponent }
    return url.lastPathComponent
  }
  var defaultPlaces: [(URL, String)] {
    [("Applications", "applications"), ("Desktop", "desktop"), ("Downloads", "download"), ("Documents", "document"), ("Pictures", "image"), ("Music", "music"), ("Movies", "video")].compactMap { name, icon in
      let url = name == "Applications" && home == FileManager.default.homeDirectoryForCurrentUser ? URL(fileURLWithPath: "/Applications") : home.appendingPathComponent(name)
      return FileManager.default.fileExists(atPath: url.path) ? (url, icon) : nil
    }
  }
  func refreshProviderCloudDrives(force: Bool = false) {
    let homePath = home.resolvingSymlinksInPath().standardizedFileURL.path
    guard force || homePath != providerCloudDrivesHomePath || Date().timeIntervalSince(providerCloudDrivesCheckedAt) >= 8 else { return }
    providerCloudDrivesCheckedAt = Date()
    providerCloudDrivesHomePath = homePath
    providerCloudDrives = NativeCloudDrives.discover(home: home)
  }
  func isCloudLocation(_ url: URL) -> Bool {
    let resolved = url.resolvingSymlinksInPath().standardizedFileURL
    if let cloudDrive, resolved == cloudDrive.resolvingSymlinksInPath().standardizedFileURL { return true }
    return providerCloudDrives.contains { $0.url == resolved }
  }
  var pinnedPaths: [String] { places.visible(defaultPaths: defaultPlaces.map { $0.0.path }).filter { !isCloudLocation(URL(fileURLWithPath: $0)) } }
  func savePlaces() { places.save(to: defaults); NotificationCenter.default.post(name: Self.placesChanged, object: defaults) }
  func togglePin(_ url: URL) {
    guard url.isFileURL, !isCloudLocation(url) else { return }
    places.toggle(url.standardizedFileURL.path, defaultPaths: defaultPlaces.map { $0.0.path }); savePlaces()
  }
  @discardableResult
  func reorderPin(_ path: String, at index: Int) -> Bool {
    guard pinnedPaths.contains(path) else { return false }
    places.insert([path], at: index, defaultPaths: defaultPlaces.map { $0.0.path }); savePlaces(); return true
  }
  @discardableResult
  func pinFolders(_ urls: [URL], at index: Int) async -> Bool {
    guard !urls.isEmpty, urls.count <= 10_000 else { return false }
    let trash = home.appendingPathComponent(".Trash").standardizedFileURL.path, cloud = cloudDrive?.resolvingSymlinksInPath().path
    let providerCloudPaths = Set(providerCloudDrives.map { $0.url.path })
    let valid = await Task.detached(priority: .userInitiated) {
      urls.allSatisfy { url in
        guard url.isFileURL, url.path.hasPrefix("/"), !url.path.contains("\0"), url.host == nil || url.host == "" || url.host == "localhost" else { return false }
        let path = url.standardizedFileURL.path, resolved = url.resolvingSymlinksInPath()
        guard resolved.path != cloud, !providerCloudPaths.contains(resolved.path), path != trash, !path.hasPrefix(trash + "/"), !resolved.pathComponents.contains(".Trash"), !resolved.pathComponents.contains(".Trashes"),
          let values = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]), values.isDirectory == true, values.isPackage != true else { return false }
        return true
      }
    }.value
    guard valid, !stopped else { return false }
    places.insert(urls.map { $0.standardizedFileURL.path }, at: index, defaultPaths: defaultPlaces.map { $0.0.path }); savePlaces(); return true
  }
  func pinTarget() -> URL? {
    if selectedPaths.isEmpty { return writable && !isCloudLocation(directory) ? directory : nil }
    let chosen = selectedEntries()
    return chosen.count == 1 && chosen[0].isDirectory && !chosen[0].isPackage && !viewingTrash && !isCloudLocation(chosen[0].url) ? chosen[0].url : nil
  }
  func rebuildSidebar() {
    refreshProviderCloudDrives()
    let scroll = sidebarScroll.contentView.bounds.origin
    sidebarDocument.subviews.forEach { $0.removeFromSuperview() }; sidebarRows = []; placeRows = []
    let rowHeight = max(32, ExplorerTypography.rowHeight)
    var y: CGFloat = 10
    func divider() { let line = SurfaceView(frame: NSRect(x: 20, y: y + 10, width: max(0, sidebar.bounds.width - 40), height: 1)); line.color = ExplorerPalette.border; line.identifier = NSUserInterfaceItemIdentifier("divider"); sidebarDocument.addSubview(line); y += 21 }
    func row(_ title: String, _ url: URL, _ icon: String, level: Int = 0, pinned: Bool = false, canEject: Bool = false) {
      let item = ExplorerSidebarRow(title: title, icon: icon, level: level, pinned: pinned, onOpen: { [weak self] in self?.navigate(to: url) })
      item.selected = directory == url; item.expanded = expanded.contains(url.path)
      if url.isFileURL { item.onExpand = { [weak self] in self?.toggleFolder(url) } }
      item.onOpenTab = { [weak self] in self?.openTab(at: url) }
      item.onContext = { [weak self] event in self?.sidebarMenu(url, canEject: canEject, event: event) }
      if canEject { item.onEject = { [weak self] in self?.ejectVolume(url) } }
      item.ejectEnabled = !busy && !ejectingVolumes.contains(url.path)
      item.placePath = pinned ? url.path : nil
      item.onDragUpdate = { [weak self, weak item] info, localY in self?.sidebarDrag(info, target: url, row: item, y: localY, pinned: pinned) ?? [] }
      item.onDrop = { [weak self, weak item] info, localY in self?.sidebarDrop(info, target: url, row: item, y: localY, pinned: pinned) ?? false }
      item.onDragExit = { [weak self] in self?.placeMarker.isHidden = true }
      item.tint = ExplorerPalette.place(icon); item.frame = NSRect(x: 8, y: y, width: max(0, sidebar.bounds.width - 16), height: rowHeight); y += rowHeight
      item.toolTip = url.path; sidebarDocument.addSubview(item); sidebarRows.append((url, item))
      if expanded.contains(url.path) {
        if let error = folderErrors[url.path] {
          let note = label(NL("无法访问"), size: 11, color: ExplorerPalette.secondary); note.toolTip = error
          note.frame = NSRect(x: 32 + CGFloat(min(level, 6)) * 12, y: y, width: max(0, sidebar.bounds.width - 44), height: 24); sidebarDocument.addSubview(note); y += 24
        } else if let children = folderChildren[url.path] {
          if children.isEmpty {
            let note = label(NL("没有子文件夹"), size: 11, color: ExplorerPalette.secondary)
            note.frame = NSRect(x: 32 + CGFloat(min(level, 6)) * 12, y: y, width: max(0, sidebar.bounds.width - 44), height: 24); sidebarDocument.addSubview(note); y += 24
          }
          for child in children { row(child.name, child.url, "folder", level: min(level + 1, 6)) }
        }
      }
      if pinned { placeRows.append((url, item, y)) }
    }
    row(NL("个人文件夹"), home, "folder"); divider()
    let icons = Dictionary(uniqueKeysWithValues: defaultPlaces.map { ($0.0.path, $0.1) })
    for path in pinnedPaths { let url = URL(fileURLWithPath: path); row(locationLabel(url), url, icons[path] ?? "folder", pinned: true) }
    divider()
    row(NL("此电脑"), URL(string: "explorer://computer")!, "computer")
    sidebarRows.last?.1.expanded = true; sidebarRows.last?.1.onExpand = nil
    row((try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Macintosh HD", URL(fileURLWithPath: "/"), "drive", level: 1)
    for volume in (try? NativeVolumes.list()) ?? [] where volume.path.hasPrefix("/Volumes/") && !providerCloudDrives.contains(where: { $0.url == volume.url.resolvingSymlinksInPath().standardizedFileURL }) {
      row(volume.name, volume.url, "drive", level: 1, canEject: volume.canEject)
    }
    if let cloudDrive { row("iCloud Drive", cloudDrive, "cloud") }
    for drive in providerCloudDrives { row(drive.name, drive.url, "cloud") }
    row(NL("回收站"), URL(string: "explorer://trash")!, "trash")
    for (title, icon) in [(NL("隔空投送"), "airdrop"), (NL("网络"), "network")] { row(title, URL(string: "explorer://\(icon)")!, icon) }
    sidebarDocument.frame.size.height = y + 8
    placeMarker.identifier = NSUserInterfaceItemIdentifier("marker"); placeMarker.isHidden = true; sidebarDocument.addSubview(placeMarker)
    sidebarScroll.contentView.scroll(to: NSPoint(x: 0, y: min(scroll.y, max(0, y + 8 - sidebarScroll.contentSize.height)))); sidebarScroll.reflectScrolledClipView(sidebarScroll.contentView)
    layoutSidebarRows()
  }
  func sidebarMenu(_ url: URL, canEject: Bool, event: NSEvent) {
    guard let window = view.window else { return }
    var items = [ExplorerMenuItem(title: NL("在新选项卡中打开"), icon: "plus", action: { [weak self] in self?.openTab(at: url) })]
    if url.isFileURL {
      items.append(ExplorerMenuItem(title: NL("在此处打开终端"), icon: "terminal", action: { [weak self] in self?.openTerminal(at: url) }))
      if !isCloudLocation(url) && !url.pathComponents.contains(".Trash") && !url.pathComponents.contains(".Trashes") {
        items.append(ExplorerMenuItem(title: pinnedPaths.contains(url.path) ? NL("从快速访问取消固定") : NL("固定到快速访问"), icon: "pin", action: { [weak self] in self?.togglePin(url) }))
      }
    }
    if canEject {
      items.append(ExplorerMenuItem(title: NL("推出"), icon: "eject", enabled: !busy && !ejectingVolumes.contains(url.path), divider: true, action: { [weak self] in self?.ejectVolume(url) }))
    }
    ExplorerMenu.show(items, at: window.convertPoint(toScreen: event.locationInWindow), owner: window)
  }
  func sidebarInsertion(_ info: NSDraggingInfo, target: URL, y: CGFloat, pinned: Bool) -> Int? {
    guard pinned, let index = pinnedPaths.firstIndex(of: target.path) else { return nil }
    if info.draggingPasteboard.availableType(from: [ExplorerSidebarRow.placeType]) != nil { return index + (y >= 18 ? 1 : 0) }
    guard y < 9 || y >= 27 else { return nil }
    let board = info.draggingPasteboard
    if dragValidation?.0 != info.draggingSequenceNumber || dragValidation?.1 != board.changeCount {
      let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
      let folders = !urls.isEmpty && urls.count <= 10_000 && urls.allSatisfy { url in
        guard let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else { return false }
        return values.isDirectory == true && values.isPackage != true
      }
      dragValidation = (info.draggingSequenceNumber, board.changeCount, folders)
    }
    return dragValidation?.2 == true ? index + (y >= 27 ? 1 : 0) : nil
  }
  func sidebarDrag(_ info: NSDraggingInfo, target: URL, row: ExplorerSidebarRow?, y: CGFloat, pinned: Bool) -> NSDragOperation {
    placeMarker.isHidden = true
    guard !busy, let row else { return [] }
    if target.absoluteString == "explorer://airdrop", info.draggingPasteboard.availableType(from: [ExplorerSidebarRow.placeType]) == nil, info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return .copy }
    if let index = sidebarInsertion(info, target: target, y: y, pinned: pinned), let place = placeRows.first(where: { $0.0.path == target.path }) {
      let after = index > (pinnedPaths.firstIndex(of: target.path) ?? 0)
      placeMarker.frame = NSRect(x: 16, y: (after ? place.2 : row.frame.minY) - 1, width: max(0, sidebarDocument.bounds.width - 32), height: 2); placeMarker.isHidden = false
      return info.draggingPasteboard.availableType(from: [ExplorerSidebarRow.placeType]) != nil ? .move : .copy
    }
    guard info.draggingPasteboard.availableType(from: [ExplorerSidebarRow.placeType]) == nil,
          !target.pathComponents.contains(".Trash") else { return [] }
    return dropOperation(info, target: target, fromTab: true)
  }
  func sidebarDrop(_ info: NSDraggingInfo, target: URL, row: ExplorerSidebarRow?, y: CGFloat, pinned: Bool) -> Bool {
    let operation = sidebarDrag(info, target: target, row: row, y: y, pinned: pinned)
    defer { placeMarker.isHidden = true; dragValidation = nil }
    guard !operation.isEmpty else { return false }
    if let index = sidebarInsertion(info, target: target, y: y, pinned: pinned) {
      if let path = info.draggingPasteboard.string(forType: ExplorerSidebarRow.placeType) { return reorderPin(path, at: index) }
      let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
      Task { @MainActor [weak self] in _ = await self?.pinFolders(urls, at: index) }; return !urls.isEmpty
    }
    if target.absoluteString == "explorer://airdrop" {
      let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
      guard !urls.isEmpty else { return false }
      guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else { operationError = NL("隔空投送不可用"); render(); return false }
      service.perform(withItems: urls); return true
    }
    return acceptFiles(info, at: target, fromTab: true)
  }
  func layoutSidebarRows() {
    let width = sidebarScroll.contentSize.width
    let reservedWidth = max(0, sidebarScroll.bounds.width - width)
    sidebarDocument.frame.size.width = width
    for item in sidebarDocument.subviews where item !== placeMarker {
      let rightInset: CGFloat = item is ExplorerSidebarRow ? 8 : item.identifier?.rawValue == "divider" ? 20 : 12
      item.frame.size.width = max(0, width - item.frame.minX - max(0, rightInset - reservedWidth))
    }
  }
  func toggleFolder(_ url: URL) {
    if expanded.contains(url.path) { expanded.remove(url.path); rebuildSidebar(); return }
    expanded.insert(url.path); readFolderChildren(url)
  }
  func readFolderChildren(_ url: URL) {
    folderChildren[url.path] = nil; folderErrors[url.path] = nil; rebuildSidebar()
    let hidden = showHidden
    Task { @MainActor [weak self] in
      do {
        let children = try await Task.detached { EntryQuery.apply(try DirectoryReader.read(url).entries, showHidden: hidden, query: "", sort: .name, ascending: true).filter { $0.isDirectory && !$0.isPackage && !$0.isSymbolicLink } }.value
        guard let self, self.showHidden == hidden else { return }; self.folderChildren[url.path] = children; self.rebuildSidebar()
      } catch {
        guard let self, self.showHidden == hidden else { return }; self.folderErrors[url.path] = error.localizedDescription; self.rebuildSidebar()
      }
    }
  }

  func sameLocation(_ left: URL, _ right: URL) -> Bool {
    left.isFileURL && right.isFileURL ? left.standardizedFileURL.path == right.standardizedFileURL.path : left == right
  }
  var locationLayout: String { "\(mode.rawValue):\(Int(iconSize)):\(compact):\(groupMode.rawValue):\(appliedFontSize)" }
  func itemFrame(_ index: Int) -> NSRect? {
    guard let row = displayRows.firstIndex(where: { $0.entry == index }) else { return nil }
    return mode == .details ? table.rect(ofRow: row) : collectionLayout.layoutAttributesForItem(at: IndexPath(item: row, section: 0))?.frame
  }
  func rememberLocationState() {
    guard isViewLoaded, !loading, pendingLocationState == nil, lastError == nil, snapshot.map({ sameLocation($0.directory, directory) }) == true else { return }
    let origin = fileScroll.contentView.bounds.origin
    let first: Int?
    if mode == .details {
      let rows = table.rows(in: table.visibleRect)
      first = rows.length > 0 ? (rows.location..<min(displayRows.count, rows.location + rows.length)).compactMap { entryIndex(at: $0) }.first : nil
    } else {
      first = collectionLayout.layoutAttributesForElements(in: collection.visibleRect).compactMap { $0.indexPath.flatMap { entryIndex(at: $0.item) } }.first
    }
    var state = BrowserLocationState(selection: selectionManager.state, savedSelectedPaths: Array(selectedPaths), origin: origin, layout: locationLayout)
    if let first, let frame = itemFrame(first) { state.anchor = entries[first].id; state.anchorOffset = NSPoint(x: frame.minX - origin.x, y: frame.minY - origin.y) }
    let current = tabs[activeTab].index
    tabs[activeTab].locationStates[current] = state
    // Transient state belongs to the tab, not global folder preferences or restart persistence.
    if tabs[activeTab].locationStates.count > 128 {
      for key in tabs[activeTab].locationStates.keys.sorted().filter({ $0 != current }).prefix(tabs[activeTab].locationStates.count - 128) { tabs[activeTab].locationStates.removeValue(forKey: key) }
    }
  }
  func prepareLocationState(_ state: BrowserLocationState) {
    pendingLocationState = state
    selectionManager.restoreSelection(state.selection)
  }
  func childLocation(from source: URL, in parent: URL) -> URL? {
    guard source.isFileURL, parent.isFileURL, source != parent else { return nil }
    let prefix = parent.path == "/" ? "/" : parent.path + "/"
    guard source.path.hasPrefix(prefix), let component = source.path.dropFirst(prefix.count).split(separator: "/").first else { return nil }
    return parent.appendingPathComponent(String(component), isDirectory: true)
  }
  func travelHistory(_ delta: Int) {
    let next = tabs[activeTab].index + delta
    guard tabs[activeTab].history.indices.contains(next) else { return }
    let source = directory; let wasSearch = searchActive
    rememberLocationState(); tabs[activeTab].index = next
    var state = tabs[activeTab].locationStates[next] ?? BrowserLocationState()
    if !wasSearch, tabs[activeTab].searchStates[next] == nil, let child = childLocation(from: source, in: directory) {
      state.requestedPaths = [child.path]; state.revealPath = child.path
    }
    prepareLocationState(state)
    if let record = tabs[activeTab].searchStates[next] {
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
  func restoreLocationState() {
    guard let state = pendingLocationState, !loading else { return }
    pendingLocationState = nil
    view.layoutSubtreeIfNeeded(); collection.layoutSubtreeIfNeeded()
    // The table's pinned header occupies the negative part of the clip coordinates.
    let top = mode == .details ? -(table.headerView?.frame.height ?? 0) : 0
    var point = state.layout == locationLayout ? state.origin : NSPoint(x: -fileScroll.contentInsets.left, y: top)
    if state.layout == locationLayout, let anchor = state.anchor, let index = entries.firstIndex(where: { $0.id == anchor }), let frame = itemFrame(index) {
      point = NSPoint(x: frame.minX - state.anchorOffset.x, y: frame.minY - state.anchorOffset.y)
    }
    if let document = fileScroll.documentView {
      content.scrollTo(point)
      if let path = state.revealPath, let index = entries.firstIndex(where: { $0.id == path }), let frame = itemFrame(index), !fileScroll.contentView.bounds.contains(frame) { document.scrollToVisible(frame) }
    }
  }

  func navigate(to url: URL, addHistory: Bool = true) {
    if let desktop { desktop.openFolder(url); return }
    let target = url.standardizedFileURL
    let source = directory
    if addHistory && (!sameLocation(target, source) || searchActive) {
      rememberLocationState()
      var state = BrowserLocationState()
      if !searchActive, let child = childLocation(from: source, in: target) {
        if let previous = tabs[activeTab].history.indices.reversed().first(where: { sameLocation(tabs[activeTab].history[$0], target) && tabs[activeTab].searchStates[$0] == nil && tabs[activeTab].locationStates[$0] != nil }) { state = tabs[activeTab].locationStates[previous]! }
        state.requestedPaths = [child.path]; state.revealPath = child.path
      }
      let end = tabs[activeTab].index
      tabs[activeTab].history = Array(tabs[activeTab].history.prefix(end + 1)) + [target]
      tabs[activeTab].locationStates = tabs[activeTab].locationStates.filter { $0.key <= end }
      tabs[activeTab].searchStates = tabs[activeTab].searchStates.filter { $0.key <= end }
      tabs[activeTab].index = tabs[activeTab].history.count - 1
      prepareLocationState(state)
    }
    operationError = nil; needsFullDiskAccess = false; search.stringValue = ""; searchActive = false; virtualLocation = ""; restoreView(target, touch: true); reload()
  }
  @objc func reload() {
    guard !stopped else { return }
    if pendingLocationState == nil {
      rememberLocationState()
      var state = tabs[activeTab].locationStates[tabs[activeTab].index] ?? BrowserLocationState()
      state.selection = selectionManager.state
      prepareLocationState(state)
    }
    automaticRead?.cancel(); automaticRead = nil; refreshWork?.cancel(); refreshWork = nil; refreshPending = false
    directoryWatcher.watch(directory.isFileURL && !searchActive ? directory : nil) { [weak self] in self?.scheduleAutomaticRefresh() }
    cancelInlineRename()
    ExplorerMenu.dismiss(); generation += 1; queryGeneration += 1; loadTask?.cancel(); queryTask?.cancel(); searchTask?.cancel()
    vcsStatus = nil; vcsGeneration += 1; vcsTask?.cancel(); vcsPendingRefresh = nil
    let token = generation, target = directory
    let keepContents = !loadingWithoutContents && (target.isFileURL || viewingTrash) && snapshot.map { sameLocation($0.directory, target) } == true
    startedAt = Date(); loading = true; lastError = nil
    loadingReplacesContents = !keepContents
    if !keepContents { snapshot = nil; entries = [] }
    addressBar.homeDirectory = home
    addressBar.SetNavigationState(AddressNavigationState(location: target, title: target.isFileURL ? nil : locationLabel(target), tab: tabs[activeTab].id))
    addressBar.showHidden = showHidden; search.placeholderString = NL("在{0}中搜索", locationLabel(target)); search.isEnabled = target.host != "airdrop"; searchBox.update()
    backButton.isEnabled = tabs[activeTab].index > 0; forwardButton.isEnabled = tabs[activeTab].index + 1 < tabs[activeTab].history.count; upButton.isEnabled = target.path != "/"
    rebuildTabs(); for (url, row) in sidebarRows { row.selected = url == target }
    if keepContents { updateStatus() } else { render() }
    if target.absoluteString == "explorer://trash" || viewingTrash {
      let store = trashStore
      let task = Task.detached(priority: .userInitiated) { try store.list(target.scheme == "explorer" ? nil : target) }; loadTask = task
      Task { @MainActor [weak self] in
        do { let result = try await task.value; guard let self, self.generation == token else { return }; self.snapshot = result; self.recompute() }
        catch { guard let self, self.generation == token else { return }; self.loading = false; self.snapshot = nil; self.entries = []; self.lastError = error.localizedDescription; self.render() }
      }
      return
    }
    if target.scheme == "explorer" {
      loading = false; upButton.isEnabled = false; snapshot = DirectorySnapshot(directory: target, entries: [], skippedCount: 0, elapsedMilliseconds: 0)
      specialView.show(target.host ?? "computer"); render(); restoreLocationState(); return
    }
    let task = Task.detached(priority: .userInitiated) { try DirectoryReader.read(target) }; loadTask = task
    Task { @MainActor [weak self] in
      do { let result = try await task.value; guard let self, self.generation == token else { return }; self.snapshot = result; self.recompute(); self.refreshVCS() }
      catch { guard let self, self.generation == token else { return }; self.loading = false; self.snapshot = nil; self.entries = []; self.lastError = self.errorMessage(error); self.render() }
    }
  }
  func scheduleAutomaticRefresh() {
    guard !stopped, directory.isFileURL, !searchActive else { return }
    refreshPending = true
    guard refreshWork == nil else { return }
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }; self.refreshWork = nil; self.refreshAutomatically()
    }
    refreshWork = work; DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
  }
  var automaticRefreshBlocked: Bool {
    busy || loading || renamingEntry != nil || addressBar.editing || NSEvent.pressedMouseButtons != 0 || view.window.map { ExplorerDialogs.isPresenting(in: $0) || $0.attachedSheet != nil } == true
  }
  func refreshVisibleIcons() {
    guard !stopped, !loading else { return }
    if mode == .details {
      guard let column = table.tableColumns.firstIndex(where: { $0.identifier.rawValue == "name" }) else { return }
      let rows = table.rows(in: table.visibleRect)
      guard rows.location != NSNotFound else { return }
      for row in rows.location..<NSMaxRange(rows) { (table.view(atColumn: column, row: row, makeIfNecessary: false) as? NameCell)?.icon.refresh() }
    } else {
      for item in collection.visibleItems() { (item as? IconItem)?.icon.refresh() }
    }
  }
  func refreshAutomatically() {
    guard !stopped, refreshPending, directory.isFileURL, !searchActive else { return }
    if automaticRefreshBlocked || automaticRead != nil { scheduleAutomaticRefresh(); return }
    refreshPending = false
    let target = directory, navigation = generation, queryToken = queryGeneration, order = sort, direction = ascending, foldersFirst = foldersFirst, hidden = showHidden, query = search.stringValue
    let task = Task.detached(priority: .utility) {
      let snapshot = try DirectoryReader.read(target)
      try Task.checkCancellation()
      return (snapshot, EntryQuery.apply(snapshot.entries, showHidden: hidden, query: query, sort: order, ascending: direction, foldersFirst: foldersFirst))
    }
    automaticRead = task
    Task { @MainActor [weak self] in
      do {
        let (snapshot, values) = try await task.value
        guard let self, !self.stopped, self.generation == navigation, self.directory == target else { return }
        self.automaticRead = nil
        guard self.queryGeneration == queryToken, !self.automaticRefreshBlocked else { self.scheduleAutomaticRefresh(); return }
        self.snapshot = snapshot
        if self.entries != values || self.lastError != nil {
          let origin = self.fileScroll.contentView.bounds.origin
          self.entries = values; self.lastError = nil
          self.render(); self.view.layoutSubtreeIfNeeded()
          self.content.scrollTo(origin)
          self.refreshVCS(force: true)
          self.automaticRefreshCount += 1
        }
        if self.refreshPending { self.scheduleAutomaticRefresh() }
      } catch {
        guard let self, !self.stopped, self.generation == navigation else { return }
        self.automaticRead = nil
        if error is CancellationError { return }
        if self.automaticRefreshBlocked { self.scheduleAutomaticRefresh(); return }
        self.entries = []; self.selectedPaths = []; self.snapshot = nil; self.lastError = self.errorMessage(error); self.render()
      }
    }
  }
  func stopObserving() {
    guard !stopped else { return }; stopped = true; generation += 1; queryGeneration += 1
    secondaryBrowser?.stopObserving()
    selectionManager.endTracking()
    addressBar.RevertEditChanges()
    directoryWatcher.stop(); automaticRead?.cancel(); reconnectTask?.cancel(); reconnectTask = nil; refreshWork?.cancel(); refreshWork = nil
    loadTask?.cancel(); queryTask?.cancel(); searchTask?.cancel()
    vcsGeneration += 1; vcsTask?.cancel(); vcsPendingRefresh = nil
    paneReadTask?.cancel(); paneEntry = nil; panePreview = nil
    inputNavigation?.close(); inputNavigation = nil; preferencesWork?.cancel(); vcsTimer?.invalidate(); vcsTimer = nil; groupingTimer?.invalidate(); groupingTimer = nil
    if let focusObserver { NotificationCenter.default.removeObserver(focusObserver); self.focusObserver = nil }
    if let preferencesObserver { NotificationCenter.default.removeObserver(preferencesObserver); self.preferencesObserver = nil }
    if let inputMonitor { NSEvent.removeMonitor(inputMonitor); self.inputMonitor = nil }
    if let paletteObserver { NotificationCenter.default.removeObserver(paletteObserver); self.paletteObserver = nil }
    if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver); self.settingsObserver = nil }
  }

  func recompute() {
    let descriptor = table.sortDescriptors.first
    if descriptor?.key != sort.rawValue || descriptor?.ascending != ascending {
      syncingSortDescriptors = true
      table.sortDescriptors = [NSSortDescriptor(key: sort.rawValue, ascending: ascending)]
      syncingSortDescriptors = false
    }
    for column in table.tableColumns { (column.headerCell as? ExplorerHeaderCell)?.ascending = column.identifier.rawValue == sort.rawValue ? ascending : nil }; table.headerView?.needsDisplay = true
    guard let snapshot else { return }; queryGeneration += 1; queryTask?.cancel()
    if directory.isFileURL && !searchActive && sameLocation(snapshot.directory, directory) {
      addressBar.breadcrumbBar.SetCurrentFolderContainsSubFolders(snapshot.entries.contains {
        $0.isDirectory && !$0.isPackage && (showHidden || !$0.isHidden)
      })
    }
    let token = queryGeneration, navigation = generation, hidden = showHidden, query = searchActive ? "" : search.stringValue, order = sort, direction = ascending, foldersFirst = foldersFirst
    let task = Task.detached(priority: .userInitiated) { EntryQuery.apply(snapshot.entries, showHidden: hidden, query: query, sort: order, ascending: direction, foldersFirst: foldersFirst) }; queryTask = task
    Task { @MainActor [weak self] in
      let result = await task.value; guard let self, self.queryGeneration == token, self.generation == navigation else { return }
      self.entries = result.map { entry in var value = entry; value.vcsMark = self.vcsStatus?.statesByPath[entry.id]?.mark; return value }; self.loading = false; self.displayedMilliseconds = Date().timeIntervalSince(self.startedAt) * 1000; self.render(); self.restoreLocationState()
    }
  }
  func updateLoadingPlaceholder(needed: Bool) {
    guard needed else {
      loadingPlaceholderGeneration = nil
      loadingView.isHidden = true
      return
    }
    guard loadingPlaceholderGeneration != generation else { return }
    let token = generation
    loadingPlaceholderGeneration = token
    loadingView.isHidden = true
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(150)) { [weak self] in
      guard let self, !self.stopped, self.generation == token,
            self.loadingPlaceholderGeneration == token, self.loadingWithoutContents else { return }
      self.loadingView.isHidden = false
    }
  }

  func render(remappingSelection oldTopology: FileSelectionTopology? = nil) {
    if renamingEntry != nil { updateStatus(); return }
    let loading = loadingWithoutContents
    readClipboard()
    sizeSlider.doubleValue = Double(iconSize); sizeValue.stringValue = "\(Int(iconSize))"
    syncingSelection = true
    selectionManager.endTracking()
    let document: NSView = mode == .details ? table : collection
    content.rememberDocumentOrigin(beforeInstalling: document)
    fileScroll.isHidden = desktop == nil && (loading || (mode == .details && entries.isEmpty))
    let previousTopology = selectionManager.topology
    rebuildGroups()
    let canResolveSelection = pendingLocationState == nil || snapshot.map { sameLocation($0.directory, directory) } == true
    if !self.loading && canResolveSelection {
      let requested = pendingLocationState?.requestedPaths
      if let requested {
        selectionManager.replaceSelection(paths: requested, notify: false)
        pendingLocationState?.requestedPaths = nil
      }
      if requested == nil, let oldTopology { selectionManager.OnGroupByChanged(previous: oldTopology) }
      selectionManager.OnCollectionEvent(previous: previousTopology)
    }
    table.reloadData(); collection.reloadData()
    content.install(document)
    projectSelection(reloading: true)
    syncingSelection = false
    emptyLabel.stringValue = lastError == nil ? (search.stringValue.isEmpty ? NL("此文件夹为空") : NL("没有匹配的项目")) : NL("无法显示此位置")
    let special = directory.scheme == "explorer" && !viewingTrash
    specialView.isHidden = !special
    let empty = !loading && entries.isEmpty && !special
    emptyLabel.isHidden = !empty; emptyIcon.isHidden = !empty
    emptyIcon.image = desktop != nil ? nil : search.stringValue.isEmpty ? ExplorerIcons.folder(size: 68) : ExplorerIcons.image("search", size: 42, color: ExplorerPalette.secondary)
    updateLoadingPlaceholder(needed: desktop == nil && loading && !special)
    if desktop != nil { emptyLabel.isHidden = true; emptyIcon.isHidden = true; emptyState.isHidden = true }
    spinner.stopAnimation(nil); spinner.isHidden = true
    if lastError == nil { lastError = operationError }
    errorBar.color = lastError == nil ? ExplorerPalette.surface : ExplorerPalette.errorSurface
    errorLabel.textColor = lastError == nil ? ExplorerPalette.text : ExplorerPalette.errorText
    privacySettings.isHidden = lastError == nil || !(needsFullDiskAccess || lastError?.contains(NL("完全磁盘访问权限")) == true || lastError?.contains(NL("部分回收站无法读取，请检查访问权限后再清空。")) == true)
    errorClose.isHidden = lastError == nil; exitSearch.isHidden = lastError != nil || !searchActive
    errorLabel.stringValue = lastError ?? (searchActive ? NL("“{0}” 的搜索结果 · {1} 个匹配项目", search.stringValue, entries.count) : "")
    errorLabel.toolTip = lastError
    updateStatus(); updatePane(); view.needsLayout = true
    if !self.loading, let pendingRename, entries.contains(where: { $0.id == pendingRename }) {
      self.pendingRename = nil
      DispatchQueue.main.async { [weak self] in guard let self, self.selectedPaths == [pendingRename] else { return }; self.renameSelected() }
    }
    view.window?.title = "\(locationLabel(directory)) — Mac Explorer"
  }
  func updateStatus() {
    for (url, row) in sidebarRows { row.ejectEnabled = !busy && !ejectingVolumes.contains(url.path) }
    let count = selectedEntryCount, total = selectedBytes
    status.stringValue = loading ? NL("正在读取…") : NL("{0} 个项目", entries.count) + ((count == 0) ? "" : NL("     已选择 {0} 个项目", count)) + (total > 0 ? "     \(ExplorerFormat.size(total))" : "") + (message.isEmpty ? (showHidden ? NL("     显示隐藏的项目") : "") : "     \(message)")
    commands["cut"]?.isEnabled = count > 0 && !busy && !viewingTrash; commands["copy"]?.isEnabled = count > 0 && !busy
    commands["paste"]?.isEnabled = (!clipboard.isEmpty || filePasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])) && !busy && writable
    let network = networkDeletionHint
    commands["rename"]?.isEnabled = count == 1 && !busy && !viewingTrash; commands["trash"]?.isEnabled = count > 0 && !busy && !viewingTrash && !network
    commands["trash"]?.toolTip = network ? NL("暂不支持删除网络项目。") : NL("删除") + " " + shortcutHint("trash")
    commands["airdrop"]?.isEnabled = count > 0 && !busy; commands["terminal"]?.isEnabled = directory.isFileURL && !busy
    commands["undo"]?.isEnabled = !undoChanges.isEmpty && !busy; commands["refresh"]?.isEnabled = !busy
    commands["batchRename"]?.isEnabled = count >= 2 && !busy && !viewingTrash
    if let vcsStatus, vcsStatus.error == nil { status.stringValue += "     \(vcsStatus.kind == .git ? "Git" : "SVN") · \(vcsStatus.branch)" }
    if !directory.isFileURL { status.stringValue = locationLabel(directory) }
    newButton.isEnabled = !busy && writable; detailViewButton.active = mode == .details; iconViewButton.active = mode == .icons; previewButton.active = paneMode == "preview"
  }
  func configureCollectionLayout() {
    if desktop != nil { mode = .icons; paneMode = ""; groupMode = .none }
    guard mode != .details else { return }
    collection.autoresizingMask = mode == .list ? [.height] : [.width]
    // Give each layout organization its own instance, as recommended by AppKit.
    if collectionLayout.mode != mode {
      collectionLayout = ExplorerCollectionLayout()
      collectionLayout.mode = mode
      if isViewLoaded { collection.collectionViewLayout = collectionLayout }
    }
    collectionLayout.mode = mode; collectionLayout.iconSize = iconSize; collectionLayout.compact = compact
  }
  func updateMode(persist: Bool = true) {
    configureCollectionLayout(); table.rowHeight = preferredRowHeight
    if mode != .details { collectionLayout.invalidateLayout() }
    sizeSlider.doubleValue = Double(iconSize); sizeValue.stringValue = "\(Int(iconSize))"
    if persist { saveView() }; render(); view.window?.makeFirstResponder(mode == .details ? table : collection)
  }
  func setView(_ layout: ExplorerLayoutMode, size: CGFloat? = nil) { mode = layout; if let size { iconSize = size }; updateMode() }
  @objc func resizeIcons() { iconSize = CGFloat((sizeSlider.doubleValue / 8).rounded() * 8); updateMode() }

  func errorMessage(_ error: Error, at context: URL? = nil) -> String {
    let failure = NativeFileFailure.describe(error, at: context ?? directory, networkLocation: fileErrorNetworkLocation)
    needsFullDiskAccess = failure.offersPrivacySettings
    return failure.message
  }
  // Cached mount classification keeps menu/selection updates free of network I/O.
  var deletionNetworkLocation: ((URL) -> Bool?)? {
    didSet { selectedNetworkRows = networkRows(in: selectedRows); updateHiddenNetwork() }
  }
#if EXPLORER_DELETION_TESTS
  var prepareDeletionItems: @Sendable ([URL]) throws -> [PreparedDeletion] = { try PreparedDeletion.prepare($0) }
#endif
  var reconnectServer: (String) async throws -> URL? = { try await NativeNetwork.shared.connection($0) }
  deinit { paneReadTask?.cancel(); vcsTask?.cancel(); reconnectTask?.cancel(); groupingTimer?.invalidate(); vcsTimer?.invalidate(); if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }; preferencesWork?.cancel(); if let preferencesObserver { NotificationCenter.default.removeObserver(preferencesObserver) }; loadTask?.cancel(); queryTask?.cancel(); searchTask?.cancel(); automaticRead?.cancel(); refreshWork?.cancel(); if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }; if let paletteObserver { NotificationCenter.default.removeObserver(paletteObserver) }; if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) } }
}
