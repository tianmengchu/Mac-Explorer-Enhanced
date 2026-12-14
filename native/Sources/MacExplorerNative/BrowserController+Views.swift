import AppKit
import ExplorerCore
import Quartz

extension BrowserController {
  func saveView(group: String = "layout") {
    if desktop != nil { return }
    guard directory.isFileURL || directory.scheme == "explorer" else { return }
    let key = directory.isFileURL ? directory.path : directory.absoluteString
    savedFolderViews = defaults.dictionary(forKey: "folderViews") as? [String: [String: Any]] ?? [:]
    let global = defaults.dictionary(forKey: "defaultFolderView") ?? [:]
    var current = savedFolderViews[key] ?? [:]
    if group == "grouping" {
      current["groupBy"] = groupMode.rawValue; current["groupNewestFirst"] = groupNewestFirst; current["groupFoldersFirst"] = groupFoldersFirst; current["collapsedGroups"] = Array(collapsedGroups).sorted()
    } else if group == "columns" {
      if detailColumns == (DetailColumns(propertyList: global["columns"]) ?? DetailColumns()) { current.removeValue(forKey: "columns") }
      else { current["columns"] = detailColumns.propertyList }
    } else if group == "sort" {
      if sort.rawValue == (global["sort"] as? String ?? "name") && ascending == (global["ascending"] as? Bool ?? true) && foldersFirst == (global["foldersFirst"] as? Bool ?? true) { current.removeValue(forKey: "sort"); current.removeValue(forKey: "ascending"); current.removeValue(forKey: "foldersFirst") }
      else { current["sort"] = sort.rawValue; current["ascending"] = ascending; current["foldersFirst"] = foldersFirst }
    } else {
      if mode.rawValue == (global["view"] as? String ?? "icons") && Int(iconSize) == (global["iconSize"] as? Int ?? 64) { current.removeValue(forKey: "view"); current.removeValue(forKey: "iconSize") }
      else { current["view"] = mode.rawValue; current["iconSize"] = Int(iconSize) }
    }
    if current["view"] == nil && current["sort"] == nil && current["groupBy"] == nil && current["columns"] == nil { savedFolderViews.removeValue(forKey: key) }
    else { current["lastUsed"] = Date().timeIntervalSince1970; savedFolderViews[key] = current }
    if savedFolderViews.count > 5000 {
      let oldest = savedFolderViews.filter { $0.key != key }.sorted {
        let a = $0.value["lastUsed"] as? Double ?? 0, b = $1.value["lastUsed"] as? Double ?? 0
        return a == b ? $0.key < $1.key : a < b
      }.prefix(savedFolderViews.count - 5000)
      for item in oldest { savedFolderViews.removeValue(forKey: item.key) }
    }
    assert(savedFolderViews.count <= 5000)
    defaults.set(savedFolderViews, forKey: "folderViews")
  }
  func restoreView(_ url: URL, touch: Bool = false) {
    if desktop != nil { mode = .icons; iconSize = 64; paneMode = ""; configureCollectionLayout(); return }
    guard url.isFileURL || url.scheme == "explorer" else { return }
    let key = url.isFileURL ? url.path : url.absoluteString
    savedFolderViews = defaults.dictionary(forKey: "folderViews") as? [String: [String: Any]] ?? [:]
    if touch, var saved = savedFolderViews[key] {
      var info = stat()
      let status = url.isFileURL ? url.path.withCString { fstatat(AT_FDCWD, $0, &info, 0) } : 0
      if status == 0 && (!url.isFileURL || info.st_mode & S_IFMT == S_IFDIR) { saved["lastUsed"] = Date().timeIntervalSince1970; savedFolderViews[key] = saved }
      else if status == 0 || errno == ENOENT || errno == ENOTDIR { savedFolderViews.removeValue(forKey: key) }
      defaults.set(savedFolderViews, forKey: "folderViews")
    }
    let global = defaults.dictionary(forKey: "defaultFolderView") ?? [:], saved = savedFolderViews[key] ?? [:]
    mode = ExplorerLayoutMode(rawValue: global["view"] as? String ?? "icons") ?? .icons
    iconSize = CGFloat((32...128).contains(global["iconSize"] as? Int ?? 64) ? global["iconSize"] as? Int ?? 64 : 64)
    sort = EntrySort(rawValue: global["sort"] as? String ?? "name") ?? .name; ascending = global["ascending"] as? Bool ?? true; foldersFirst = global["foldersFirst"] as? Bool ?? true
    if let view = saved["view"] as? String, let layout = ExplorerLayoutMode(rawValue: view), let size = saved["iconSize"] as? Int, (32...128).contains(size) { mode = layout; iconSize = CGFloat(size) }
    if let order = saved["sort"] as? String, let key = EntrySort(rawValue: order), let direction = saved["ascending"] as? Bool { sort = key; ascending = direction; foldersFirst = saved["foldersFirst"] as? Bool ?? foldersFirst }
    groupMode = EntryGroupMode(rawValue: saved["groupBy"] as? String ?? global["groupBy"] as? String ?? "none") ?? .none
    groupNewestFirst = saved["groupNewestFirst"] as? Bool ?? global["groupNewestFirst"] as? Bool ?? true
    groupFoldersFirst = saved["groupFoldersFirst"] as? Bool ?? global["groupFoldersFirst"] as? Bool ?? true
    collapsedGroups = Set(saved["collapsedGroups"] as? [String] ?? [])
    detailColumns = DetailColumns(propertyList: saved["columns"]) ?? DetailColumns(propertyList: global["columns"]) ?? DetailColumns()
    configureCollectionLayout()
  }
  func selectedEntries() -> [FileEntry] {
    var seen = Set<String>()
    if !selectedHiddenEntries.isEmpty {
      return selectionManager.GetSelection().compactMap { node in
        guard let path = node.path, seen.insert(path).inserted,
              let index = groupingIndexes[path] else { return nil }
        return entries[index]
      }
    }
    return selectedRows.compactMap { row in
      guard let index = entryIndex(at: row), entries.indices.contains(index) else { return nil }
      let entry = entries[index]
      return seen.insert(entry.id).inserted ? entry : nil
    }
  }

