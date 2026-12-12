import Defaults
import Logging
import Observation
import SwiftUI

enum SlideoutState {
  case opening
  case closing
  case open
  case closed

  var isAnimating: Bool {
    switch self {
    case .closed, .open:
      return false
    case .opening, .closing:
      return true
    }
  }

  var isOpen: Bool {
    switch self {
    case .open, .opening:
      return true
    case .closed, .closing:
      return false
    }
  }

  fileprivate func toggleWithAnimation() -> SlideoutState {
    switch self {
    case .open, .opening:
      return .closing
    case .closed, .closing:
      return .opening
    }
  }

  func animationDone() -> SlideoutState {
    switch self {
    case .open, .opening:
      return .open
    case .closed, .closing:
      return .closed
    }
  }
}

enum SlideoutPlacement {
  case left
  case right
}

enum SlideoutToggleTrigger {
  case autoOpen
  case manual
}

enum ResizingMode {
  case none
  case content
  case slideout
}

@Observable
class SlideoutController {
  let logger = Logger(label: "org.p0deje.Maccy")
  private static let animationDuration = 0.18

  let onContentResize: (CGFloat) -> Void
  let onSlideoutResize: (CGFloat) -> Void

  let minimumContentWidth: CGFloat = 200
  var contentResizeWidth: CGFloat = 0

  let minimumSlideoutWidth: CGFloat = 200
  var slideoutResizeWidth: CGFloat = 0

  private var _contentWidth: CGFloat = 0
  var contentWidth: CGFloat {
    get { return _contentWidth }
    set {
      _contentWidth = max(minimumContentWidth, newValue).rounded()
      onContentResize(_contentWidth)
    }
  }
  private var _slideoutWidth: CGFloat = 400
  var slideoutWidth: CGFloat {
    get { return _slideoutWidth }
    set {
      _slideoutWidth = max(minimumSlideoutWidth, newValue).rounded()
      onSlideoutResize(_slideoutWidth)
    }
  }

  var placement: SlideoutPlacement = .right
  var state: SlideoutState = .closed
  var resizingMode: ResizingMode = .none

  var nswindow: NSWindow? {
    return AppState.shared.appDelegate?.panel
  }

  private var transitionAnchorX: CGFloat = 0
  private var screenAdjustmentX: CGFloat = 0
  private var transitionNumber = 0

  private var autoOpenTask: Task<Void, Never>?
  private var autoOpenSuppressed = false
  private var autoOpenEnabled = true

  init(onContentResize: @escaping (CGFloat) -> Void, onSlideoutResize: @escaping (CGFloat) -> Void) {
    self.onContentResize = onContentResize
    self.onSlideoutResize = onSlideoutResize
  }

  func closedOriginX(for frame: NSRect) -> CGFloat {
    if state.isAnimating { return transitionAnchorX }
    if state == .closed { return frame.minX }
    return frame.minX + (placement == .left ? slideoutWidth : 0) - screenAdjustmentX
  }

  func computePlacement(contentX: CGFloat, expandedWidth: CGFloat, in screen: NSRect?) -> SlideoutPlacement {
    guard let screen else { return placement }
    if !AppState.shared.history.groups.isEmpty && contentX - slideoutWidth >= screen.minX {
      return .left
    }
    return contentX + expandedWidth > screen.maxX ? .left : .right
  }

  func computeSizeWithPreview(_ size: NSSize, state newState: SlideoutState) -> NSSize {
    var newSize = size
    if newState.isOpen {
      newSize.width += slideoutWidth
    }
    let popup = AppState.shared.popup
    newSize.height = popup.preferredHeight(for: popup.height)
    return newSize
  }

  func togglePreview(trigger: SlideoutToggleTrigger = .manual) {
    if !state.isOpen {
      guard AppState.shared.navigator.hasPreview else { return }
    }

    guard let window = nswindow else { return }
    let navigator = AppState.shared.navigator
    if state.isOpen, let group = navigator.selectedMemberGroup {
      navigator.select(id: group.rowID)
    }

    if trigger == .manual {
      autoOpenSuppressed = state.isOpen
    }
    cancelAutoOpen()
    transitionAnchorX = closedOriginX(for: window.frame)
    state = state.toggleWithAnimation()
    var newSize = window.frame.size
    newSize.width = contentWidth
    newSize = computeSizeWithPreview(newSize, state: state)
    var newOrigin = NSPoint(x: transitionAnchorX, y: window.frame.maxY - newSize.height)
    if state.isOpen {
      let screen = window.screen?.visibleFrame
      placement = computePlacement(contentX: transitionAnchorX, expandedWidth: newSize.width, in: screen)
      let proposedX = transitionAnchorX - (placement == .left ? slideoutWidth : 0)
      // When neither side has room, shift both panes together and remember the shift for closing.
      newOrigin.x = screen.map { max($0.minX, min(proposedX, $0.maxX - newSize.width)) } ?? proposedX
      screenAdjustmentX = newOrigin.x - proposedX
    }

    transitionNumber += 1
    let thisTransition = transitionNumber
    let expectedState = state
    NSAnimationContext.runAnimationGroup { context in
      context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : Self.animationDuration
      context.completionHandler = {
        guard self.transitionNumber == thisTransition, self.state == expectedState else { return }
        self.state = expectedState.animationDone()
        // A folder can change height while the preview is sliding. Apply the latest measurement now.
        let appState = AppState.shared
        appState.appDelegate?.panel.verticallyResize(to: appState.popup.preferredHeight(for: appState.popup.height))
      }
      window.animator().setFrame(NSRect(origin: newOrigin, size: newSize), display: true)
    }
  }

  func startResize(mode: ResizingMode) {
    logger.info("Starting resize with mode \(mode)")
    resizingMode = mode
    contentWidth = contentResizeWidth
    // The hidden preview measures zero while the user resizes the list.
    if state.isOpen { slideoutWidth = slideoutResizeWidth }
  }

  func endResize() {
    logger.info("Ended resize. Mode was \(resizingMode)")
    switch resizingMode {
    case .none:
      return
    case .content:
      contentWidth = contentResizeWidth
    case .slideout:
      slideoutWidth = slideoutResizeWidth
    }
    resizingMode = .none
  }

  func startAutoOpen() {
    cancelAutoOpen()

    guard Defaults[.openPreviewAutomatically] else { return }
    guard autoOpenEnabled else { return }
    guard !autoOpenSuppressed else { return }
    guard !state.isOpen else { return }

    autoOpenTask = Task { @MainActor in
      try? await Task.sleep(for: .milliseconds(Defaults[.previewDelay]))
      guard !Task.isCancelled else { return }
      guard Defaults[.openPreviewAutomatically] else { return }

      if !state.isOpen {
        togglePreview(trigger: .autoOpen)
      }
    }
  }

  func cancelAutoOpen() {
    autoOpenTask?.cancel()
    autoOpenTask = nil
  }

  func enableAutoOpen() {
    autoOpenEnabled = true
  }

  func disableAutoOpen() {
    autoOpenEnabled = false
    cancelAutoOpen()
  }

  func resetAutoOpenSuppression() {
    autoOpenSuppressed = false
  }
}
