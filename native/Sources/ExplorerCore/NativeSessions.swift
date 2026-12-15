import Foundation

public struct NativeSavedTab: Codable, Sendable {
  public let history: [String]
  public let index: Int
  public let selectedPaths: [String]
  public let scrollX: Double
  public let scrollY: Double
  public let layout: String
  public let anchor: String?
  public let searchQuery: String?
  public let searchFilters: [String: String]?

  public init(history: [String], index: Int, selectedPaths: [String] = [], scrollX: Double = 0, scrollY: Double = 0, layout: String = "", anchor: String? = nil, searchQuery: String? = nil, searchFilters: [String: String]? = nil) {
    self.history = history; self.index = index; self.selectedPaths = selectedPaths
    self.scrollX = scrollX; self.scrollY = scrollY; self.layout = layout; self.anchor = anchor
    self.searchQuery = searchQuery; self.searchFilters = searchFilters
  }
}

public struct NativeSavedWindow: Codable, Sendable {
  public let locations: [String]
  public let frame: String
  public let activeTab: Int?
  public let tabs: [NativeSavedTab]?
  public let dualPane: Bool?
  public let dualPaneRatio: Double?
  public let secondaryActiveTab: Int?
  public let secondaryTabs: [NativeSavedTab]?
  public init(locations: [String], frame: String, activeTab: Int? = nil, tabs: [NativeSavedTab]? = nil, dualPane: Bool? = nil, dualPaneRatio: Double? = nil, secondaryActiveTab: Int? = nil, secondaryTabs: [NativeSavedTab]? = nil) {
    self.locations = locations; self.frame = frame; self.activeTab = activeTab; self.tabs = tabs
    self.dualPane = dualPane; self.dualPaneRatio = dualPaneRatio; self.secondaryActiveTab = secondaryActiveTab; self.secondaryTabs = secondaryTabs
  }
}
public enum NativeSessions {
  public static let restoreAfterQuitKey = "restoreWindowsAfterQuit"
  public static func validLocation(_ value: String) -> URL? {
    guard value.utf8.count <= 32768, !value.contains("\0"), let url = URL(string: value) else { return nil }
    if url.isFileURL, url.path.hasPrefix("/"), url.query == nil, url.fragment == nil, url.user == nil, url.password == nil, url.host == nil || url.host == "" || url.host == "localhost" { return url }
    if url.scheme == "explorer", ["computer", "trash", "airdrop", "network"].contains(url.host ?? ""), url.query == nil, url.fragment == nil { return url }
    return nil
  }
  private static func sanitizeTabs(_ list: [NativeSavedTab]?) -> [NativeSavedTab]? {
    let cleaned: [NativeSavedTab]? = list.map { items in
      items.prefix(100).compactMap { tab -> NativeSavedTab? in
        let validHistory = Array(tab.history.filter { validLocation($0) != nil }.prefix(64))
        guard !validHistory.isEmpty else { return nil }
        let idx = max(0, min(tab.index, validHistory.count - 1))
        let paths = Array(tab.selectedPaths.filter { $0.utf8.count <= 32768 && !$0.contains("\0") }.prefix(500))
        let x = tab.scrollX.isFinite ? tab.scrollX : 0
        let y = tab.scrollY.isFinite ? tab.scrollY : 0
        return NativeSavedTab(history: validHistory, index: idx, selectedPaths: paths, scrollX: x, scrollY: y, layout: String(tab.layout.prefix(128)), anchor: tab.anchor.map { String($0.prefix(4096)) }, searchQuery: tab.searchQuery.map { String($0.prefix(1024)) }, searchFilters: tab.searchFilters)
      }
    }
    return cleaned?.isEmpty == false ? cleaned : nil
  }
  private static func sanitize(_ window: NativeSavedWindow) -> NativeSavedWindow {
    let locs = Array(window.locations.filter { validLocation($0) != nil }.prefix(100))
    let frame = String(window.frame.prefix(512))
    let cleanTabs = sanitizeTabs(window.tabs)
    let validActive = window.activeTab.map { max(0, min($0, max(0, (cleanTabs?.count ?? locs.count) - 1))) }
    let cleanSecondary = sanitizeTabs(window.secondaryTabs)
    let validSecondaryActive = window.secondaryActiveTab.map { max(0, min($0, max(0, (cleanSecondary?.count ?? 1) - 1))) }
    let validRatio = window.dualPaneRatio.flatMap { ($0.isFinite && $0 >= 0.25 && $0 <= 0.75) ? $0 : nil }
    return NativeSavedWindow(locations: locs, frame: frame, activeTab: validActive, tabs: cleanTabs, dualPane: window.dualPane, dualPaneRatio: validRatio, secondaryActiveTab: validSecondaryActive, secondaryTabs: cleanSecondary)
  }
  public static func load(_ defaults: UserDefaults) -> [NativeSavedWindow] {
    guard let data = defaults.data(forKey: "nativeWindows"), data.count <= 4 * 1024 * 1024, let windows = try? JSONDecoder().decode([NativeSavedWindow].self, from: data) else { return [] }
    return windows.prefix(12).map(sanitize).filter { !$0.locations.isEmpty }
  }
  public static func save(_ windows: [NativeSavedWindow], to defaults: UserDefaults) throws {
    let valid = windows.prefix(12).map(sanitize)
    defaults.set(try JSONEncoder().encode(valid), forKey: "nativeWindows")
  }
}


/// Explicit paths and saved sessions take precedence over the default landing page.
public enum NativeStartLocation: String, Sendable {
  case desktop, home, computer, custom
  public static let preferenceKey = "startLocation"
  public static let customPathKey = "startFolderPath"
  public static func load(_ defaults: UserDefaults) -> Self {
    defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .desktop
  }
  public func url(home: URL, defaults: UserDefaults = .standard) -> URL {
    if self == .desktop {
      let desktop = home.appendingPathComponent("Desktop", isDirectory: true)
      if (try? desktop.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return desktop }
      return home
    }
    if self == .computer { return URL(string: "explorer://computer")! }
    if self == .custom, let path = defaults.string(forKey: Self.customPathKey), path.hasPrefix("/"), !path.contains("\0") {
      let folder = URL(fileURLWithPath: path, isDirectory: true)
      if (try? folder.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true { return folder }
    }
    return home
  }
  public static func initialURL(explicit: String?, defaults: UserDefaults, home: URL) -> URL {
    if let explicit { return NativeSessions.validLocation(explicit) ?? URL(fileURLWithPath: explicit) }
    return load(defaults).url(home: home, defaults: defaults)
  }
}
