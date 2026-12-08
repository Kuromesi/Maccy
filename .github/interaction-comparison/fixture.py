from pathlib import Path
import json
import os

delegate = Path("Maccy/AppDelegate.swift")
app = delegate.read_text()
needle = "      ContentView()\n    }\n  }\n\n  func applicationShouldHandleReopen"
fixture = r"""
    #if DEBUG
    if CommandLine.arguments.contains("group-sidebar-fixture") {
      Task { @MainActor in
        let state = AppState.shared
        let crowded = CommandLine.arguments.contains("crowded")
        let timing = CommandLine.arguments.contains("hover-timing")
        let opensRight = CommandLine.arguments.contains("timing-right")
        let singleMember = CommandLine.arguments.contains("single-member")
        let previews = (timing && !singleMember) || CommandLine.arguments.contains("preview-variants")
        let position: PopupPosition = opensRight ? .lastPosition : .center
        let commands = crowded ? "常用命令 · 部署发布、线上巡检、回滚核对与跨项目协作手册" : "常用命令"
        let width: CGFloat = crowded ? 450 : 420
        let height: CGFloat = crowded ? 360 : 430
        NSApp.appearance = NSAppearance(named: .darkAqua)
        panel.appearance = NSApp.appearance
        Defaults[.ignoreEvents] = true
        Defaults[.pasteByDefault] = false
        Defaults[.pinTo] = .top
        Defaults[.popupPosition] = position
        Defaults[.showFooter] = true
        Defaults[.windowSize] = NSSize(width: width, height: height)
        Defaults[.openPreviewAutomatically] = true
        Defaults[.previewDelay] = 300
        state.preview.contentWidth = width
        state.preview.slideoutWidth = crowded ? 400 : 280
        if opensRight {
          let screen = NSScreen.main!.visibleFrame
          Defaults[.windowPosition] = NSPoint(x: (width / 2 + 32) / screen.width, y: 0.75)
        }
        try await state.history.load()

        @MainActor func add(_ text: String) -> HistoryItemDecorator {
          let item = HistoryItem(contents: [
            HistoryItemContent(type: NSPasteboard.PasteboardType.string.rawValue, value: Data(text.utf8))
          ])
          item.title = text
          return state.history.add(item)
        }

        @MainActor func save(_ text: String, as alias: String? = nil, in group: String) throws {
          let item = add(text)
          try state.history.move(item, toGroupNamed: group)
          if let alias { try state.history.rename(item, to: alias) }
        }

        state.history.togglePin(add("随手备忘"))
        if !timing {
          try save("https://example.com/handbook", as: "团队开发手册", in: "工作链接")
          try save("发布前确认构建、变更记录与回滚步骤", as: "发版核对表", in: "项目备忘")
        }
        if crowded {
          try save("git branch --remotes", as: "查看全部远程分支及各环境发布候选分支的跟踪状态并核对命名", in: commands)
          for index in 1...36 {
            try save("git show HEAD~\(index)", as: "查看历史提交 \(index)", in: commands)
          }
          for index in 4...23 {
            let number = String(format: "%02d", index)
            try save("第 \(index) 个分组的示例条目", as: "项目资料 \(index)", in: "示例分组 \(number)")
          }
          try save("https://example.com/archive", as: "发布归档索引", in: "高频资料归档")
          for index in 1...40 {
            _ = add("工作记录 \(index)")
          }
        }
        if !timing {
          try save("git branch --show-current", as: "查看当前分支", in: commands)
          try save("git log --oneline -5", as: "查看最近提交", in: commands)
          try save("git status --short", as: "查看工作区状态", in: commands)
        }
        if previews {
          let image = NSImage(size: NSSize(width: 160, height: 96), flipped: false) { rect in
            NSColor(srgbRed: 0.08, green: 0.72, blue: 0.68, alpha: 1).setFill()
            NSBezierPath(rect: rect).fill()
            NSColor.white.setFill()
            let mountain = NSBezierPath()
            mountain.move(to: NSPoint(x: 25, y: 20))
            mountain.line(to: NSPoint(x: 76, y: 72))
            mountain.line(to: NSPoint(x: 123, y: 20))
            mountain.close()
            mountain.fill()
            NSColor.systemYellow.setFill()
            NSBezierPath(ovalIn: NSRect(x: 110, y: 59, width: 22, height: 22)).fill()
            return true
          }
          let picture = HistoryItem(contents: [
            HistoryItemContent(type: NSPasteboard.PasteboardType.tiff.rawValue, value: image.tiffRepresentation!)
          ])
          let item = state.history.add(picture)
          try state.history.move(item, toGroupNamed: "内容预览")
          try state.history.rename(item, to: "颜色样张")
          try save("Deploy checklist: confirm build version and owner before release. MIDDLEPROBE verify rollback steps before publishing the final changelog.", in: "内容预览")
          try save("git status --short --branch", as: "查看分支状态", in: "内容预览")
          try save("npm run dev", in: "内容预览")
          if timing {
            for index in 1...(opensRight ? 6 : 4) {
              try save("git log --oneline -\(index)", as: "查看最新提交 \(index)", in: "内容预览")
            }
          }
        }
        if singleMember { try save("npm run dev", in: "内容预览") }
        if timing {
          for index in 1...8 { _ = add("普通复制 \(index)") }
        }
        _ = add("本周发布清单")
        _ = add("待复核的设计稿")
        let latest = add("明天的会议提纲")
        if crowded {
          let commandGroup = state.history.groups.first { $0.name == commands }!
          let count = state.history.members(of: commandGroup).count
          precondition(state.history.groups.count == 24 && count == 40)
          print("QA-FIXTURE \(state.history.groups.count) folders; dense group has \(count) members")
        }
        if timing { HoverTimingProbe.install(recentID: latest.id) }
        panel.open(height: height, at: position)
      }
    }
    #endif
"""
assert app.count(needle) == 1
here = Path(__file__).parent
delegate.write_text(
    app.replace(needle, "      ContentView()\n    }\n" + fixture.rstrip() +
                "\n  }\n\n  func applicationShouldHandleReopen")
    + "\n" + (here / "HoverTimingProbe.swift").read_text()
)


