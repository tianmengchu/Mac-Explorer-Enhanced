import AppKit
import ExplorerCore
import Quartz

extension BrowserController {
  func sortMenu() -> [ExplorerMenuItem] {
    var items = [(NL("名称"), EntrySort.name), (NL("修改日期"), .modified), (NL("创建日期"), .created), (NL("添加日期"), .added), (NL("类型"), .kind), (NL("大小"), .size)].map { name, key in ExplorerMenuItem(title: name, checked: sort == key, action: { [weak self] in self?.sort = key; self?.saveView(group: "sort"); self?.recompute() }) }
    items += [
      ExplorerMenuItem(title: NL("递增"), checked: ascending, radio: true, divider: true, action: { [weak self] in self?.ascending = true; self?.saveView(group: "sort"); self?.recompute() }),
      ExplorerMenuItem(title: NL("递减"), checked: !ascending, radio: true, action: { [weak self] in self?.ascending = false; self?.saveView(group: "sort"); self?.recompute() }),
    ]
    items.append(ExplorerMenuItem(title: NL("文件夹优先"), checked: foldersFirst, divider: true, action: { [weak self] in self?.foldersFirst.toggle(); self?.saveView(group: "sort"); self?.recompute() }))
    return items
  }
  func columnMenu() -> [ExplorerMenuItem] {
    let titles = ["name": NL("名称"), "modified": NL("修改日期"), "created": NL("创建日期"), "added": NL("添加日期"), "kind": NL("类型"), "size": NL("大小")]
    return detailColumns.order.map { id in
      ExplorerMenuItem(title: titles[id]!, checked: detailColumns.visible.contains(id), enabled: id != "name", action: { [weak self] in
        guard let self, id != "name" else { return }; self.captureColumnWidths()
        if self.detailColumns.visible.contains(id) { self.detailColumns.visible.remove(id) } else { self.detailColumns.visible.insert(id) }
        self.detailColumns.automatic = false; self.saveView(group: "columns"); self.view.needsLayout = true
      })
    } + [ExplorerMenuItem(title: NL("恢复默认列"), divider: true, action: { [weak self] in
      guard let self else { return }; self.detailColumns = DetailColumns(); self.saveView(group: "columns"); self.view.needsLayout = true
    })]
  }
  func captureColumnWidths() {
    guard detailColumns.automatic else { return }
    for column in table.tableColumns { detailColumns.widths[column.identifier.rawValue] = column.width }
  }
  func tableViewColumnDidResize(_ notification: Notification) {
    guard !syncingColumns, isViewLoaded, view.window != nil, mode == .details else { return }
    for column in table.tableColumns { detailColumns.widths[column.identifier.rawValue] = column.width }
    detailColumns.automatic = false; saveView(group: "columns")
    view.needsLayout = true
  }
  func tableViewColumnDidMove(_ notification: Notification) {
    guard !syncingColumns, isViewLoaded, view.window != nil, mode == .details else { return }
    captureColumnWidths(); detailColumns.order = table.tableColumns.map { $0.identifier.rawValue }
    detailColumns.automatic = false; saveView(group: "columns")
  }
  func viewMenu() -> [ExplorerMenuItem] {
    var items = [(NL("超大图标"), CGFloat(128)), (NL("大图标"), 64), (NL("中图标"), 48), (NL("小图标"), 32)].enumerated().map { index, option in ExplorerMenuItem(title: option.0, icon: ["viewExtra", "viewLarge", "viewMedium", "viewSmall"][index], checked: mode == .icons && iconSize == option.1, radio: true, shortcut: shortcutHint(["extra-large-icons", "icons", "medium-icons", "small-icons"][index]), action: { [weak self] in self?.setView(.icons, size: option.1) }) }
    for (index, option) in [(NL("列表"), ExplorerLayoutMode.list), (NL("详细信息"), .details), (NL("平铺"), .tiles), (NL("内容"), .content)].enumerated() { items.append(ExplorerMenuItem(title: option.0, icon: ["viewList", "viewDetails", "viewTiles", "viewContent"][index], checked: mode == option.1, radio: true, shortcut: shortcutHint(["list", "details", "tiles", "content"][index]), action: { [weak self] in self?.setView(option.1) })) }
    items.append(ExplorerMenuItem(title: NL("列"), children: columnMenu()))
    items += [
      ExplorerMenuItem(title: NL("详细信息窗格"), icon: "panelRight", checked: paneMode == "details", radio: true, divider: true, action: { [weak self] in self?.togglePane("details") }),
      ExplorerMenuItem(title: NL("预览窗格"), icon: "panelRight", checked: paneMode == "preview", radio: true, action: { [weak self] in self?.togglePane("preview") }),
      ExplorerMenuItem(title: NL("双栏分屏"), icon: "panelLeft", checked: dualPane || isSecondaryPane, shortcut: shortcutHint("dual-pane"), action: { [weak self] in self?.toggleDualPane() }),
      ExplorerMenuItem(title: NL("显示"), divider: true, children: [
      ExplorerMenuItem(title: NL("导航窗格"), icon: "panelLeft", checked: navigationPane, action: { [weak self] in guard let self else { return }; self.navigationPane.toggle(); self.defaults.set(self.navigationPane, forKey: "navigationPane"); self.view.needsLayout = true }),
      ExplorerMenuItem(title: NL("紧凑视图"), icon: "list", checked: compact, divider: true, action: { [weak self] in guard let self else { return }; self.compact.toggle(); self.defaults.set(self.compact, forKey: "compact"); self.updateMode(persist: false) }),
      ExplorerMenuItem(title: NL("项目复选框"), icon: "check", checked: checkboxes, divider: true, action: { [weak self] in guard let self else { return }; self.checkboxes.toggle(); self.defaults.set(self.checkboxes, forKey: "checkboxes"); self.render() }),
      ExplorerMenuItem(title: NL("文件扩展名"), icon: "document", checked: extensions, action: { [weak self] in guard let self else { return }; self.extensions.toggle(); self.defaults.set(self.extensions, forKey: "extensions"); self.render() }),
      ExplorerMenuItem(title: NL("隐藏的项目"), icon: "eye", checked: showHidden, action: { [weak self] in self?.toggleHidden() }),
    ]), ExplorerMenuItem(title: NL("分组依据"), children: groupingMenu()), ExplorerMenuItem(title: NL("应用到所有文件夹"), divider: true, action: { [weak self] in guard let self else { return }; self.defaults.set(["view": self.mode.rawValue, "iconSize": Int(self.iconSize), "sort": self.sort.rawValue, "ascending": self.ascending, "foldersFirst": self.foldersFirst, "columns": self.detailColumns.propertyList, "groupBy": self.groupMode.rawValue, "groupNewestFirst": self.groupNewestFirst, "groupFoldersFirst": self.groupFoldersFirst], forKey: "defaultFolderView"); self.savedFolderViews = [:]; self.defaults.set([String: [String: Any]](), forKey: "folderViews") })]; return items
  }
  func newMenu() -> [ExplorerMenuItem] {
    [(NL("文件夹"), "folder"), (NL("文本文档"), "txt"), (NL("Word 文档"), "docx"), (NL("Excel 工作簿"), "xlsx"), (NL("PowerPoint 演示文稿"), "pptx")].map { name, kind in
      ExplorerMenuItem(title: name, icon: kind == "folder" ? "folder" : "document", action: { [weak self] in self?.createEntry(kind: kind) })
    }
  }
  func moreMenu() -> [ExplorerMenuItem] {
    let target = pinTarget(), pinned = target.map { pinnedPaths.contains($0.path) } ?? false
    return [ExplorerMenuItem(title: NL("打开文件夹…"), icon: "folder", action: { [weak self] in self?.chooseDirectory() }), ExplorerMenuItem(title: pinned ? NL("从快速访问取消固定") : NL("固定到快速访问"), icon: "pin", enabled: target != nil, action: { [weak self] in if let target { self?.togglePin(target) } }), ExplorerMenuItem(title: NL("全选"), shortcut: shortcutHint("select-all"), action: { [weak self] in self?.selectAllFiles() }), ExplorerMenuItem(title: NL("全不选"), action: { [weak self] in self?.selectionManager.SelectionChange(.clear) }), ExplorerMenuItem(title: NL("撤销"), icon: "undo", enabled: !undoChanges.isEmpty && !busy, divider: true, shortcut: shortcutHint("undo"), action: { [weak self] in self?.undoFiles() }), ExplorerMenuItem(title: NL("重做"), enabled: !redoChanges.isEmpty && !busy, shortcut: shortcutHint("redo"), action: { [weak self] in self?.redoFiles() }), ExplorerMenuItem(title: NL("选项"), icon: "settings", divider: true, action: { [weak self] in self?.showSettings() })]
  }
  func contextItems() -> [ExplorerMenuItem] {
    fileContextItems() + (desktop?.menuItems() ?? [])
  }
  func fileContextItems() -> [ExplorerMenuItem] {
    let chosen = selectedEntries(), first = selectedEntries().first
    let canPaste = !busy && writable && (!clipboard.isEmpty || filePasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]))
    let refresh = ExplorerMenuItem(title: NL("刷新"), icon: "refresh", shortcut: shortcutHint("refresh"), action: { [weak self] in self?.executeAction("refresh") })
    let hidden = ExplorerMenuItem(title: NL("隐藏的项目"), checked: showHidden,
                                  selectionPlacement: viewingTrash ? .separateColumn : .iconColumn,
                                  action: { [weak self] in self?.toggleHidden() })
    if viewingTrash {
      var items: [ExplorerMenuItem] = []
      if !chosen.isEmpty {
        items += [ExplorerMenuItem(title: NL("还原"), icon: "undo", enabled: !busy, action: { [weak self] in self?.restoreFromTrash(choose: false) }), ExplorerMenuItem(title: NL("还原到…"), icon: "folder", enabled: !busy, action: { [weak self] in self?.restoreFromTrash(choose: true) })]
      }
      items.append(ExplorerMenuItem(title: NL("清空回收站"), icon: "trash", enabled: !busy, action: { [weak self] in self?.emptySystemTrash() }))
      if let first {
        items += [ExplorerMenuItem(title: first.isDirectory ? NL("打开") : NL("快速查看"), icon: "folder", action: { [weak self] in if first.isDirectory { self?.openSelected() } else { self?.previewSelected() } }), ExplorerMenuItem(title: NL("复制"), icon: "copy", shortcut: shortcutHint("copy"), action: { [weak self] in self?.copySelection(cut: false) })]
      }
      return items + [refresh, hidden]
    }
    var items: [ExplorerMenuItem] = []
    if let first {
      items = [ExplorerMenuItem(title: NL("打开"), icon: "folder", shortcut: shortcutHint("open"), action: { [weak self] in self?.openSelected() }), openWithMenu(chosen.map(\.url))]
      if !first.isDirectory {
        items.append(ExplorerMenuItem(title: NL("使用文本编辑"), icon: "document", enabled: chosen.allSatisfy { !$0.isDirectory }, action: { [weak self] in self?.openAsText(chosen.map(\.url)) }))
        if NativeArchives.isArchive(first.url) {
          for (mode, title) in [("choose", NL("解压到…")), ("here", NL("解压到当前目录")), ("folder", NL("解压到“{0}/”", NativeArchives.folderName(first.url)))] {
            items.append(ExplorerMenuItem(title: title, icon: "download", enabled: chosen.count == 1 && !busy, action: { [weak self] in self?.extract(first.url, mode: mode) }))
          }
        }
        items.append(ExplorerMenuItem(title: NL("快速查看"), icon: "eye", shortcut: shortcutHint("quick-look"), action: { [weak self] in self?.previewSelected() }))
      } else {
        items += [ExplorerMenuItem(title: NL("在新选项卡中打开"), icon: "plus", action: { [weak self] in self?.openTab(at: first.url) }), ExplorerMenuItem(title: NL("在终端中打开"), icon: "terminal", action: { [weak self] in self?.openTerminal(at: first.url) })]
      }
      items += [
        ExplorerMenuItem(title: NL("压缩为 ZIP 文件"), icon: "archive", enabled: !busy, action: { [weak self] in self?.compressSelection() }),
        ExplorerMenuItem(title: NL("剪切"), icon: "scissors", enabled: !busy, shortcut: shortcutHint("cut"), action: { [weak self] in self?.copySelection(cut: true) }),
        ExplorerMenuItem(title: NL("复制"), icon: "copy", shortcut: shortcutHint("copy"), action: { [weak self] in self?.copySelection(cut: false) }),
        ExplorerMenuItem(title: NL("复制文件地址"), icon: "copy", action: { [weak self] in self?.copyPaths() }),
        ExplorerMenuItem(title: NL("Finder 标签…"), icon: "tag", enabled: !busy, action: { [weak self] in self?.editFinderTags() }),
        ExplorerMenuItem(title: NL("重命名"), icon: "rename", enabled: chosen.count == 1 && !busy, shortcut: shortcutHint("rename"), action: { [weak self] in self?.renameSelected() }),
        ExplorerMenuItem(title: NL("批量重命名"), icon: "rename", enabled: chosen.count >= 2 && !busy, action: { [weak self] in self?.batchRenameSelected() }),
        ExplorerMenuItem(title: deletionTitle, icon: "trash", enabled: !busy && !networkDeletionHint, shortcut: shortcutHint("trash"), action: { [weak self] in self?.trashSelected() })]
      if first.isDirectory, !isCloudLocation(first.url) {
        items.append(ExplorerMenuItem(title: pinnedPaths.contains(first.url.path) ? NL("从快速访问取消固定") : NL("固定到快速访问"), icon: "pin", divider: true, action: { [weak self] in self?.togglePin(first.url) }))
      }
      items.append(ExplorerMenuItem(title: NL("属性"), icon: "document", divider: true, action: { [weak self] in self?.showProperties() }))
    } else {
      items = [ExplorerMenuItem(title: NL("新建"), icon: "plus", enabled: writable && !busy, children: newMenu()),
        ExplorerMenuItem(title: NL("粘贴"), icon: "paste", enabled: canPaste, divider: true, shortcut: shortcutHint("paste"), action: { [weak self] in self?.pasteFiles() }),
        ExplorerMenuItem(title: NL("将项目移到这里"), enabled: canPaste, shortcut: shortcutHint("move-here"), action: { [weak self] in self?.executeAction("move-here") }),
        ExplorerMenuItem(title: NL("撤销"), icon: "undo", enabled: !undoChanges.isEmpty && !busy, shortcut: shortcutHint("undo"), action: { [weak self] in self?.undoFiles() }), ExplorerMenuItem(title: NL("重做"), enabled: !redoChanges.isEmpty && !busy, shortcut: shortcutHint("redo"), action: { [weak self] in self?.redoFiles() }), refresh, hidden,
        ExplorerMenuItem(title: NL("打开文件夹…"), icon: "folder", action: { [weak self] in self?.chooseDirectory() })]
      if directory.isFileURL { items.append(ExplorerMenuItem(title: NL("在终端中打开"), icon: "terminal", action: { [weak self] in self?.openTerminal() })) }
    }
    if let vcsStatus {
      var actions = [NativeVCSAction.diff, .add, .commit, .update, .revert].map { action in ExplorerMenuItem(title: action.title, enabled: vcsStatus.error == nil && !busy, action: { [weak self] in self?.showVCS(action) }) }
      actions.append(ExplorerMenuItem(title: NL("刷新版本状态"), action: { [weak self] in self?.refreshVCS(force: true) }))
      items.append(ExplorerMenuItem(title: vcsStatus.kind == .git ? "Git" : "SVN", icon: "terminal", divider: true, children: actions))
    }
    return items
  }
  func showContext(at point: NSPoint) {
    guard let window = view.window else { return }
    let items = contextItems()
    let quickNames = viewingTrash || selectedPaths.isEmpty ? [] : [NL("剪切"), NL("复制"), NL("重命名"), deletionTitle]
    let quick = quickNames.compactMap { name in items.first { $0.title == name } }
    ExplorerMenu.show(items.filter { !quickNames.contains($0.title) }, at: window.convertPoint(toScreen: point), owner: window, quickActions: quick)
  }

  func showKeyboardContext() -> Bool {
    guard !fileScroll.isHidden, NativeSelection.canHandle(content),
          let document = fileScroll.documentView, let responder = view.window?.firstResponder as? NSView,
          responder === document || responder.isDescendant(of: document) else { return false }
    let viewport = content.fileViewport
    guard !viewport.isEmpty else { return false }

    let focused = selectionManager.focusedRow(fallback: nil).flatMap { entryIndex(at: $0) == nil ? nil : $0 }
    if let row = focused ?? selectedRows.first, let index = entryIndex(at: row), let frame = itemFrame(index) {
      if selectedEntryCount == 0 { selectionManager.SelectionChange(at: row, modifiers: []) }
      if !document.visibleRect.intersects(frame) { document.scrollToVisible(frame) }
      let visibleItem = document.convert(frame, to: content).intersection(viewport)
      if !visibleItem.isEmpty {
        let point = content.convert(NSPoint(x: visibleItem.minX + min(16, visibleItem.width / 2), y: visibleItem.midY), to: nil)
        itemActionsManager.HandleInputEvent(.contextMenu(point))
        return true
      }
    }

    let point = content.convert(NSPoint(x: viewport.minX + min(8, viewport.width / 2), y: viewport.minY + min(8, viewport.height / 2)), to: nil)
    itemActionsManager.HandleInputEvent(.contextMenu(point))
    return true
  }

  func togglePane(_ name: String) { if desktop != nil { return }; paneMode = paneMode == name ? "" : name; defaults.set(paneMode, forKey: "paneMode"); updatePane(); updateStatus(); view.needsLayout = true }
  func updatePane() {
    let count = selectedEntryCount
    let index = selectedRows.first.flatMap(entryIndex) ?? selectedHiddenEntries.first
    let single = count == 1 ? index.map { entries[$0] } : nil
    paneEntry = !stopped && paneMode == "details" ? single.flatMap { NativeFilePreview.supports($0) ? $0 : nil } : nil
    if paneReadEntry != paneEntry { paneReadTask?.cancel() }
    if panePreview?.0 != paneEntry { panePreview = nil }
    detailsPreview?.previewItem = nil; detailsPreview?.removeFromSuperview(); detailsPreview = nil
    pane.subviews.forEach { $0.removeFromSuperview() }; paneBody.subviews.forEach { $0.removeFromSuperview() }
    guard !paneMode.isEmpty else { return }
    let title = label(paneMode == "details" ? NL("详细信息") : NL("预览"), size: 14); title.identifier = NSUserInterfaceItemIdentifier("title"); pane.addSubview(title)
    let close = ExplorerButton(icon: "close") { [weak self] in self?.paneMode = ""; self?.defaults.set("", forKey: "paneMode"); self?.updatePane(); self?.updateStatus(); self?.view.needsLayout = true }; close.identifier = NSUserInterfaceItemIdentifier("close"); pane.addSubview(close)
    paneScroll.documentView = paneBody; paneScroll.hasVerticalScroller = true; paneScroll.autohidesScrollers = true; paneScroll.drawsBackground = false
    pane.addSubview(paneScroll)
    if let entry = single {
      let name = label(entry.name, size: 15); name.font = .systemFont(ofSize: 15, weight: .semibold); name.identifier = NSUserInterfaceItemIdentifier("name"); paneBody.addSubview(name)
      if paneMode == "preview", !entry.isDirectory, let preview = QLPreviewView(frame: .zero, style: .normal) {
        preview.previewItem = entry.url as NSURL; paneBody.addSubview(preview); detailsPreview = preview
      } else {
        let backdrop = SurfaceView(); backdrop.color = ExplorerPalette.surface; backdrop.identifier = NSUserInterfaceItemIdentifier("preview-background"); paneBody.addSubview(backdrop)
        let icon = FileIconView(); icon.show(entry, pixels: 140); icon.imageScaling = .scaleProportionallyUpOrDown; icon.identifier = NSUserInterfaceItemIdentifier("icon"); paneBody.addSubview(icon)
        var values = [entry.kind, NL("位置"), entry.url.deletingLastPathComponent().path, NL("大小"), entry.isDirectory ? NL("文件夹") : NL("{0}（{1} 字节）", ExplorerFormat.size(entry.size), entry.size.formatted(.number.locale(NativeLanguage.formatLocale))), NL("修改日期"), entry.modified.map(dateFormatter.string) ?? "—", NL("创建日期"), entry.created.map(dateFormatter.string) ?? "—"]
        if entry.isSymbolicLink { values += [NL("链接"), NL("符号链接")] }
        for (i, text) in values.enumerated() { let value = label(text, size: i == 0 ? 12 : 11, color: i % 2 == 1 ? ExplorerPalette.secondary : ExplorerPalette.text); value.toolTip = text; value.identifier = NSUserInterfaceItemIdentifier("value-\(i)"); paneBody.addSubview(value) }
        if paneMode == "details" {
          if let cached = panePreview { showPaneText(cached.1) }
          readPaneText()
        }
      }
      let quick = ExplorerButton(title: NL("快速查看")) { [weak self] in self?.previewSelected() }
      quick.identifier = NSUserInterfaceItemIdentifier("quick-look"); paneBody.addSubview(quick)
    } else {
      let text = count == 0 ? (paneMode == "preview" ? NL("未选择项目") : locationLabel(directory)) : NL("已选择 {0} 个项目", count)
      let name = label(text, size: 15); name.identifier = NSUserInterfaceItemIdentifier("empty"); paneBody.addSubview(name)
      if count > 1, paneMode == "details" {
        let total = label(NL("文件大小合计 {0}", ExplorerFormat.size(selectedBytes)), size: 12, color: ExplorerPalette.secondary)
        total.identifier = NSUserInterfaceItemIdentifier("total"); paneBody.addSubview(total)
      }
    }
    layoutPane()
  }
  func readPaneText() {
    // Cancellation may not interrupt a filesystem read; keep its slot until it finishes.
    guard !stopped, paneReadTask == nil, let entry = paneEntry, panePreview?.0 != entry else { return }
    let task = Task.detached(priority: .utility) { try NativeFilePreview.read(entry) }
    paneReadTask = task; paneReadEntry = entry
    Task { @MainActor [weak self] in
      let result = try? await task.value
      guard let self else { return }
      self.paneReadTask = nil; self.paneReadEntry = nil
      if !self.stopped, self.paneEntry == entry, !task.isCancelled {
        let preview = result ?? NativeFilePreview()
        self.panePreview = (entry, preview); self.showPaneText(preview); self.layoutPane()
      }
      self.readPaneText()
    }
  }
  func showPaneText(_ result: NativeFilePreview) {
    guard let text = result.text else { return }
    let preview = NSTextView(); preview.string = text; preview.isEditable = false; preview.font = .monospacedSystemFont(ofSize: 11, weight: .regular); preview.textColor = ExplorerPalette.text; preview.backgroundColor = ExplorerPalette.surface
    let scroll = ExplorerScrollView(); scroll.documentView = preview; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.identifier = NSUserInterfaceItemIdentifier("text-preview"); paneBody.addSubview(scroll)
    let heading = label(NL("内容预览"), size: 12); heading.identifier = NSUserInterfaceItemIdentifier("text-heading"); paneBody.addSubview(heading)
    if result.truncated { let note = label(NL("仅显示前 16 KB"), size: 11, color: ExplorerPalette.secondary); note.identifier = NSUserInterfaceItemIdentifier("text-limit"); paneBody.addSubview(note) }
  }
  func layoutPane() {
    let width = pane.bounds.width
    pane.subviews.first { $0.identifier?.rawValue == "title" }?.frame = NSRect(x: 22, y: 20, width: width - 70, height: 20)
    pane.subviews.first { $0.identifier?.rawValue == "close" }?.frame = NSRect(x: width - 50, y: 14, width: 28, height: 28)
    paneScroll.frame = NSRect(x: 1, y: 54, width: max(0, width - 1), height: max(0, pane.bounds.height - 54))
    let metadata = paneBody.subviews.compactMap { child -> (Int, NSTextField)? in
      guard let id = child.identifier?.rawValue, id.hasPrefix("value-"), let index = Int(id.dropFirst(6)), let label = child as? NSTextField else { return nil }
      return (index, label)
    }.sorted { $0.0 < $1.0 }
    var contentY: CGFloat = 206
    for (index, value) in metadata {
      value.maximumNumberOfLines = 0; value.lineBreakMode = .byWordWrapping
      let textWidth = max(1, width - 44)
      let measured = (value.stringValue as NSString).boundingRect(with: NSSize(width: textWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: value.font ?? NSFont.systemFont(ofSize: 11)]).height
      let height = max(22, ceil(measured))
      value.frame = NSRect(x: 22, y: contentY, width: textWidth, height: height)
      contentY += height + (index == 0 || index % 2 == 0 ? 18 : 0)
    }
    let hasText = paneBody.subviews.contains { $0.identifier?.rawValue == "text-preview" }
    let quickY = paneMode == "preview" ? max(240, paneScroll.bounds.height - 46) : contentY + (hasText ? 260 : 12)
    for child in paneBody.subviews {
      switch child.identifier?.rawValue ?? "" {
      case "name": child.frame = NSRect(x: 22, y: paneMode == "preview" ? 11 : 170, width: width - 44, height: 25)
      case "preview-background": child.frame = NSRect(x: 22, y: 0, width: width - 44, height: 148)
      case "icon": child.frame = NSRect(x: (width - 70) / 2, y: 41, width: 70, height: 70)
      case "empty": child.frame = NSRect(x: 22, y: 76, width: width - 44, height: 25)
      case "total": child.frame = NSRect(x: 22, y: 113, width: width - 44, height: 22)
      case "quick-look": child.frame = NSRect(x: 22, y: quickY, width: width - 44, height: 30)
      case "text-heading": child.frame = NSRect(x: 22, y: contentY, width: width - 44, height: 22)
      case "text-preview":
        child.frame = NSRect(x: 22, y: contentY + 28, width: width - 44, height: 200)
        if let scroll = child as? NSScrollView, let text = scroll.documentView as? NSTextView {
          text.frame.size.width = scroll.contentSize.width; text.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: .greatestFiniteMagnitude); text.textContainer?.widthTracksTextView = true
          text.isVerticallyResizable = true; text.minSize = NSSize(width: 0, height: 200); text.sizeToFit()
        }
      case "text-limit": child.frame = NSRect(x: 22, y: contentY + 232, width: width - 44, height: 20)
      default: break
      }
    }
    detailsPreview?.frame = NSRect(x: 22, y: 46, width: max(0, width - 44), height: max(180, quickY - 58))
    paneBody.frame = NSRect(x: 0, y: 0, width: width, height: max(paneScroll.bounds.height, paneBody.subviews.map { $0.frame.maxY + 16 }.max() ?? 0))
  }

  func showProperties() {
    let chosen = selectedEntries(); guard let entry = chosen.first, let window = view.window else { return }
    let urls = chosen.map(\.url), selection = selectedPaths
    let title = chosen.count == 1 ? entry.name : NL("{0} 个项目", chosen.count)
    let location = Set(urls.map { $0.deletingLastPathComponent().path }).sorted().joined(separator: "、")
    let initial = [(NL("类型"), chosen.count == 1 ? entry.kind : NL("多个项目")), (NL("位置"), location), (NL("大小"), NL("正在计算…"))]
    var expectedIdentity: String?
    let rename: ((String) -> Void)? = chosen.count == 1 && !viewingTrash ? { [weak self] name in
      guard let self, let expected = expectedIdentity else { return }
      self.runSingle { try FileActions.rename(entry.url, to: name, expectedIdentity: expected) }
    } : nil
    let applyAttributes: ((Bool?, Bool?, UInt16?) -> Void)? = chosen.count == 1 && !viewingTrash ? { [weak self] hidden, locked, posixMode in
      guard let self else { return }
      let req = FilePropertyWriteRequest(hidden: hidden, locked: locked, posixMode: posixMode)
      guard !req.isEmpty else { return }
      let targetURL = entry.url, expected = expectedIdentity
      Task { @MainActor [weak self] in
        do {
          try await Task.detached(priority: .userInitiated) {
            try FilePropertiesWriter.apply(req, to: targetURL, expectedIdentity: expected)
          }.value
          self?.reload()
        } catch {
          guard let self else { return }
          self.operationError = self.errorMessage(error, at: targetURL)
          self.render()
        }
      }
    } : nil
    let present: (NSImage) -> Void = { [weak self, weak window] icon in
      guard let self, let window, window.isVisible, self.selectedPaths == selection else { return }
      ExplorerDialogs.properties(in: window, title: title, icon: icon, values: initial, rename: rename, onApplyAttributes: applyAttributes, load: {
        let task = Task.detached(priority: .utility) { try FilePropertiesReader.read(urls) }
        let result = try await withTaskCancellationHandler(operation: { try await task.value }, onCancel: { task.cancel() })
        var values = Array(initial.prefix(2)) + [(NL("大小"), ExplorerFormat.size(result.size)), (NL("占用空间"), ExplorerFormat.size(result.allocated) + NL("（{0} 字节）", result.allocated.formatted(.number.locale(NativeLanguage.formatLocale))))]
        if chosen.count > 1 || entry.isDirectory { values.append((NL("包含"), NL("{0} 个文件，{1} 个文件夹", result.files, result.folders))) }
        if chosen.count == 1 { values += [(NL("创建日期"), result.created.map(self.dateFormatter.string) ?? "—"), (NL("修改日期"), result.modified.map(self.dateFormatter.string) ?? "—")] }
        if let readOnly = result.readOnly { values.append((NL("只读"), readOnly ? NL("是") : NL("否"))) }
        if chosen.count == 1 { values.append((NL("隐藏"), entry.isHidden ? NL("是") : NL("否"))) }
        if result.skipped > 0 { values.append((NL("状态"), NL("{0} 个项目无法读取，统计不完整", result.skipped))) }
        expectedIdentity = result.metadata?.identity
        var details = [(NL("位置"), location), (NL("类型"), chosen.count == 1 ? entry.kind : NL("多个项目"))]
        var permissions: [(String, String)] = []
        if let metadata = result.metadata {
          details += [(NL("完整路径"), entry.url.path), (NL("扩展名"), entry.url.pathExtension.isEmpty ? "—" : entry.url.pathExtension), (NL("访问日期"), self.dateFormatter.string(from: metadata.accessed)), (NL("硬链接数"), String(metadata.hardLinks))]
          if let target = metadata.linkTarget { details.append((NL("链接目标"), target)) }
          permissions = [(NL("所有者 UID"), String(metadata.owner)), (NL("组 GID"), String(metadata.group)), (NL("POSIX 权限"), metadata.permissions)]
          if let readOnly = result.readOnly { permissions.append((NL("当前用户可写"), readOnly ? NL("否") : NL("是"))) }
        } else { permissions = [(NL("状态"), NL("选择单个项目查看权限"))] }
        return EDPropertyValues(general: values, details: details, permissions: permissions)
      })
    }
    if entry.isDirectory || chosen.count > 1 { present(ExplorerIcons.folder(size: 42, url: chosen.count == 1 ? entry.url : nil)) } else { _ = IconLoader.shared.request(entry, pixels: 128, completion: present) }
  }
  func showSettings(initialTab: Int = 0) {
    guard let window = view.window else { return }
    let rows = ExplorerShortcuts.actions.map { ($0.title, ExplorerShortcuts.bindings($0.id, overrides: shortcutOverrides).joined(separator: " / ")) }
    let shortcutDefaults = Dictionary(uniqueKeysWithValues: ExplorerShortcuts.actions.map { ($0.title, $0.defaults.joined(separator: " / ")) })
    let folder = defaults.dictionary(forKey: "defaultFolderView") ?? [:]
    let folderSettings = ["view": folder["view"] as? String ?? "icons", "iconSize": String(folder["iconSize"] as? Int ?? 64), "sort": folder["sort"] as? String ?? "name", "ascending": String(folder["ascending"] as? Bool ?? true)]
    ExplorerDialogs.settings(in: window, theme: defaults.string(forKey: "theme") ?? "light", onTheme: { [weak self] in self?.setAppearance($0) }, toolbar: toolbarOrder, onToolbar: { [weak self] order in
      guard let self else { return }; self.toolbarOrder = order.filter { self.commands[$0] != nil }; self.defaults.set(self.toolbarOrder, forKey: "toolbar"); self.view.needsLayout = true
    }, shortcutRows: rows, onShortcut: { [weak self] title, binding in
      guard let self, let action = ExplorerShortcuts.actions.first(where: { $0.title == title }) else { return }
      guard binding.isEmpty || binding != self.defaults.string(forKey: "wakeShortcut") else { self.operationError = NL("快捷键与唤醒快捷键冲突。"); self.render(); return }
      self.shortcutOverrides[action.id] = binding == action.defaults.joined(separator: " / ") ? nil : ExplorerShortcuts.normalize(binding); self.defaults.set(self.shortcutOverrides, forKey: "shortcuts"); self.syncMenuShortcuts()
    }, shortcutDefaults: shortcutDefaults, folderDefaults: folderSettings, onFolderDefaults: { [weak self] values in
      guard let self else { return }
      var updated = self.defaults.dictionary(forKey: "defaultFolderView") ?? [:]
      updated.merge(["view": values["view"] ?? "icons", "iconSize": Int(values["iconSize"] ?? "64") ?? 64, "sort": values["sort"] ?? "name", "ascending": values["ascending"] != "false"]) { _, new in new }
      self.defaults.set(updated, forKey: "defaultFolderView")
      if self.savedFolderViews[self.directory.path] == nil { self.restoreView(self.directory); self.updateMode(persist: false) }
    }, onResetFolders: { [weak self] in
      guard let self else { return }; self.savedFolderViews = [:]; self.defaults.removeObject(forKey: "folderViews"); self.restoreView(self.directory); self.updateMode(persist: false)
    }, browser: self, initialTab: initialTab)
  }
  func setAppearance(_ mode: String) { defaults.set(mode, forKey: "theme"); NSApp.appearance = mode == "system" ? nil : NSAppearance(named: mode == "dark" ? .darkAqua : .aqua); view.needsDisplay = true; table.reloadData(); collection.reloadData(); syncDualPaneAppearance() }
  func handleKey(_ event: NSEvent) -> NSEvent? {
    guard shouldHandleKeyEvent(event) else { return event }
    if event.type == .scrollWheel {
      guard !automaticRefreshBlocked, !(view.window?.firstResponder is NSTextView) else { return event }
      if event.modifierFlags.contains(.control), mode == .icons, content.bounds.contains(content.convert(event.locationInWindow, from: nil)), event.scrollingDeltaY != 0 {
        iconSize = min(128, max(32, iconSize + (event.scrollingDeltaY > 0 ? 8 : -8))); updateMode(); return nil
      }
      return event
    }
    if view.window?.firstResponder is ExplorerGroupCell, event.modifierFlags.intersection([.command, .control, .option]).isEmpty, [36, 76, 49].contains(event.keyCode) { return event }
    if renamingEntry != nil || view.window.map({ ExplorerDialogs.isPresenting(in: $0) || $0.attachedSheet != nil }) == true { return event }
    let fixed: [String: () -> Void] = [
      "Command+Shift+H": { [weak self] in if let self { self.navigate(to: self.home) } },
      "Command+Shift+D": { [weak self] in if let self { self.navigate(to: self.home.appendingPathComponent("Desktop")) } },
      "Command+Shift+O": { [weak self] in if let self { self.navigate(to: self.home.appendingPathComponent("Documents")) } },
      "Command+Alt+L": { [weak self] in if let self { self.navigate(to: self.home.appendingPathComponent("Downloads")) } },
      "Command+Shift+C": { [weak self] in self?.navigate(to: URL(string: "explorer://computer")!) },
      "Command+Alt+S": { [weak self] in guard let self else { return }; self.navigationPane.toggle(); self.defaults.set(self.navigationPane, forKey: "navigationPane"); self.view.needsLayout = true },
    ]
    let key = ExplorerShortcuts.key(event)
    if let action = fixed[key] { action(); return nil }
    let editing = view.window?.firstResponder is NSTextView
    guard let action = ExplorerShortcuts.match(event, overrides: shortcutOverrides) else {
      if key == "F4" { addressBar.ShowAddressHistory(); return nil }
      if key == "F6", dualPane || isSecondaryPane { switchDualPaneFocus(); return nil }
      if key == "Shift+F10", showKeyboardContext() { return nil }
      if !editing, ExplorerShortcuts.actions.contains(where: { shortcutOverrides[$0.id] != nil && $0.defaults.contains(key) }) { return nil }
      return event
    }
    if !directory.isFileURL && ["rename", "open", "select-all"].contains(action) { return event }
    let global = ["address", "search", "new-tab", "close-tab", "next-tab", "previous-tab", "last-tab"]
    if editing && !global.contains(action) && !action.hasPrefix("tab-") { return event }
    executeAction(action); return nil
  }
  func executeAction(_ action: String) {
    switch action {
    case "about": showSettings(initialTab: 3)
    case "settings": showSettings()
    case "properties": showProperties()
    case "rename": renameSelected()
    case "open": itemActionsManager.HandleInputEvent(.activate)
    case "copy": copySelection(cut: false)
    case "cut": copySelection(cut: true)
    case "paste": pasteFiles()
    case "undo": undoFiles()
    case "redo": redoFiles()
    case "move-here":
      clipboard = (filePasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []; clipboardChange = filePasteboard.changeCount; isCut = true; pasteFiles()
    case "duplicate": guard writable else { return }; let sources = selectedEntries().map(\.url), target = directory; runFileTransfer(sources, to: target, move: false)
    case "select-all": selectAllFiles()
    case "new-folder": createEntry(directory: true)
    case "trash": trashSelected()
    case "quick-look": previewSelected()
    case "back": back()
    case "forward": forward()
    case "parent": if directory.isFileURL { up() }
    case "address": focusAddress()
    case "search": focusSearch()
    case "new-tab": newTab()
    case "close-tab": closeTab()
    case "next-tab": switchTab(to: (activeTab + 1) % tabs.count)
    case "previous-tab": switchTab(to: (activeTab - 1 + tabs.count) % tabs.count)
    case "last-tab": switchTab(to: tabs.count - 1)
    case "extra-large-icons": setView(.icons, size: 128)
    case "icons": setView(.icons, size: 64)
    case "medium-icons": setView(.icons, size: 48)
    case "small-icons": setView(.icons, size: 32)
    case "list": setView(.list)
    case "details": setView(.details)
    case "tiles": setView(.tiles)
    case "content": setView(.content)
    case "preview": togglePane("preview")
    case "dual-pane": toggleDualPane()
    case "details-pane": togglePane("details")
    case "hidden": toggleHidden()
    case "refresh": IconLoader.shared.clear(); reload()
    default: if action.hasPrefix("tab-"), let number = Int(action.dropFirst(4)) { switchTab(to: number - 1) }
    }
  }
  func shortcutHint(_ action: String) -> String { ExplorerShortcuts.bindings(action, overrides: shortcutOverrides).first.map(ExplorerShortcuts.display) ?? "" }
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
      if menuItem.action == #selector(undo(_:)) { return editor.undoManager?.canUndo == true }
      if menuItem.action == #selector(redo(_:)) { return editor.undoManager?.canRedo == true }
    }
    if let window = view.window, ExplorerDialogs.isPresenting(in: window) { return false }
    switch menuItem.action {
    case #selector(openSelected): return selectedPaths.count == 1
    case #selector(previewSelected), #selector(revealSelected), #selector(copyPaths): return !selectedPaths.isEmpty
    case #selector(back): return tabs[activeTab].index > 0
    case #selector(forward): return tabs[activeTab].index + 1 < tabs[activeTab].history.count
    case #selector(undo(_:)): return !busy && !undoChanges.isEmpty
    case #selector(redo(_:)): return !busy && !redoChanges.isEmpty
    case #selector(up): return directory.isFileURL && directory.path != "/"
    default: return true
    }
  }
  func syncMenuShortcuts() {
    let mapping: [Selector: String] = [#selector(undo(_:)): "undo", #selector(redo(_:)): "redo", #selector(newTab): "new-tab", #selector(ApplicationDelegate.closeCurrentWindow): "close-tab", #selector(openSelected): "open", #selector(previewSelected): "quick-look", #selector(back): "back", #selector(forward): "forward", #selector(up): "parent", #selector(focusAddress): "address", #selector(focusSearch): "search", #selector(reload): "refresh"]
    for menu in NSApp.mainMenu?.items.compactMap(\.submenu) ?? [] {
      for item in menu.items {
        guard let action = item.action, let id = mapping[action] else { continue }
        guard let binding = ExplorerShortcuts.bindings(id, overrides: shortcutOverrides).first(where: { $0.contains("+") }) else { item.keyEquivalent = ""; continue }
        let parts = binding.split(separator: "+").map(String.init); let last = parts.last ?? ""
        let keys = ["Up": NSUpArrowFunctionKey, "Down": NSDownArrowFunctionKey, "Left": NSLeftArrowFunctionKey, "Right": NSRightArrowFunctionKey]
        item.keyEquivalent = keys[last].flatMap(UnicodeScalar.init).map(String.init) ?? last.lowercased()
        var flags: NSEvent.ModifierFlags = []
        if parts.contains("Command") { flags.insert(.command) }; if parts.contains("Control") { flags.insert(.control) }; if parts.contains("Alt") { flags.insert(.option) }; if parts.contains("Shift") { flags.insert(.shift) }
        item.keyEquivalentModifierMask = flags
      }
    }
    for (id, button) in commands { button.toolTip = (ExplorerShortcuts.actions.first { $0.id == id }?.title ?? button.toolTip ?? id) + " " + shortcutHint(id) }
  }
}

