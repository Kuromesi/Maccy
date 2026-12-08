import json
from pathlib import Path

fixture = Path(__file__).parent
delegate = Path("Maccy/AppDelegate.swift")
source = delegate.read_text()
anchor = "      ContentView()\n    }\n  }\n\n  func applicationShouldHandleReopen"
assert source.count(anchor) == 1
delegate.write_text(
    source.replace(
        anchor,
        "      ContentView()\n    }\n"
        "    #if DEBUG\n    openMetadataFixture()\n    #endif\n"
        "  }\n\n  func applicationShouldHandleReopen"
    )
    + "\n" + (fixture / "MetadataFixture.swift").read_text()
)

clipboard = Path("Maccy/Clipboard.swift")
source = clipboard.read_text()
anchor = "private let pasteboard = NSPasteboard.general"
assert source.count(anchor) == 1
clipboard.write_text(source.replace(
    anchor, 'private let pasteboard = NSPasteboard(name: .init("org.maccy.GroupPreviewMetadataQA"))'
))

tests = Path("MaccyUITests/MaccyUITests.swift")
tests.write_text((fixture / "MetadataTests.swift").read_text())
plan = Path("Maccy.xctestplan")
settings = json.loads(plan.read_text())
settings["defaultOptions"].pop("testRepetitionMode", None)
plan.write_text(json.dumps(settings))
