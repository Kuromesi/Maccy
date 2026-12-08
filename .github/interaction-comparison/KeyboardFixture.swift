#if DEBUG
import AppKit

extension AppDelegate {
  fileprivate func openKeyboardFixture() {
    guard CommandLine.arguments.contains("keyboard-fixture-82") else { return }
    Task { @MainActor in
      let state = AppState.shared
      let height: CGFloat = 360
      Defaults[.ignoreEvents] = true
      Defaults[.pasteByDefault] = false
      Defaults[.openPreviewAutomatically] = false
      Defaults[.showFooter] = false
      Defaults[.pinTo] = .top
      Defaults[.popupPosition] = .center
      Defaults[.windowSize] = NSSize(width: 420, height: height)
      state.preview.contentWidth = 420
      state.preview.slideoutWidth = 340
      try await state.history.load()

      @MainActor func add(_ value: String, pin: String? = nil) -> HistoryItemDecorator {
        let clip = HistoryItem(contents: [
          HistoryItemContent(type: NSPasteboard.PasteboardType.string.rawValue, value: Data(value.utf8))
        ])
        clip.title = value
        clip.pin = pin
        return state.history.add(clip)
      }

      try state.history.move(add("git status --short"), toGroupNamed: "Keyboard Commands")
      if CommandLine.arguments.contains("keyboard-fixture-pinned-member") {
        try state.history.move(add("Pinned deployment command", pin: "k"), toGroupNamed: "Keyboard Commands")
      }
      _ = add("Latest ordinary example")
      state.history.expand(nil)
      panel.open(height: height, at: .center)
    }
  }
}
#endif
