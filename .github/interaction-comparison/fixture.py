from pathlib import Path
import json
import re
import sys

variant = sys.argv[1]
delegate = Path("Maccy/AppDelegate.swift")
app = delegate.read_text()
needle = "      ContentView()\n    }\n  }\n\n  func applicationShouldHandleReopen"
fixture = r"""
    #if DEBUG
    if CommandLine.arguments.contains("interaction-comparison") {
      Task { @MainActor in
        let state = AppState.shared
        Defaults[.ignoreEvents] = true
        Defaults[.pasteByDefault] = false
        Defaults[.pinTo] = .top
        Defaults[.showFooter] = true
        Defaults[.windowSize] = NSSize(width: 365, height: 360)
        Defaults[.openPreviewAutomatically] = true
        Defaults[.previewDelay] = 300
        state.preview.contentWidth = 365
        state.preview.slideoutWidth = 260
        try await state.history.load()

        @MainActor func add(_ value: String, pin: String? = nil) throws -> HistoryItemDecorator {
          let item = HistoryItem(contents: [
            HistoryItemContent(type: NSPasteboard.PasteboardType.string.rawValue, value: Data(value.utf8))
          ])
          item.title = value
          item.pin = pin
          try state.history.insertIntoStorage(item)
          return state.history.add(item)
        }

        _ = try add("Pinned example", pin: "k")
        for index in 1...18 { _ = try add("Earlier copy \(index)") }
        let command = try add("git status --short")
        /* optional group setup */
        _ = try add("Second recent example")
        _ = try add("Latest recent example")
        panel.open(height: 360, at: .center)
      }
    }
    #endif
"""
group = '''try state.history.move(command, toGroupNamed: "Commands")
        state.history.expand(nil)''' if variant == "personal" else "_ = command"
assert app.count(needle) == 1
delegate.write_text(app.replace(needle, "      ContentView()\n    }\n" +
                                fixture.replace("/* optional group setup */", group).rstrip() +
                                "\n  }\n\n  func applicationShouldHandleReopen"))

clipboard = Path("Maccy/Clipboard.swift")
source = clipboard.read_text()
assert source.count("private let pasteboard = NSPasteboard.general") == 1
clipboard.write_text(source.replace("private let pasteboard = NSPasteboard.general",
                                    'private let pasteboard = NSPasteboard(name: .init("org.maccy.InteractionComparison"))'))

tests = Path("MaccyUITests/MaccyUITests.swift")
tests.write_text(Path(__file__).with_name("Comparison.swift").read_text())
plan = Path("Maccy.xctestplan")
options = json.loads(plan.read_text())
options["defaultOptions"].pop("testRepetitionMode", None)
plan.write_text(json.dumps(options))

if variant == "upstream":
    project = Path("Maccy.xcodeproj/project.pbxproj")
    source = project.read_text()
    source = re.sub(r'DEVELOPMENT_TEAM = [^;]*;', 'DEVELOPMENT_TEAM = "";', source)
    source = re.sub(r'(?m)^([ \t]*)(CODE_SIGN_IDENTITY|"CODE_SIGN_IDENTITY\[sdk=macosx\*\]") = [^;]*;',
                    r'\1\2 = "-";', source)
    project.write_text(source.replace("CODE_SIGN_STYLE = Automatic;", "CODE_SIGN_STYLE = Manual;"))
