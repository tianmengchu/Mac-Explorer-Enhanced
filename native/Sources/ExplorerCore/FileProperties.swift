import Foundation
import Darwin

public struct FileProperties: Sendable {
  public let size: Int64
  public let allocated: Int64
  public let files: Int
  public let folders: Int
  public let skipped: Int
  public let symlinks: Int
  public let readOnly: Bool?
  public let created: Date?
  public let modified: Date?
  public let metadata: FilePropertyMetadata?
}

public struct FilePropertyMetadata: Sendable {
  public let identity: String
  public let owner: UInt32
  public let group: UInt32
  public let permissions: String
  public let hardLinks: UInt16
  public let accessed: Date
  public let linkTarget: String?
}

public enum FilePropertiesReader {
  public static func read(_ inputs: [URL]) throws -> FileProperties {
    try Task.checkCancellation()
    let paths = Array(Set(inputs.map { $0.standardizedFileURL.path }))
    guard !inputs.isEmpty, inputs.allSatisfy({ $0.isFileURL && ($0.host == nil || $0.host == "" || $0.host == "localhost") && $0.path.hasPrefix("/") && !$0.path.contains("\0") }) else { throw CocoaError(.fileReadInvalidFileName) }
    func info(_ path: String) throws -> stat {
      var value = stat()
      guard path.withCString({ Darwin.lstat($0, &value) }) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path]) }
      return value
    }
    var directories = Set<String>()
    for path in paths { if try info(path).st_mode & S_IFMT == S_IFDIR { directories.insert(path) } }
    let roots = paths.filter { path in
      var ancestor = (path as NSString).deletingLastPathComponent
      while ancestor != path && !ancestor.isEmpty {
        if directories.contains(ancestor) { return false }
        if ancestor == "/" { break }
        ancestor = (ancestor as NSString).deletingLastPathComponent
      }
      return true
    }
    let rootSet = Set(roots)
    var queue = roots, seen = Set<String>(), size: Int64 = 0, allocated: Int64 = 0
    var files = 0, folders = 0, skipped = 0, symlinks = 0
    while let current = queue.popLast() {
      try Task.checkCancellation()
      let value: stat
      do { value = try info(current) } catch { if rootSet.contains(current) { throw error }; skipped += 1; continue }
      if value.st_mode & S_IFMT == S_IFDIR {
        if !rootSet.contains(current) { folders += 1 }
        do { queue += try FileManager.default.contentsOfDirectory(atPath: current).map { URL(fileURLWithPath: current).appendingPathComponent($0).path } }
        catch { skipped += 1 }
      } else {
        files += 1; size += value.st_size
        if value.st_mode & S_IFMT == S_IFLNK { symlinks += 1 }
        if seen.insert("\(value.st_dev):\(value.st_ino)").inserted { allocated += value.st_blocks * 512 }
      }
    }
    try Task.checkCancellation()
    let readOnly: Bool? = paths.count == 1 ? paths[0].withCString { Darwin.access($0, W_OK) != 0 } : nil
    // Read dates after the scan, rather than reusing the directory listing snapshot.
    let latest = paths.count == 1 ? try info(paths[0]) : nil
    func date(_ value: timespec) -> Date { Date(timeIntervalSince1970: Double(value.tv_sec) + Double(value.tv_nsec) / 1_000_000_000) }
    let created: Date?
    if let latest {
      let birth = latest.st_birthtimespec
      // Negative Unix timestamps are valid. For an all-zero stat value, ask the
      // filesystem's optional creation-date API instead of inventing an unavailable date.
      if birth.tv_sec == 0 && birth.tv_nsec == 0 {
        created = (try? URL(fileURLWithPath: paths[0]).resourceValues(forKeys: [.creationDateKey]))?.creationDate
      } else { created = date(birth) }
    } else { created = nil }
    let modified = latest.map { date($0.st_mtimespec) }
    let metadata = latest.map { value in
      FilePropertyMetadata(identity: "\(value.st_dev):\(value.st_ino):\(value.st_birthtimespec.tv_sec):\(value.st_birthtimespec.tv_nsec)",
        owner: value.st_uid, group: value.st_gid, permissions: String(value.st_mode & 0o7777, radix: 8), hardLinks: value.st_nlink,
        accessed: date(value.st_atimespec), linkTarget: value.st_mode & S_IFMT == S_IFLNK ? try? FileManager.default.destinationOfSymbolicLink(atPath: paths[0]) : nil)
    }
    return FileProperties(size: size, allocated: allocated, files: files, folders: folders, skipped: skipped, symlinks: symlinks, readOnly: readOnly, created: created, modified: modified, metadata: metadata)
  }
}