def instrument(path, anchor, instrumentation):
    file = Path(path)
    text = file.read_text()
    assert text.count(anchor) == 1, path
    file.write_text(text.replace(anchor, anchor + instrumentation))


instrument(
    "Maccy/Observables/NavigationManager.swift",
    "    showGroup(group ?? item?.item.group)\n",
    '    #if DEBUG\n    if let item { HoverTimingProbe.record("state", item.title) }\n'
    '    if let group { HoverTimingProbe.record("folder-state", group.name) }\n    #endif\n',
)
instrument(
    "Maccy/Views/HoverSelectionModifier.swift",
    "      if hovering && !appState.editingText && !appState.navigator.isDragAndDropInProgress {\n",
    '        #if DEBUG\n        HoverTimingProbe.enter(id)\n        #endif\n',
)
instrument(
    "Maccy/Views/ListItemView.swift",
    "    .accessibilityValue(Text(displaySelectionIndex ?? \"\"))\n",
    '    #if DEBUG\n    .onChange(of: isSelected) { _, selected in\n'
    '      if selected { HoverTimingProbe.record("highlight", accessibilityLabel) }\n    }\n    #endif\n',
)
instrument(
    "Maccy/Views/SlideoutContentView.swift",
    "    .padding(.top, Popup.verticalPadding)\n",
    '    #if DEBUG\n    .onChange(of: item?.id) { _, _ in\n'
    '      if let item { HoverTimingProbe.record("sidebar", item.title) }\n    }\n    #endif\n',
)
instrument(
    "Maccy/Views/SlideoutContentView.swift",
    '    .accessibilityIdentifier("history-group-sidebar")\n',
    '    #if DEBUG\n    .onAppear { HoverTimingProbe.record("folder-sidebar", group.name) }\n    #endif\n',
)
instrument(
    "Maccy/Views/HistoryGroupMenu.swift",
    '    .accessibilityIdentifier("history-group-row")\n',
    '    #if DEBUG\n    .onChange(of: selected) { _, value in\n'
    '      if value { HoverTimingProbe.record("folder-highlight", group.name) }\n'
    '    }\n    #endif\n',
)
instrument(
    "Maccy/Views/HistoryGroupMenu.swift",
    "    .onMouseMove {\n",
    '      #if DEBUG\n      HoverTimingProbe.record("folder-enter", group.name)\n      #endif\n',
)

group_menu = Path("Maccy/Views/HistoryGroupMenu.swift")
source = group_menu.read_text()
anchor = "    .onHover { if !$0 { hoverPending = false } }\n"
assert source.count(anchor) == 1
group_menu.write_text(source.replace(
    anchor,
    '    .onHover {\n'
    '      #if DEBUG\n'
    '      HoverTimingProbe.record("folder-hover-edge", "\\(group.name)=\\($0)")\n'
    '      #endif\n'
    '      if !$0 { hoverPending = false }\n'
    '    }\n',
))

clipboard = Path("Maccy/Clipboard.swift")
source = clipboard.read_text()
assert source.count("private let pasteboard = NSPasteboard.general") == 1
clipboard.write_text(source.replace("private let pasteboard = NSPasteboard.general",
                                    'private let pasteboard = NSPasteboard(name: .init("org.maccy.GroupSidebarQA"))'))

tests = Path("MaccyUITests/MaccyUITests.swift")
timing = (here / "HoverTimingTests.swift").read_text().replace(
    "__HOVER_VARIANT__", os.environ["HOVER_VARIANT"]
)
tests.write_text((here / "Comparison.swift").read_text() + "\n" + timing)
plan = Path("Maccy.xctestplan")
options = json.loads(plan.read_text())
options["defaultOptions"].pop("testRepetitionMode", None)
plan.write_text(json.dumps(options))