extension BrowserController {
  func importFinderFavorites() async throws -> String {
    let result = try await Task.detached { try FinderFavoritesReader.read() }.value
    let excludedPaths = Set([home.path, cloudDrive?.path].compactMap { $0 }).union(providerCloudDrives.map { $0.url.path })
    let count = places.merge(result.places, defaultPaths: defaultPlaces.map { $0.0.path }, excludedPaths: excludedPaths)
    savePlaces()
    return (count > 0 ? NL("已导入 {0} 项", count) : result.places.isEmpty ? NL("未找到收藏夹") : NL("没有新增收藏夹")) + (result.skipped > 0 ? NL(" · 跳过 {0} 项", result.skipped) : "")
  }
  func importFinderServers() async throws -> String {
    let result = try await Task.detached { try FinderServersReader.read() }.value
    let count = try NativeServerFavorites.merge(result.servers, into: defaults)
    return (count > 0 ? NL("已导入 {0} 项", count) : result.servers.isEmpty ? NL("未找到收藏的 SMB 服务器") : NL("没有新增服务器")) + (result.skipped > 0 ? NL(" · 跳过 {0} 项", result.skipped) : "")
  }
  func openWithMenu(_ urls: [URL]) -> ExplorerMenuItem {
    guard !urls.isEmpty else { return ExplorerMenuItem(title: NL("打开方式"), enabled: false) }
    let choose = ExplorerMenuItem(title: NL("选择其他应用"), icon: "applications", action: { [weak self] in self?.chooseApplication(urls) })
    return ExplorerMenuItem(title: NL("打开方式"), icon: "applications", children: [ExplorerMenuItem(title: NL("正在读取…"), enabled: false), choose], loadChildren: { [weak self] in
      let task = Task.detached(priority: .userInitiated) { NativeOpenWith.applications(urls) }
      let applications = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
      guard !Task.isCancelled else { return [] }
      var items = applications.map { app in ExplorerMenuItem(title: app.name + (app.isDefault ? NL("（默认）") : ""), applicationImage: NSWorkspace.shared.icon(forFile: app.url.path), action: { [weak self] in self?.open(urls, with: app.url) }) }
      var choose = choose; choose.divider = !items.isEmpty; items.append(choose); return items
    })
  }
  func chooseApplication(_ urls: [URL]) {
    guard let window = view.window else { return }
    let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.canChooseFiles = true; panel.allowedContentTypes = [.applicationBundle]; panel.directoryURL = URL(fileURLWithPath: "/Applications"); panel.title = NL("选择其他应用"); panel.prompt = NL("打开")
    panel.beginSheetModal(for: window) { [weak self] response in if response == .OK, let app = panel.url { self?.open(urls, with: app) } }
  }
  func open(_ urls: [URL], with application: URL) {
    NSWorkspace.shared.open(urls, withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
      if let error { DispatchQueue.main.async { self?.operationError = error.localizedDescription; self?.render() } }
    }
  }
  func openAsText(_ urls: [URL]) {
    guard !urls.isEmpty else { return }
    let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/open"); process.arguments = ["-n", "-b", "com.apple.TextEdit"] + urls.map(\.path) + ["--args", "-IgnoreHTML", "YES", "-IgnoreRichText", "YES"]
    do { try process.run() } catch { operationError = error.localizedDescription; render() }
  }
}


