from base64 import b64encode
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
    if CommandLine.arguments.contains("group-clipboard-qa") {
      Task { @MainActor in
        let state = AppState.shared
        Defaults[.ignoreEvents] = true
        Defaults[.pasteByDefault] = false
        Defaults[.pinTo] = .top
        Defaults[.showFooter] = !CommandLine.arguments.contains("group-only-fixture")
        Defaults[.popupPosition] = .center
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

        @MainActor func addImage(_ png: String, recognizedText: String) throws -> HistoryItemDecorator {
          let item = HistoryItem(contents: [
            HistoryItemContent(type: NSPasteboard.PasteboardType.png.rawValue, value: Data(base64Encoded: png)!)
          ])
          // The fixture controls whether the image already has OCR results.
          item.title = recognizedText
          try state.history.insertIntoStorage(item)
          return state.history.add(item)
        }

        if CommandLine.arguments.contains("ocr-fixture") {
          let unlabeledImage = try addImage("__BLANK_PNG__", recognizedText: "")
          let recognizedImage = try addImage("__INVOICE_PNG__", recognizedText: "Invoice 42")
          /* optional image grouping */
        } else if CommandLine.arguments.contains("group-only-fixture") ||
                    CommandLine.arguments.contains("group-only-with-footer-fixture") {
          let archived = try add("Only archived example")
          /* optional archived-only grouping */
        } else {
          _ = try add("Pinned example", pin: "k")
          for index in 1...18 { _ = try add("Earlier copy \(index)") }
          let command = try add("git status --short")
          /* optional command grouping */
          _ = try add("Second recent example")
          _ = try add("Latest recent example")
        }

        panel.open(height: 360, at: .center)
      }
    }
    #endif
"""
for image in ("blank", "invoice"):
    data = Path(__file__).with_name(f"{image}.png").read_bytes()
    fixture = fixture.replace(f"__{image.upper()}_PNG__", b64encode(data).decode("ascii"))

groups = {
    "image grouping": """try state.history.move(unlabeledImage, toGroupNamed: "Images")
          try state.history.move(recognizedImage, toGroupNamed: "Images")
          state.history.expand(nil)""",
    "archived-only grouping": """try state.history.move(archived, toGroupNamed: "Archive")
          state.history.expand(nil)""",
    "command grouping": """try state.history.move(command, toGroupNamed: "Commands")
          state.history.expand(nil)""",
}
original = {
    "image grouping": "_ = (unlabeledImage, recognizedImage)",
    "archived-only grouping": "_ = archived",
    "command grouping": "_ = command",
}
for marker, code in (groups if variant == "personal" else original).items():
    fixture = fixture.replace(f"/* optional {marker} */", code)
assert app.count(needle) == 1
delegate.write_text(app.replace(needle, "      ContentView()\n    }\n" + fixture.rstrip() +
                                "\n  }\n\n  func applicationShouldHandleReopen"))

clipboard = Path("Maccy/Clipboard.swift")
source = clipboard.read_text()
assert source.count("private let pasteboard = NSPasteboard.general") == 1
clipboard.write_text(source.replace("private let pasteboard = NSPasteboard.general",
                                    'private let pasteboard = NSPasteboard(name: .init("org.maccy.GroupClipboardQA68"))'))

tests = Path("MaccyUITests/MaccyUITests.swift")
test_source = Path(__file__).with_name("Comparison.swift").read_text()
variant_marker = "/* personal fixture */ false"
assert test_source.count(variant_marker) == 1
tests.write_text(test_source.replace(variant_marker, "true" if variant == "personal" else "false"))
plan = Path("Maccy.xctestplan")
options = json.loads(plan.read_text())
options["defaultOptions"].pop("testRepetitionMode", None)
plan.write_text(json.dumps(options))

if variant == "personal":
    toolbar = Path("Maccy/Views/ToolbarView.swift")
    source = "import AppKit\n" + toolbar.read_text()
    ocr_button = "        if selectedImageItem != nil {\n          ToolbarButton {\n"
    sheet = "    .sheet(item: $editingItem, onDismiss:"
    finish_editing = "  private func finishEditingPinnedItem() {"
    assert all(source.count(marker) == 1 for marker in (ocr_button, sheet, finish_editing))
    source = source.replace(ocr_button, ocr_button + '            traceClipboardQA("action", text: selectedImageText)\n')
    source = source.replace(sheet, r'''    .onChange(of: appState.navigator.leadSelection) { _, _ in
      traceClipboardQA("selection")
    }
    .onChange(of: appState.renamingItem?.id) { _, _ in
      traceClipboardQA("rename")
    }
''' + sheet)
    source = source.replace(finish_editing, r'''  private func traceClipboardQA(_ event: String, text: String? = nil) {
    guard CommandLine.arguments.contains("ocr-fixture") else { return }
    let trace = NSPasteboard(name: .init("org.maccy.GroupClipboardQA68.Trace"))
    let previous = trace.string(forType: .string) ?? ""
    let item = appState.navigator.selection.first
    let action = "\(event) point=\(NSEvent.mouseLocation) group=\(String(reflecting: appState.navigator.selectedGroup?.name))"
    let identity = "id=\(String(reflecting: item?.id)) instance=\(String(reflecting: item.map(ObjectIdentifier.init)))"
    let titles = "title=\(String(reflecting: item?.item.title)) alias=\(String(reflecting: item?.item.alias)) OCR=\(String(reflecting: text))"
    trace.clearContents()
    trace.setString(previous + "\(action) \(identity) \(titles)\n", forType: .string)
  }

''' + finish_editing)
    toolbar.write_text(source)

if variant == "upstream":
    project = Path("Maccy.xcodeproj/project.pbxproj")
    source = project.read_text()
    source = re.sub(r'DEVELOPMENT_TEAM = [^;]*;', 'DEVELOPMENT_TEAM = "";', source)
    source = re.sub(r'(?m)^([ \t]*)(CODE_SIGN_IDENTITY|"CODE_SIGN_IDENTITY\[sdk=macosx\*\]") = [^;]*;',
                    r'\1\2 = "-";', source)
    project.write_text(source.replace("CODE_SIGN_STYLE = Automatic;", "CODE_SIGN_STYLE = Manual;"))
