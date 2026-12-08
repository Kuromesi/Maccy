from pathlib import Path
import json

delegate = Path("Maccy/AppDelegate.swift")
app = delegate.read_text()
needle = "      ContentView()\n    }\n  }\n\n  func applicationShouldHandleReopen"
fixture = r"""
    #if DEBUG
    if CommandLine.arguments.contains("group-sidebar-fixture") {
      Task { @MainActor in
        let state = AppState.shared
        let crowded = CommandLine.arguments.contains("crowded")
        let width: CGFloat = crowded ? 450 : 420
        let height: CGFloat = crowded ? 360 : 430
        NSApp.appearance = NSAppearance(named: .darkAqua)
        panel.appearance = NSApp.appearance
        Defaults[.ignoreEvents] = true
        Defaults[.pasteByDefault] = false
        Defaults[.pinTo] = .top
        Defaults[.popupPosition] = .center
        Defaults[.showFooter] = true
        Defaults[.windowSize] = NSSize(width: width, height: height)
        Defaults[.openPreviewAutomatically] = true
        Defaults[.previewDelay] = 300
        state.preview.contentWidth = width
        state.preview.slideoutWidth = crowded ? 400 : 280
        try await state.history.load()

        @MainActor func add(_ text: String) -> HistoryItemDecorator {
          let item = HistoryItem(contents: [
            HistoryItemContent(type: NSPasteboard.PasteboardType.string.rawValue, value: Data(text.utf8))
          ])
          item.title = text
          return state.history.add(item)
        }

        @MainActor func save(_ text: String, as alias: String, in group: String) throws {
          let item = add(text)
          try state.history.move(item, toGroupNamed: group)
          try state.history.rename(item, to: alias)
        }

        state.history.togglePin(add("随手备忘"))
        try save("https://example.com/handbook", as: "团队开发手册", in: "工作链接")
        try save("发布前确认构建、变更记录与回滚步骤", as: "发版核对表", in: "项目备忘")
        if crowded {
          try save("git branch --remotes", as: "查看全部远程分支", in: "常用命令")
          for index in 1...12 {
            try save("git show HEAD~\(index)", as: "查看历史提交 \(index)", in: "常用命令")
          }
          for index in 4...12 {
            try save("第 \(index) 个分组的示例条目", as: "项目资料 \(index)", in: "示例分组 \(index)")
          }
          for index in 1...40 {
            _ = add("工作记录 \(index)")
          }
        }
        try save("git branch --show-current", as: "查看当前分支", in: "常用命令")
        try save("git log --oneline -5", as: "查看最近提交", in: "常用命令")
        try save("git status --short", as: "查看工作区状态", in: "常用命令")
        _ = add("本周发布清单")
        _ = add("待复核的设计稿")
        _ = add("明天的会议提纲")
        panel.open(height: height, at: .center)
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
                                    'private let pasteboard = NSPasteboard(name: .init("org.maccy.GroupSidebarQA"))'))

tests = Path("MaccyUITests/MaccyUITests.swift")
tests.write_text(Path(__file__).with_name("Comparison.swift").read_text())
plan = Path("Maccy.xctestplan")
options = json.loads(plan.read_text())
options["defaultOptions"].pop("testRepetitionMode", None)
plan.write_text(json.dumps(options))
