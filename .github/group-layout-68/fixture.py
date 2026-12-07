import json
from pathlib import Path


fixtures = Path(__file__).parent
delegate = Path("Maccy/AppDelegate.swift")
source = delegate.read_text()
needle = "      ContentView()\n    }\n  }\n\n  func applicationShouldHandleReopen"
assert source.count(needle) == 1
delegate.write_text(
    source.replace(
        needle,
        "      ContentView()\n    }\n"
        "    #if DEBUG\n    openLayoutFixture()\n    #endif\n"
        "  }\n\n  func applicationShouldHandleReopen",
    )
    + "\n" + (fixtures / "LayoutFixture.swift").read_text()
)

clipboard = Path("Maccy/Clipboard.swift")
source = clipboard.read_text()
needle = "private let pasteboard = NSPasteboard.general"
assert source.count(needle) == 1
clipboard.write_text(
    source.replace(
        needle,
        'private let pasteboard = NSPasteboard(name: .init("org.maccy.GroupLayout68Tests"))',
    )
)

tests = Path("MaccyUITests/MaccyUITests.swift")
tests.write_text(tests.read_text() + "\n" + (fixtures / "GroupLayout68Tests.swift").read_text())
plan = Path("Maccy.xctestplan")
options = json.loads(plan.read_text())
options["defaultOptions"].pop("testRepetitionMode", None)
plan.write_text(json.dumps(options))
