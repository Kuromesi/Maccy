import AppKit.NSRunningApplication
import Combine
import Defaults
import KeyboardShortcuts
import Observation

enum PopupState {
  // Default; shortcut will toggle the popup
  case toggle
  // In this mode, every additional press of the main key
  // will cycle to the next item in the paste history list.
  // Releasing the modifier keys will accept selection and close the popup
  case cycle
  // Transition state when the shortcut is first pressed and
  // we don't know whether we are in "toggle" or "cycle" mode.
  case opening
}

// A wheel event alone doesn't imply that a different row moved under the pointer.
struct RecentScroll {
  private var startY: CGFloat = 0
  private var point: CGPoint?
  private var ignoreMomentum = false

  mutating func track(at location: CGPoint, contentY: CGFloat, momentum: Bool) -> Bool {
    if momentum && ignoreMomentum { return false }
    ignoreMomentum = false
    if point == nil { startY = contentY }
    point = location
    return true
  }

  mutating func finish(contentY: CGFloat, interrupted: Bool) -> CGPoint? {
    if interrupted { ignoreMomentum = true }
    defer { point = nil }
    return contentY == startY ? nil : point
  }
}

@Observable
class Popup {
  static let verticalSeparatorPadding = 6.0
  static let horizontalSeparatorPadding = 6.0
  static let verticalPadding: CGFloat = 5
  static let horizontalPadding: CGFloat = 5
  static let minimumPreviewHeight: CGFloat = 150