  func fileNode(at row: Int) -> FileSelectionNode? {
    selectionManager.fileNode(at: row)
  }

  func selectionDidChange(affected: IndexSet?) {
    if projectSelection(affected: affected) {
      updateStatus()
      if !paneMode.isEmpty { updatePane() }
    }
  }

  func recordOperationSelection(_ paths: Set<String>, tab index: Int) {
    let position = tabs[index].index
    var state = tabs[index].locationStates[position] ?? BrowserLocationState()
    if index == activeTab {
      rememberLocationState()
      state = pendingLocationState ?? tabs[index].locationStates[position] ?? state
      state.requestedPaths = paths
      prepareLocationState(state)
    } else {
      state.requestedPaths = paths
      tabs[index].locationStates[position] = state
    }
  }

  @discardableResult
  func projectSelection(affected: IndexSet? = nil, reloading: Bool = false) -> Bool {
    let focus = selectionManager.state.focus.flatMap { selectionManager.topology.rowByNode[$0] }
    if let previous = projectedFocusRow, previous != focus { displayFileFocus(at: previous, focused: false) }
    if let focus { displayFileFocus(at: focus, focused: true) }
    projectedFocusRow = focus
    var added = IndexSet(), removed = IndexSet()
    if let affected {
      for row in affected {
        let selected = fileNode(at: row).map(selectionManager.IsSelected) ?? false
        if selected != selectedRows.contains(row) {
          if selected { added.insert(row) } else { removed.insert(row) }
        }
      }
    } else {
      let next = selectionManager.state.visibleRows(in: selectionManager.topology)
      added = next.subtracting(selectedRows)
      removed = selectedRows.subtracting(next)
    }
    let previousHidden = selectedHiddenEntries
    if affected == nil {
      selectedHiddenEntries = IndexSet(selectionManager.topology.hiddenItems.compactMap { node in
        guard selectionManager.IsSelected(node), let path = node.path else { return nil }
        return groupingIndexes[path]
      })
    }
    let hiddenChanged = previousHidden != selectedHiddenEntries
    selectedRows.subtract(removed); selectedRows.formUnion(added)
    if reloading || hiddenChanged {
      selectedBytes = 0
      for row in selectedRows { selectedBytes += bytes(at: row) }
      for index in selectedHiddenEntries where !entries[index].isDirectory { selectedBytes += entries[index].size }
      selectedNetworkRows = networkRows(in: selectedRows)
      updateHiddenNetwork()
    } else {
      for row in removed { selectedBytes -= bytes(at: row) }
      for row in added { selectedBytes += bytes(at: row) }
      selectedNetworkRows.subtract(removed)
      selectedNetworkRows.formUnion(networkRows(in: added))
    }
    let changed = hiddenChanged || !added.isEmpty || !removed.isEmpty
    guard changed || reloading else { return false }
    let wasSyncing = syncingSelection
    syncingSelection = true
    defer { syncingSelection = wasSyncing }
    if mode == .details {
      if table.selectedRowIndexes != selectedRows {
        table.selectRowIndexes(selectedRows, byExtendingSelection: false)
      }
      let changedRows = added.union(removed)
      if !changedRows.isEmpty {
        table.enumerateAvailableRowViews { view, row in
          if (row > 0 && changedRows.contains(row - 1)) || changedRows.contains(row + 1) { view.needsDisplay = true }
        }
      }
      if reloading, !collection.selectionIndexPaths.isEmpty { collection.selectionIndexPaths = [] }
    } else if reloading {
      collection.selectionIndexPaths = loadingWithoutContents ? [] : Set(selectedRows.map { IndexPath(item: $0, section: 0) })
    } else {
      let deselect = Set(removed.map { IndexPath(item: $0, section: 0) })
      let select = Set(added.map { IndexPath(item: $0, section: 0) })
      if !deselect.isEmpty { collection.deselectItems(at: deselect) }
      if !select.isEmpty { collection.selectItems(at: select, scrollPosition: []) }
    }
    return changed
  }

