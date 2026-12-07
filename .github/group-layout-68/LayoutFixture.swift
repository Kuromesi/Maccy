#if DEBUG
import AppKit

extension AppDelegate {
  fileprivate func openLayoutFixture() {
    guard CommandLine.arguments.contains("layout-fixture") else { return }
    let compact = CommandLine.arguments.contains("compact-layout")
    let windowGeometry = CommandLine.arguments.contains("preview-window")
    let imageRecent = CommandLine.arguments.contains("image-recent")
    Task { @MainActor in
      do {
        let state = AppState.shared
        let width: CGFloat = windowGeometry ? 450 : (compact ? 365 : 430)
        let height: CGFloat = windowGeometry ? 800 : (compact ? 360 : 640)
        Defaults[.ignoreEvents] = true
        Defaults[.pasteByDefault] = false
        Defaults[.popupPosition] = .center
        Defaults[.previewDelay] = windowGeometry ? 1500 : 250
        Defaults[.openPreviewAutomatically] = true
        Defaults[.pinTo] = .top
        Defaults[.showFooter] = true
        Defaults[.windowSize] = NSSize(width: width, height: height)
        Defaults[.imageMaxHeight] = 72
        state.preview.contentWidth = width
        state.preview.slideoutWidth = windowGeometry ? 400 : 230
        try await state.history.load()

        @MainActor func entry(_ text: String, type: NSPasteboard.PasteboardType = .string, data: Data? = nil)
          -> HistoryItemDecorator {
          let item = HistoryItem(contents: [
            HistoryItemContent(type: type.rawValue, value: data ?? Data(text.utf8))
          ])
          item.title = text
          return state.history.add(item)
        }

        if !windowGeometry {
          state.history.togglePin(entry("Pinned example"))
        }
        let command = entry("git status --short")
        try state.history.move(command, toGroupNamed: "01 Commands")
        try state.history.rename(command, to: "Working tree")
        if windowGeometry {
          _ = entry("Recent example")
          state.history.expand(nil)
          panel.open(height: state.popup.height, at: .center)
          return
        }
        if compact {
          let image = NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil)!
          let screenshot = entry("", type: .tiff, data: image.tiffRepresentation!)
          try state.history.move(screenshot, toGroupNamed: "01 Commands")
          let file = entry("file:///tmp/group-preview-example.txt", type: .fileURL)
          try state.history.move(file, toGroupNamed: "01 Commands")
        }
        let longName = "02 用于检查窄窗口能否完整显示的超长文件夹名称 · 测试资料、终端命令、日志片段与跨项目开发文档"
        try state.history.move(entry("docker compose logs --tail=50 api"), toGroupNamed: longName)
        let empty = entry("Former member of an empty folder")
        try state.history.move(empty, toGroupNamed: "03 Empty folder")
        try state.history.move(empty, toGroupNamed: nil)
        if compact {
          for index in 4...12 {
            try state.history.move(entry("Example for group \(index)"), toGroupNamed: String(format: "%02d Samples", index))
          }
        }
        for index in 1...(compact ? 40 : 5) {
          _ = entry("Copy \(index) · Synthetic terminal output")
        }
        _ = entry("Second recent example")
        if imageRecent {
          let image = NSImage(size: NSSize(width: 160, height: 160), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            NSBezierPath(rect: rect).fill()
            return true
          }
          _ = entry("Synthetic OCR label", type: .tiff, data: image.tiffRepresentation!)
        } else {
          _ = entry("Recent example")
        }
        state.history.expand(nil)
        panel.open(height: height, at: .center)
      } catch {
        NSApp.presentError(error)
      }
    }
  }
}
#endif
