import CoreServices
import Foundation

public enum SpotlightSearch {
  /// Escapes characters that have special meaning inside an MDQuery string literal.
  private static func escape(_ text: String) -> String {
    var out = ""
    out.reserveCapacity(text.count)
    for ch in text {
      switch ch {
      case "\\", "\"", "'", "*", "?":
        out.append("\\")
        out.append(ch)
      default:
        out.append(ch)
      }
    }
    return out
  }

  /// Returns `nil` when Spotlight is unavailable or not applicable (e.g. network volume, temporary folder, or empty index),
  /// allowing the caller to fall back cleanly to recursive filesystem traversal.
  public static func search(
    in directory: URL,
    query: String,
    showHidden: Bool,
    filters: FileSearchFilters,
    limit: Int = 1_000
  ) throws -> FileSearchResult? {
    try Task.checkCancellation()
    guard directory.isFileURL, !query.isEmpty else { return nil }

    let resolvedDir = directory.resolvingSymlinksInPath().standardizedFileURL
    let dirPath = resolvedDir.path
    // Skip Spotlight for temporary/system-transient directories that macOS intentionally excludes from mds indexing.
    if dirPath.hasPrefix("/tmp/") || dirPath == "/tmp" || dirPath.hasPrefix("/private/tmp/") || dirPath.hasPrefix("/private/var/folders/") || dirPath.hasPrefix("/var/folders/") {
      return nil
    }
    if let values = try? resolvedDir.resourceValues(forKeys: [.volumeIsLocalKey]), values.volumeIsLocal == false {
      return nil
    }

    let escaped = escape(query)
    let predicate: String
    if filters.searchContent {
      predicate = "(kMDItemFSName == \"*\(escaped)*\"cdw || kMDItemTextContent == \"*\(escaped)*\"cdw)"
    } else {
      predicate = "kMDItemFSName == \"*\(escaped)*\"cdw"
    }

    guard let mdQuery = MDQueryCreate(kCFAllocatorDefault, predicate as CFString, nil, nil) else {
      return nil
    }
    MDQuerySetSearchScope(mdQuery, [dirPath as CFString] as CFArray, 0)
    MDQuerySetMaxCount(mdQuery, limit + 200)

    let executed = MDQueryExecute(mdQuery, CFOptionFlags(kMDQuerySynchronous.rawValue))
    guard executed else { return nil }
    try Task.checkCancellation()

    let count = MDQueryGetResultCount(mdQuery)
    guard count > 0 else { return nil }

    var matches: [FileEntry] = []
    matches.reserveCapacity(min(count, limit))
    let prefix = dirPath.hasSuffix("/") ? dirPath : dirPath + "/"
    var truncated = count >= limit + 200

    for idx in 0..<count {
      if idx & 31 == 0 { try Task.checkCancellation() }
      guard let rawPtr = MDQueryGetResultAtIndex(mdQuery, idx) else { continue }
      let item = Unmanaged<MDItem>.fromOpaque(rawPtr).takeUnretainedValue()
      guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String else { continue }
      if path == dirPath || !path.hasPrefix(prefix) { continue }

      let relative = String(path.dropFirst(prefix.count))
      if !showHidden {
        if relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
      }
      let displayBase = directory.standardizedFileURL
      let url = displayBase.path == dirPath ? URL(fileURLWithPath: path) : displayBase.appendingPathComponent(relative)
      if filters.scope == .folder {
        let parent = URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL.path
        if parent != dirPath { continue }
      }
      guard let entry = DirectoryReader.entry(at: url) else { continue }
      if !showHidden && entry.isHidden { continue }
      if !filters.matches(entry) { continue }
      matches.append(entry)
      if matches.count >= limit {
        truncated = true
        break
      }
    }

    return FileSearchResult(entries: matches, truncated: truncated, skipped: 0)
  }
}