  func displayFileFocus(at row: Int, focused: Bool) {
    if mode == .details, row < table.numberOfRows {
      (table.rowView(atRow: row, makeIfNecessary: false) as? FileRowView)?.selectionFocused = focused
    } else if mode != .details, collection.numberOfSections > 0, row < collection.numberOfItems(inSection: 0) {
      (collection.item(at: IndexPath(item: row, section: 0)) as? IconItem)?.selectionFocused = focused
    }
  }

  func bytes(at row: Int) -> Int64 {
    guard let index = entryIndex(at: row), entries.indices.contains(index), !entries[index].isDirectory else { return 0 }
    return entries[index].size
  }

  func captureAppKitSelection(_ rows: IndexSet, focus: Int?) {
    let added = rows.subtracting(selectedRows), removed = selectedRows.subtracting(rows)
    guard !added.isEmpty || !removed.isEmpty else { return }
    if rows.isEmpty { selectionManager.SelectionChange(.clear); return }
    selectionManager.SelectionChange(.changeItems(added: added.compactMap(fileNode), removed: removed.compactMap(fileNode),
                                focus: (focus ?? added.last).flatMap(fileNode)), affected: added.union(removed))
  }

  func displayName(_ entry: FileEntry) -> String { if entry.isPackage { return entry.url.deletingPathExtension().lastPathComponent }; return extensions || entry.isDirectory || entry.url.pathExtension.isEmpty ? entry.name : entry.url.deletingPathExtension().lastPathComponent }

