import AppKit
import ExplorerCore

final class DualPaneDividerView: NSView {
  var onDrag: ((CGFloat) -> Void)?
  private var dragging = false
  private var hovering = false
  private var tracker: NSTrackingArea?

  override var isFlipped: Bool { true }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let tracker { removeTrackingArea(tracker) }
    tracker = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
    if let tracker { addTrackingArea(tracker) }
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .resizeLeftRight)
  }

  override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
  override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }

  override func mouseDown(with event: NSEvent) {
    dragging = true
    needsDisplay = true
  }

  override func mouseDragged(with event: NSEvent) {
    guard dragging, let parent = superview else { return }
    let pt = parent.convert(event.locationInWindow, from: nil)
    onDrag?(pt.x)
  }

  override func mouseUp(with event: NSEvent) {
    dragging = false
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    ExplorerPalette.surface.setFill()
    dirtyRect.fill()
    let lineColor: NSColor = (dragging || hovering) ? ExplorerPalette.accent : ExplorerPalette.border
    lineColor.setFill()
    let lineWidth: CGFloat = (dragging || hovering) ? 2 : 1
    NSRect(x: floor((bounds.width - lineWidth) / 2), y: 0, width: lineWidth, height: bounds.height).fill()
  }
}

extension BrowserController {
  var isPrimaryOwningFocus: Bool {
    guard dualPane, let secondary = secondaryBrowser, let responder = view.window?.firstResponder as? NSView else { return true }
    return !responder.isDescendant(of: secondary.view)
  }

  func toggleDualPane(initialURL: URL? = nil) {
    guard !isSecondaryPane, desktop == nil else {
      parentBrowser?.toggleDualPane(initialURL: initialURL)
      return
    }
    setDualPane(!dualPane, initialURL: initialURL)
  }

  func setDualPane(_ enabled: Bool, initialURL: URL? = nil) {
    guard !isSecondaryPane, desktop == nil else { return }
    if enabled == dualPane { return }
    dualPane = enabled
    defaults.set(enabled, forKey: "dualPane")
    let savedRatio = defaults.double(forKey: "dualPaneRatio")
    if savedRatio >= 0.25 && savedRatio <= 0.75 { dualPaneRatio = CGFloat(savedRatio) }

    if enabled {
      let target = initialURL ?? directory
      let secondary = BrowserController(initial: target, defaults: defaults)
      secondary.isSecondaryPane = true
      secondary.parentBrowser = self
      secondary.home = home
      secondary.versionControl = versionControl
      secondary.systemIntegration = systemIntegration
      secondary.testTrashDirectory = testTrashDirectory
      secondary.filePasteboard = filePasteboard
      secondary.navigationPane = false
      secondary.paneMode = ""

      let divider = DualPaneDividerView(frame: .zero)
      divider.onDrag = { [weak self] xInParent in
        guard let self else { return }
        let width = self.view.bounds.width
        let sidebarWidth: CGFloat = self.navigationPane ? (width <= 900 ? 175 : width <= 1100 ? 185 : 208) : 0
        let paneWidth: CGFloat = self.paneMode.isEmpty ? 0 : (width <= 900 ? 242 : 276)
        let available = max(1, width - sidebarWidth - paneWidth - 6)
        let ratio = max(0.25, min(0.75, (xInParent - sidebarWidth) / available))
        self.dualPaneRatio = ratio
        self.defaults.set(Double(ratio), forKey: "dualPaneRatio")
        self.layoutChrome()
      }

      addChild(secondary)
      view.addSubview(divider)
      view.addSubview(secondary.view)
      secondaryBrowser = secondary
      dualPaneDivider = divider
      layoutChrome()
      secondary.focusFileView()
    } else {
      secondaryBrowser?.stopObserving()
      secondaryBrowser?.view.removeFromSuperview()
      secondaryBrowser?.removeFromParent()
      secondaryBrowser = nil
      dualPaneDivider?.removeFromSuperview()
      dualPaneDivider = nil
      layoutChrome()
      focusFileView()
    }
  }

  func focusFileView() {
    view.window?.makeFirstResponder(mode == .details ? table : collection)
  }

  func switchDualPaneFocus() {
    if isSecondaryPane {
      parentBrowser?.focusFileView()
      return
    }
    guard dualPane, let secondary = secondaryBrowser else { return }
    if isPrimaryOwningFocus {
      secondary.focusFileView()
    } else {
      focusFileView()
    }
  }

  func shouldHandleKeyEvent(_ event: NSEvent) -> Bool {
    guard event.window === view.window else { return false }
    if isSecondaryPane {
      guard let responder = view.window?.firstResponder as? NSView else { return false }
      return responder.isDescendant(of: view)
    }
    if dualPane, let secondary = secondaryBrowser, let responder = view.window?.firstResponder as? NSView, responder.isDescendant(of: secondary.view) {
      return false
    }
    return true
  }
}