public struct FilePropertyWriteRequest: Sendable {
  public var hidden: Bool?
  public var locked: Bool?
  public var posixMode: UInt16?
  public init(hidden: Bool? = nil, locked: Bool? = nil, posixMode: UInt16? = nil) {
    self.hidden = hidden; self.locked = locked; self.posixMode = posixMode
  }
  public var isEmpty: Bool { hidden == nil && locked == nil && posixMode == nil }
}

public enum FilePropertiesWriter {
  public static func apply(_ request: FilePropertyWriteRequest, to url: URL, expectedIdentity: String? = nil) throws {
    guard !request.isEmpty else { return }
    guard url.isFileURL, url.path.hasPrefix("/"), !url.path.contains("\0") else { throw CocoaError(.fileWriteInvalidFileName) }
    var targetURL = url.standardizedFileURL
    let path = targetURL.path

    func currentStat() throws -> stat {
      var st = stat()
      guard path.withCString({ Darwin.lstat($0, &st) }) == 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
      }
      return st
    }
    func identity(_ st: stat) -> String {
      "\(st.st_dev):\(st.st_ino):\(st.st_birthtimespec.tv_sec):\(st.st_birthtimespec.tv_nsec)"
    }

    let before = try currentStat()
    if let expectedIdentity, identity(before) != expectedIdentity {
      throw NSError(domain: "MacExplorer.Properties", code: 1, userInfo: [NSLocalizedDescriptionKey: NL("目标文件已变更，已取消属性修改。")])
    }
    if (before.st_mode & S_IFMT) == S_IFLNK && (request.posixMode != nil || request.locked != nil) {
      throw NSError(domain: "MacExplorer.Properties", code: 4, userInfo: [NSLocalizedDescriptionKey: NL("符号链接不支持修改权限或锁定状态。")])
    }

    // Unlock first if requested so subsequent chmod/hidden writes succeed.
    if request.locked == false {
      var rv = URLResourceValues(); rv.isUserImmutable = false
      try targetURL.setResourceValues(rv)
      if request.posixMode == nil, path.withCString({ Darwin.access($0, W_OK) != 0 }) {
        let writableMode = mode_t((before.st_mode & 0o7777) | 0o200)
        guard path.withCString({ Darwin.chmod($0, writableMode) }) == 0 else {
          throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
        }
      }
    }

    if let mode = request.posixMode {
      guard path.withCString({ Darwin.chmod($0, mode_t(mode & 0o7777)) }) == 0 else {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
      }
      let verified = try currentStat()
      guard UInt16(verified.st_mode & 0o7777) == (mode & 0o7777) else {
        throw NSError(domain: "MacExplorer.Properties", code: 2, userInfo: [NSLocalizedDescriptionKey: NL("权限写入未能生效。")])
      }
    }

    if let hidden = request.hidden {
      var rv = URLResourceValues(); rv.isHidden = hidden
      try targetURL.setResourceValues(rv)
      targetURL.removeAllCachedResourceValues()
      let readBack = (try? targetURL.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? false
      if !targetURL.lastPathComponent.hasPrefix("."), readBack != hidden {
        throw NSError(domain: "MacExplorer.Properties", code: 3, userInfo: [NSLocalizedDescriptionKey: NL("隐藏属性未能生效。")])
      }
    }

    // Lock last so all other attribute writes above succeed first.
    if request.locked == true {
      var rv = URLResourceValues(); rv.isUserImmutable = true
      try targetURL.setResourceValues(rv)
    }
  }
}