  func entryIndex(at row: Int) -> Int? { displayRows.indices.contains(row) ? displayRows[row].entry : nil }
  func groupIndex(at row: Int) -> Int? { displayRows.indices.contains(row) ? displayRows[row].group : nil }
  func groupTitle(_ index: Int) -> String { "\(groups[index].title) (\(groups[index].entries.count))" }
  func selectionGroupID(_ id: String) -> String { groupMode.rawValue + ":" + id }
  func rebuildGroups() {
    groupingDay = Calendar.current.startOfDay(for: Date())
    let signature = "\(groupMode.rawValue)|\(groupNewestFirst)|\(groupFoldersFirst)|\(groupingDay.timeIntervalSince1970)"
    let changed = groupingSource != entries || groupingSignature != signature
    guard changed || displayedCollapsedGroups != collapsedGroups else { return }
    if changed {
      groupingSource = entries; groupingSignature = signature
      groups = EntryGrouping.apply(entries, mode: groupMode, newestFirst: groupNewestFirst, foldersFirst: groupFoldersFirst)
      groupingIndexes = groupMode == .none ? [:] : Dictionary(uniqueKeysWithValues: entries.enumerated().map { ($0.element.id, $0.offset) })
    }
    displayedCollapsedGroups = collapsedGroups
    displayRows.removeAll(keepingCapacity: true)
    if groupMode == .none { displayRows = entries.indices.map { ExplorerDisplayRow(entry: $0) } }
    else {
      for (index, group) in groups.enumerated() {
        displayRows.append(ExplorerDisplayRow(group: index))
        if !collapsedGroups.contains(group.id) {
          let selectionGroup = selectionGroupID(group.id)
          displayRows.append(contentsOf: group.entries.compactMap { groupingIndexes[$0.id].map { ExplorerDisplayRow(entry: $0, selectionGroup: selectionGroup) } })
        }
      }
    }
    let groupRows = displayRows.indices.filter { displayRows[$0].group != nil }
    collectionLayout.groupHeaderRows = Set(groupRows)
    table.groupHeaderRows = IndexSet(groupRows)
    let nodes: [FileSelectionNode] = displayRows.map { row in
      if let group = row.group { return .group(selectionGroupID(groups[group].id)) }
      let entry = entries[row.entry!]
      return .item(entry.id, group: row.selectionGroup, identity: entry.resourceIdentifier)
    }
    let items: [FileSelectionNode]? = groupMode == .none ? nil : groups.flatMap { group in
      let selectionGroup = selectionGroupID(group.id)
      return group.entries.map { FileSelectionNode.item($0.id, group: selectionGroup, identity: $0.resourceIdentifier) }
    }
    let hidden = collapsedGroups.intersection(Set(groups.map(\.id))).map(selectionGroupID)
    selectionManager.topology = FileSelectionTopology(rows: nodes, items: items, hiddenGroups: Set(hidden))
    collectionLayout.invalidateLayout()
  }
  func setGrouping(_ mode: EntryGroupMode) {
    guard groupMode != mode else { return }
    cancelInlineRename()
    let oldTopology = selectionManager.topology
    groupMode = mode; groupNewestFirst = mode != .kind; collapsedGroups = []
    saveView(group: "grouping"); render(remappingSelection: oldTopology)
  }
  func toggleGroup(at row: Int) {
    guard let index = groupIndex(at: row), renamingEntry == nil else { return }
    let id = groups[index].id
    if collapsedGroups.contains(id) { collapsedGroups.remove(id) }
    else { collapsedGroups.insert(id) }
    saveView(group: "grouping"); render()
  }
  func groupingMenu() -> [ExplorerMenuItem] {
    var items = [(NL("无"), EntryGroupMode.none), (NL("修改日期"), .modified), (NL("创建日期"), .created), (NL("类型"), .kind)].map { title, value in
      ExplorerMenuItem(title: title, checked: groupMode == value, radio: true, action: { [weak self] in self?.setGrouping(value) })
    }
    items += [ExplorerMenuItem(title: NL("递增"), checked: !groupNewestFirst, enabled: groupMode != .none, divider: true, action: { [weak self] in self?.setGroupOrder(false) }),
      ExplorerMenuItem(title: NL("递减"), checked: groupNewestFirst, enabled: groupMode != .none, action: { [weak self] in self?.setGroupOrder(true) }),
      ExplorerMenuItem(title: NL("文件夹始终置顶"), checked: groupFoldersFirst, enabled: groupMode != .none, divider: true, action: { [weak self] in guard let self else { return }; self.groupFoldersFirst.toggle(); self.saveView(group: "grouping"); self.render() }),
      ExplorerMenuItem(title: NL("展开所有组"), enabled: !collapsedGroups.isEmpty, divider: true, action: { [weak self] in guard let self else { return }; self.collapsedGroups = []; self.saveView(group: "grouping"); self.render() }),
      ExplorerMenuItem(title: NL("折叠所有组"), enabled: !groups.isEmpty, action: { [weak self] in guard let self else { return }; self.collapsedGroups = Set(self.groups.map(\.id)); self.saveView(group: "grouping"); self.render() })]
    return items
  }
  func setGroupOrder(_ newest: Bool) { groupNewestFirst = newest; saveView(group: "grouping"); render() }

