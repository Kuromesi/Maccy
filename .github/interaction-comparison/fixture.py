from pathlib import Path
import json

delegate = Path("Maccy/AppDelegate.swift")
app = delegate.read_text()
needle = "      ContentView()\n    }\n  }\n\n  func applicationShouldHandleReopen"
fixture = r"""
    #if DEBUG
    if CommandLine.arguments.contains("interaction-comparison") {
      Task { @MainActor in
        let state = AppState.shared
        NSApp.appearance = NSAppearance(named: .darkAqua)
        panel.appearance = NSApp.appearance
        Defaults[.ignoreEvents] = true
        Defaults[.pasteByDefault] = false
        Defaults[.pinTo] = .top
        Defaults[.showFooter] = true
        Defaults[.windowSize] = NSSize(width: 460, height: 420)
        Defaults[.openPreviewAutomatically] = true
        Defaults[.previewDelay] = 300
        state.preview.contentWidth = 460
        state.preview.slideoutWidth = 260
        try await state.history.load()

        @MainActor func add(_ text: String) throws -> HistoryItemDecorator {
          let item = HistoryItem(contents: [
            HistoryItemContent(type: NSPasteboard.PasteboardType.string.rawValue, value: Data(text.utf8))
          ])
          item.title = text
          try state.history.insertIntoStorage(item)
          return state.history.add(item)
        }

        let reference = try add("https://example.com/handbook")
        try state.history.move(reference, toGroupNamed: "工作链接")
        try state.history.rename(reference, to: "团队开发手册")
        let log = try add("git log --oneline -5")
        try state.history.move(log, toGroupNamed: "常用命令")
        try state.history.rename(log, to: "查看最近提交")
        let status = try add("git status --short")
        try state.history.move(status, toGroupNamed: "常用命令")
        try state.history.rename(status, to: "查看工作区状态")
        state.history.expand(nil)
        _ = try add("本周发布清单")
        _ = try add("待复核的设计稿")
        _ = try add("明天的会议提纲")
        panel.open(height: 420, at: .center)
      }
    }
    #endif
"""
assert app.count(needle) == 1
delegate.write_text(app.replace(needle, "      ContentView()\n    }\n" + fixture.rstrip() +
                                "\n  }\n\n  func applicationShouldHandleReopen"))

clipboard = Path("Maccy/Clipboard.swift")
source = clipboard.read_text()
assert source.count("private let pasteboard = NSPasteboard.general") == 1
clipboard.write_text(source.replace("private let pasteboard = NSPasteboard.general",
                                    'private let pasteboard = NSPasteboard(name: .init("org.maccy.ChineseGroupScreenshots"))'))

tests = Path("MaccyUITests/MaccyUITests.swift")
tests.write_text(Path(__file__).with_name("Comparison.swift").read_text())
plan = Path("Maccy.xctestplan")
options = json.loads(plan.read_text())
options["defaultOptions"].pop("testRepetitionMode", None)
plan.write_text(json.dumps(options))
