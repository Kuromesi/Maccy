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
        let position: PopupPosition = .center
        let width: CGFloat = 420
        let height: CGFloat = 430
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
        state.preview.slideoutWidth = 340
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
        try save("https://example.com/handbook", as: "团队开发手册", in: "工作链接")
        for index in 1...50 {
          try save("git log --oneline -\(index)", as: "查看最新提交 \(index)", in: "内容预览")
        }
        for index in 1...12 { _ = add("普通复制 \(index)") }
        _ = add("明天的会议提纲")
        HoverTimingProbe.install(items: Array(state.history.items))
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
    "        guard hovering, canSelect, NSApp.currentEvent?.type != .scrollWheel else { return }\n",
    '      #if DEBUG\n      HoverTimingProbe.enter(id)\n      #endif\n',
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
    '    #if DEBUG\n    .onChange(of: appState.navigator.leadHistoryItem?.id) { _, _ in\n'
    '      if let item = appState.navigator.leadHistoryItem { HoverTimingProbe.record("sidebar", item.title) }\n    }\n    #endif\n',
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
    "Maccy/Views/HoverSelectionModifier.swift",
    "          guard hovering, canSelect else { return }\n",
    '          if let folder { HoverTimingProbe.record("folder-enter", folder.name) }\n',
)
clipboard = Path("Maccy/Clipboard.swift")
source = clipboard.read_text()
assert source.count("private let pasteboard = NSPasteboard.general") == 1
clipboard.write_text(source.replace("private let pasteboard = NSPasteboard.general",
                                    'private let pasteboard = NSPasteboard(name: .init("org.maccy.GroupSidebarQA"))'))

tests = Path("MaccyUITests/MaccyUITests.swift")
tests.write_text(tests.read_text() + "\n" + (here / "HoverTimingTests.swift").read_text())
plan = Path("Maccy.xctestplan")
options = json.loads(plan.read_text())
options["defaultOptions"].pop("testRepetitionMode", None)
plan.write_text(json.dumps(options))