  func numberOfRows(in tableView: NSTableView) -> Int { displayRows.count }
  func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { entryIndex(at: row) != nil }
  func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { groupIndex(at: row) != nil }
  func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { groupIndex(at: row) != nil ? max(38, appliedFontSize + 25) : preferredRowHeight }
  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
    let view = FileRowView()
    view.selectionFocused = selectionManager.state.focus.flatMap { selectionManager.topology.rowByNode[$0] } == row
    return view
  }
  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    if let group = groupIndex(at: row) {
      let cell = (table.makeView(withIdentifier: .init("group"), owner: self) as? ExplorerGroupCell) ?? ExplorerGroupCell()
      cell.identifier = .init("group"); cell.title = groupTitle(group); cell.collapsed = collapsedGroups.contains(groups[group].id); cell.onToggle = { [weak self] in self?.toggleGroup(at: row) }; return cell
    }
    guard let index = entryIndex(at: row), let tableColumn else { return nil }; let entry = entries[index], id = tableColumn.identifier
    if id.rawValue == "name" {
      let cell = (table.makeView(withIdentifier: id, owner: self) as? NameCell) ?? NameCell(); cell.identifier = id; cell.configure(entry, name: displayName(entry)); cell.checkboxes = checkboxes
      cell.checkbox.state = fileNode(at: row).map(selectionManager.IsSelected) == true ? .on : .off; cell.checkbox.changed = { [weak self] in self?.toggleSelection(at: row, selected: $0) }
      cell.alphaValue = isCut && clipboard.contains(entry.url) ? 0.44 : entry.isHidden ? 0.6 : 1; return cell
    }
    let cell = (table.makeView(withIdentifier: id, owner: self) as? MetadataCell) ?? MetadataCell(); cell.identifier = id; cell.value.font = ExplorerTypography.font()
    cell.value.alignment = tableColumn.headerCell.alignment
    switch id.rawValue { case "modified": cell.value.stringValue = entry.modified.map(dateFormatter.string) ?? ""; case "created": cell.value.stringValue = entry.created.map(dateFormatter.string) ?? ""; case "added": cell.value.stringValue = entry.added.map(dateFormatter.string) ?? "—"; case "size": cell.value.stringValue = entry.isDirectory ? "" : ExplorerFormat.size(entry.size); default: cell.value.stringValue = entry.kind }; return cell
  }
  func tableViewSelectionDidChange(_ notification: Notification) {
    guard !syncingSelection, mode == .details else { return }
    captureAppKitSelection(table.selectedRowIndexes, focus: table.selectedRow >= 0 ? table.selectedRow : nil)
  }
  func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) { guard !syncingSortDescriptors, let descriptor = tableView.sortDescriptors.first, let key = descriptor.key, let order = EntrySort(rawValue: key) else { return }; sort = order; ascending = descriptor.ascending; saveView(group: "sort"); recompute() }
  func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { mode == .details || loadingWithoutContents ? 0 : displayRows.count }
  func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
    if let group = groupIndex(at: indexPath.item) {
      let item = collection.makeItem(withIdentifier: .init("group"), for: indexPath) as! ExplorerGroupItem
      item.configure(title: groupTitle(group), collapsed: collapsedGroups.contains(groups[group].id)); (item.view as? ExplorerGroupCell)?.onToggle = { [weak self] in self?.toggleGroup(at: indexPath.item) }; return item
    }
    let item = collection.makeItem(withIdentifier: NSUserInterfaceItemIdentifier("file"), for: indexPath) as! IconItem
    guard let index = entryIndex(at: indexPath.item) else { item.view.isHidden = true; return item }
    let entry = entries[index]; item.view.isHidden = false
    item.configure(entry, name: displayName(entry), mode: mode, size: iconSize, checkboxes: checkboxes)
    if desktop != nil { item.setDesktopAppearance() }
    item.selectionFocused = selectionManager.state.focus.flatMap { selectionManager.topology.rowByNode[$0] } == indexPath.item
    item.checkbox.changed = { [weak self] in self?.toggleSelection(at: indexPath.item, selected: $0) }; return item
  }
  func collectionView(_ collectionView: NSCollectionView, shouldSelectItemsAt indexPaths: Set<IndexPath>) -> Set<IndexPath> { Set(indexPaths.filter { entryIndex(at: $0.item) != nil }) }
  func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) { syncCollectionSelection() }
  func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) { syncCollectionSelection() }
  func syncCollectionSelection() {
    guard !syncingSelection, mode != .details else { return }
    captureAppKitSelection(IndexSet(collection.selectionIndexPaths.map(\.item)), focus: nil)
  }

  func toggleSelection(at row: Int, selected: Bool) {
    guard let node = fileNode(at: row) else { return }
    selectionManager.SelectionChange(.set(node, selected), affected: IndexSet(integer: row))
  }
  func controlTextDidChange(_ obj: Notification) { guard (obj.object as? NSTextField) === search else { return }; searchBox.update(); if !directory.isFileURL { specialView.filter(search.stringValue); return }; if search.stringValue.isEmpty { if searchActive { searchActive = false; reload() } else { recompute() } } }


  func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
    guard let index = entryIndex(at: row) else { return nil }; return entries[index].url as NSURL
  }
  func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
    guard let index = entryIndex(at: indexPath.item) else { return nil }; return entries[index].url as NSURL
  }
  func dropOperation(_ info: NSDraggingInfo, target: URL, fromTab: Bool = false) -> NSDragOperation {
    guard !busy, fromTab || writable, target.isFileURL,
          target.path != home.appendingPathComponent(".Trash").path, !target.path.hasPrefix(home.appendingPathComponent(".Trash").path + "/"), !target.pathComponents.contains(".Trashes") else { return [] }
    if ArchiveDrag.source(of: info) != nil { return .copy }
    guard
          let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty,
          !urls.contains(where: { $0.standardizedFileURL.path == target.standardizedFileURL.path }) else { return [] }
    return NSEvent.modifierFlags.contains(.option) || !info.draggingSourceOperationMask.contains(.move) ? .copy : .move
  }

  func fileDropTarget(_ info: NSDraggingInfo, in document: any FilePaneDocument) -> (row: Int?, url: URL)? {
    let point = info.draggingLocation
    guard content.scroll.documentView === document, content.fileViewport.contains(content.convert(point, from: nil)) else { return nil }
    if case let .file(row) = document.selectableItem(at: document.convert(point, from: nil)),
       let index = entryIndex(at: row), entries[index].isDirectory, !entries[index].isPackage {
      return (row, entries[index].url)
    }
    return (nil, directory)
  }

  func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
    let target = fileDropTarget(info, in: table)
    let result = target.map { dropOperation(info, target: $0.url) } ?? []
    tableView.draggingDestinationFeedbackStyle = result.isEmpty ? .none : .regular
    if !result.isEmpty { tableView.setDropRow(target?.row ?? -1, dropOperation: .on) }
    return result
  }
  func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation operation: NSTableView.DropOperation) -> Bool {
    guard let target = fileDropTarget(info, in: table) else { return false }
    return acceptFiles(info, at: target.url)
  }
  func collectionView(_ collectionView: NSCollectionView, validateDrop info: NSDraggingInfo, proposedIndexPath index: AutoreleasingUnsafeMutablePointer<NSIndexPath>, dropOperation operation: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
    let target = fileDropTarget(info, in: collection)
    let result = target.map { dropOperation(info, target: $0.url) } ?? []
    let highlighted = result.isEmpty ? nil : target?.row.map { IndexPath(item: $0, section: 0) }
    for item in collectionView.visibleItems() where item.highlightState == .asDropTarget && collectionView.indexPath(for: item) != highlighted {
      item.highlightState = .none
    }
    guard !result.isEmpty else { return [] }
    index.pointee = (highlighted ?? IndexPath(item: displayRows.count, section: 0)) as NSIndexPath
    operation.pointee = highlighted == nil ? .before : .on
    return result
  }
  func collectionView(_ collectionView: NSCollectionView, acceptDrop info: NSDraggingInfo, indexPath: IndexPath, dropOperation operation: NSCollectionView.DropOperation) -> Bool {
    guard let target = fileDropTarget(info, in: collection) else { return false }
    return acceptFiles(info, at: target.url)
  }
  func acceptFiles(_ info: NSDraggingInfo, at target: URL, fromTab: Bool = false) -> Bool {
    let operation = dropOperation(info, target: target, fromTab: fromTab)
    guard !operation.isEmpty else { return false }
    if let drag = ArchiveDrag.source(of: info) {
      let archive = drag.archive, members = drag.members
      runOperation {
        do { return try NativeArchives.extractDragged(archive, members: members, to: target) }
        catch { return FileActionResult(succeeded: [], errors: [error.localizedDescription], changes: []) }
      }
      return true
    }
    let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    guard !urls.isEmpty else { return false }
    runFileTransfer(urls, to: target, move: operation == .move); return true
  }
  func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { finishedDragging(operation) }
  func collectionView(_ collectionView: NSCollectionView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, dragOperation operation: NSDragOperation) { finishedDragging(operation) }
  func finishedDragging(_ operation: NSDragOperation) {
    guard !operation.isEmpty else { return }
    if directory.isFileURL && !viewingTrash && !searchActive { scheduleAutomaticRefresh() }
    else { reload() }
  }
}