  // Radius used for items inset by the padding. Ensures they visually have the same curvature
  // as the menu.
  static let cornerRadius: CGFloat = if #available(macOS 26.0, *) {
    7
  } else {
    4
  }

  static let itemHeight: CGFloat = if #available(macOS 26.0, *) {
    24
  } else {
    22
  }

  var listHeight: CGFloat = 0
  var groupListHeight: CGFloat = 0
  var memberListHeight: CGFloat = 0
  var headerHeight: CGFloat = 0
  var extraTopHeight: CGFloat = 0
  var extraBottomHeight: CGFloat = 0
  var footerHeight: CGFloat = 0

  var fixedHeight: CGFloat { headerHeight + extraTopHeight + extraBottomHeight + footerHeight }
  var height: CGFloat { (fixedHeight + groupListHeight + listHeight).rounded(.up) }

  static func groupViewportHeight(count: Int, availableHeight: CGFloat, recentHeight: CGFloat) -> CGFloat {
    let spare = availableHeight - max(itemHeight, recentHeight)
    let slots = max(1, (max(availableHeight / 3, spare) / itemHeight).rounded(.down))
    return min(CGFloat(count), slots) * itemHeight
  }

  var minimumHeight: CGFloat {
    // At the minimum size both rows must fit alongside the divider and outer padding.
    let splitMinimum = 2 * Self.itemHeight + 4 * Self.verticalSeparatorPadding + 1
    return fixedHeight + max(3 * Self.itemHeight, groupListHeight > 0 ? splitMinimum : 0)
  }

  private var eventsMonitor: Any?
  @ObservationIgnored var dismissGroupIconPicker: (() -> Void)?
  @ObservationIgnored var recentViewport = CGRect.zero
  @ObservationIgnored var recentContentOrigin = CGPoint.zero
  @ObservationIgnored private var recentScroll = RecentScroll()
  @ObservationIgnored private var pendingScroll: DispatchWorkItem?
  @ObservationIgnored var recentHit: HistoryItemDecorator?
  let locateRecentRow = PassthroughSubject<CGPoint, Never>()
  var isScrollingRecents: Bool { pendingScroll != nil }

  private var state: PopupState = .toggle

  init() {
    KeyboardShortcuts.onKeyDown(for: .popup, action: handleFirstKeyDown)
    // Menu-bar opens need the same pointer handling even without a global shortcut.
    self.eventsMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.flagsChanged, .keyDown, .scrollWheel, .mouseMoved, .leftMouseDown, .rightMouseDown],
      handler: handleEvent
    )
  }

  isolated deinit {
    if let eventsMonitor { NSEvent.removeMonitor(eventsMonitor) }
  }

  func open(height: CGFloat, at popupPosition: PopupPosition = Defaults[.popupPosition]) {
    AppState.shared.appDelegate?.panel.open(height: height, at: popupPosition)
  }

  func reset() {
    cancelRecentScroll()
    state = .toggle
    KeyboardShortcuts.enable(.popup)
  }

  func close() {
    AppState.shared.appDelegate?.panel.close()  // close() calls reset
  }

  func isClosed() -> Bool {
    AppState.shared.appDelegate?.panel.isPresented != true
  }

  func preferredHeight(for newHeight: CGFloat) -> CGFloat {
    var minHeight = self.minimumHeight
    // If the preview is non-empty make sure the window accomodates for it to be visible.
    if AppState.shared.preview.state.isOpen && AppState.shared.navigator.leadSelection != nil {
      minHeight = max(minHeight, Self.minimumPreviewHeight)
    }
    minHeight = max(headerHeight + Self.verticalPadding, minHeight)

    return max(min(newHeight, Defaults[.windowSize].height), minHeight)
  }

  private func handleFirstKeyDown() {
    guard !AppState.shared.editingText else { return }

    if isClosed() {
      open(height: height)
      state = .opening
      KeyboardShortcuts.disable(.popup)  // Handle events via eventsMonitor. Re-enable on popup close
      return
    }

    // Maccy was not opened via shortcut. We assume toggle mode and close it
    close()
  }

  private func handleEvent(_ event: NSEvent) -> NSEvent? {
    if event.type == .mouseMoved {
      if isScrollingRecents, event.deltaX != 0 || event.deltaY != 0 { cancelRecentScroll() }
      return event
    }
    switch event.type {
    case .keyDown:
      if isScrollingRecents, KeyChord(event).usesCurrentSelection {
        // Never apply an action to a previous, off-screen row when the pointer is in a gap.
        guard finishRecentScroll(interrupted: true) else { return nil }
      } else {
        cancelRecentScroll()
      }
    case .leftMouseDown, .rightMouseDown:
      cancelRecentScroll()
    default:
      break
    }
    // A popover without a text field leaves keyboard focus in the floating panel.
    if event.type == .keyDown, let dismissGroupIconPicker, KeyChord(event) == .close,
       NSApp.characterPickerWindow == nil {
      dismissGroupIconPicker()
      return nil
    }
    guard !AppState.shared.editingText else { return event }

    switch event.type {
    case .scrollWheel:
      if event.scrollingDeltaY != 0, let panel = AppState.shared.appDelegate?.panel, event.window === panel {
        let location = event.locationInWindow
        let point = CGPoint(x: location.x, y: panel.frame.height - location.y)
        if recentViewport.contains(point) {
          guard recentScroll.track(at: point, contentY: recentContentOrigin.y, momentum: !event.momentumPhase.isEmpty)
          else { return nil }
          scheduleRecentSelection()
        } else {
          cancelRecentScroll()
        }
      }
      return event
    case .keyDown:
      return handleKeyDown(event)
    case .flagsChanged:
      return handleFlagsChanged(event)
    default:
      return event
    }
  }

  // A page-sized wheel input can keep moving the content after the last event.
  func recentContentMoved() {
    if isScrollingRecents { scheduleRecentSelection() }
  }

  private func scheduleRecentSelection() {
    pendingScroll?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.finishRecentScroll(interrupted: false) }
    pendingScroll = work
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(55), execute: work)
  }

  private func cancelRecentScroll() {
    pendingScroll?.cancel()
    pendingScroll = nil
    _ = recentScroll.finish(contentY: recentContentOrigin.y, interrupted: true)
  }

  @discardableResult
  private func finishRecentScroll(interrupted: Bool) -> Bool {
    pendingScroll?.cancel()
    pendingScroll = nil
    guard let point = recentScroll.finish(contentY: recentContentOrigin.y, interrupted: interrupted) else { return true }
    let state = AppState.shared
    let navigator = state.navigator
    guard !isClosed(), !state.editingText, !navigator.isDragAndDropInProgress,
          !navigator.isMultiSelectInProgress else { return true }
    guard recentViewport.contains(point) else { return false }
    locateRecentRow.send(CGPoint(x: point.x - recentContentOrigin.x, y: point.y - recentContentOrigin.y))
    guard let item = recentHit else { return false }
    recentHit = nil
    navigator.hoverSelectionWhileKeyboardNavigating = nil
    navigator.isKeyboardNavigating = false
    if navigator.leadSelection != item.id { navigator.selectWithoutScrolling(item: item) }
    navigator.lastMainRowPointer = NSEvent.mouseLocation
    return true
  }

  private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
    if isHotKeyCode(Int(event.keyCode)) {
      if let item = History.shared.pressedShortcutItem {
        AppState.shared.navigator.select(item: item)
        let modifierFlags = NSEvent.ModifierFlags.currentModifierFlags
        Task { @MainActor in
          AppState.shared.history.select(item, flags: modifierFlags)
        }
        return nil
      }

      if state == .opening {
        state = .cycle
        // Next 'if' will highlight next item and then return nil
      }

      if state == .cycle {
        AppState.shared.navigator.highlightNext(allowCycle: true)
        return nil
      }

      if state == .toggle && isHotKeyModifiers(event.modifierFlags) {
        close()
        return nil
      }
    }

    return event
  }

  private func handleFlagsChanged(_ event: NSEvent) -> NSEvent? {
    // If we are in cycle mode, releasing modifiers triggers a selection
    if state == .cycle && allModifiersReleased(event) {
      state = .toggle
      let modifierFlags = NSEvent.ModifierFlags.currentModifierFlags
      DispatchQueue.main.async {
        let appState = AppState.shared
        if appState.navigator.selectedGroup == nil {
          appState.select(flags: modifierFlags)
        }
      }
      return nil
    }

    // Otherwise if in opening mode, enter toggle mode
    if state == .opening && allModifiersReleased(event) {
      state = .toggle
      return event
    }

    return event
  }

  private func isHotKeyCode(_ keyCode: Int) -> Bool {
    guard let shortcut = KeyboardShortcuts.Name.popup.shortcut else {
      return false
    }

    return shortcut.key?.rawValue == keyCode
  }

  private func isHotKeyModifiers(_ modifiers: NSEvent.ModifierFlags) -> Bool {
    guard let shortcut = KeyboardShortcuts.Name.popup.shortcut else {
      return false
    }

    return modifiers.intersection(.deviceIndependentFlagsMask) ==
      shortcut.modifiers.intersection(.deviceIndependentFlagsMask)
  }

  private func allModifiersReleased(_ event: NSEvent) -> Bool {
    return event.modifierFlags.isDisjoint(with: .deviceIndependentFlagsMask)
  }
}
