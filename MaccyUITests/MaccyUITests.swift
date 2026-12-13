import ApplicationServices
import Carbon
import XCTest

// swiftlint:disable file_length
// swiftlint:disable type_body_length
@MainActor
private struct HistoryItemQuery {
  let query: XCUIElementQuery

  var allElementsBoundByIndex: [XCUIElement] {
    query.allElementsBoundByIndex
  }

  subscript(title: String) -> XCUIElement {
    query.matching(
      NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")
    ).firstMatch
  }
}

@MainActor
class MaccyUITests: XCTestCase {
  let app = XCUIApplication()
  let pasteboard = NSPasteboard.general

  let copy1 = UUID().uuidString
  let copy2 = UUID().uuidString
  let copy3 = UUID().uuidString

  // https://hetima.github.io/fucking_nsimage_syntax
  let image1 = NSImage(named: "NSAddTemplate")!
  let image2 = NSImage(named: "NSBluetoothTemplate")!

  let file1 = URL.applicationSupportDirectory.appendingPathComponent("file1.txt")
  let file2 = URL.applicationSupportDirectory.appendingPathComponent("file2.txt")

  let rtf1 = NSAttributedString(string: "foo").rtf(
    from: NSRange(0...2),
    documentAttributes: [:]
  )
  let rtf2 = NSAttributedString(string: "bar").rtf(
    from: NSRange(0...2),
    documentAttributes: [:]
  )

  let html1 = "<a href='#'>foo</a>".data(using: .utf8)
  let html2 = "<a href='#'>bar</a>".data(using: .utf8)

  private var items: HistoryItemQuery {
    HistoryItemQuery(
      query: app.descendants(matching: .any).matching(identifier: "copy-history-item")
    )
  }

  var itemTitles: [String] {
    items.allElementsBoundByIndex
      .sorted(by: { $0.frame.origin.y < $1.frame.origin.y })
      .compactMap { $0.label.components(separatedBy: ", ").first }
  }

  override func setUp() async throws {
    try await super.setUp()

    try? "Hello world".write(to: file1, atomically: true, encoding: .utf8)
    try? "Hello world".write(to: file2, atomically: true, encoding: .utf8)

    app.launchArguments.append("enable-testing")
    setKeyboardShortcut("popup", keyCode: kVK_ANSI_C, modifiers: cmdKey | shiftKey)
    setKeyboardShortcut("pin", keyCode: kVK_ANSI_P, modifiers: optionKey)
    setKeyboardShortcut("delete", keyCode: kVK_Delete, modifiers: optionKey)
    setKeyboardShortcut("togglePreview", keyCode: kVK_Space, modifiers: controlKey)
    app.launch()

    copyToClipboard(copy2)
    copyToClipboard(copy1)
  }

  override func tearDown() async throws {
    try await super.tearDown()

    app.terminate()
  }

  func testPopupWithHotkey() throws {
    popUpWithHotkey()
    assertExists(items[copy1])
    assertExists(items[copy2])
  }

  func testCloseWithHotkey() throws {
    popUpWithMouse()
    assertExists(items[copy1])
    simulatePopupHotkey()
    assertNotExists(items[copy1])
  }

  func testPopupWithMenubar() {
    popUpWithMouse()
    assertExists(items[copy1])
    assertExists(items[copy2])
  }

  func testNewCopyIsAdded() {
    popUpWithMouse()
    let copy3 = UUID().uuidString
    copyToClipboard(copy3)
    assertExists(items[copy3])
    app.typeKey(.escape, modifierFlags: [])
    popUpWithMouse()
    assertExists(items[copy2])
  }

  func testSearch() {
    popUpWithMouse()
    search(copy2)
    assertSearchFieldValue(copy2)
    assertExists(app.staticTexts[copy2])
    assertNotExists(items[copy1])
  }

  func testSearchFiles() {
    copyToClipboard(file2)
    copyToClipboard(file1)
    popUpWithMouse()
    search(file2.lastPathComponent)
    assertExists(items[file2.absoluteString.removingPercentEncoding!])
    assertNotExists(items[file1.absoluteString.removingPercentEncoding!])
  }

  // NSArgumentDomain needs a JSON string for the size and a plist Boolean for Defaults.
  // A plain "NO" is a string and lets auto-preview move the header during a click.
  private let compactWindowArguments = [
    "-windowSize", #""[450,344]""#,
    "-openPreviewAutomatically", #"<plist version="1.0"><false/></plist>"#
  ]

  func testIndependentGroupScrolling() async throws {
    continueAfterFailure = false
    app.launchArguments += compactWindowArguments
    app.launch()
    for number in 1...9 { copyToClipboard("Recent \(number)") }
    let running = try XCTUnwrap(NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.kuromesi.MaccyPersonal"
    ).first)
    let url = try XCTUnwrap(running.bundleURL)
    _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
    let create = app.buttons["history-create-group"].firstMatch
    XCTAssertTrue(create.waitForExistence(timeout: 5))
    let name = app.textFields["history-group-name"].firstMatch
    for group in ["Alpha", "Beta", "Delta", "Omega"] {
      create.click()
      XCTAssertTrue(name.waitForExistence(timeout: 3))
      name.typeText(group)
      app.buttons["history-group-save"].firstMatch.click()
      XCTAssertTrue(name.waitForNonExistence(timeout: 3))
    }

    let folders = app.scrollViews["history-groups-scroll-view"].firstMatch
    let recents = app.scrollViews["history-scroll-view"].firstMatch
    XCTAssertTrue(folders.waitForExistence(timeout: 3), app.debugDescription)
    XCTAssertEqual(app.dialogs.firstMatch.frame.height, 344, accuracy: 1)
    XCTAssertLessThan(folders.frame.height, recents.frame.height)
    XCTAssertLessThanOrEqual(folders.frame.maxY, recents.frame.minY)
    let first = folders.buttons["Alpha"].firstMatch
    let last = folders.buttons["Omega"].firstMatch
    let newest = items["Recent 9"]
    XCTAssertTrue(last.wait(for: \.isHittable, toEqual: true, timeout: 3), app.debugDescription)
    let recentY = newest.frame.midY
    app.typeKey(.upArrow, modifierFlags: .command)
    XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 3), app.debugDescription)
    XCTAssertEqual(first.frame.minY, folders.frame.minY, accuracy: 1)
    XCTAssertEqual(newest.frame.midY, recentY, accuracy: 1)
    // XCUI can emit the first wheel tick while still moving across the other pane.
    hover(folders)
    scrollIntoViewIfNeeded(last, in: folders)
    XCTAssertTrue(last.wait(for: \.isHittable, toEqual: true, timeout: 3), app.debugDescription)
    XCTAssertEqual(last.frame.maxY, folders.frame.maxY, accuracy: 1)
    XCTAssertEqual(newest.frame.midY, recentY, accuracy: 1)
    let folderY = last.frame.midY
    hover(recents)
    scrollIntoViewIfNeeded(items["Recent 1"], in: recents)
    XCTAssertTrue(items["Recent 1"].wait(for: \.isHittable, toEqual: true, timeout: 3), app.debugDescription)
    XCTAssertEqual(last.frame.midY, folderY, accuracy: 1)
    try assertSelectionUnderPointer(in: recents)

    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(folders.waitForNonExistence(timeout: 3))
    _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
    XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 3), app.debugDescription)
    XCTAssertTrue(newest.wait(for: \.isHittable, toEqual: true, timeout: 3), app.debugDescription)
    XCTAssertEqual(first.frame.minY, folders.frame.minY, accuracy: 1)
    XCTAssertEqual(newest.frame.minY, recents.frame.minY, accuracy: 1)
    app.typeKey(.upArrow, modifierFlags: [])
    XCTAssertTrue(last.wait(for: \.isSelected, toEqual: true, timeout: 3), app.debugDescription)
    app.typeKey(.downArrow, modifierFlags: [])
    XCTAssertTrue(newest.wait(for: \.isSelected, toEqual: true, timeout: 3), app.debugDescription)
    search("Recent 8")
    XCTAssertTrue(folders.waitForNonExistence(timeout: 3))
    app.typeKey("1", modifierFlags: [.command])
    assertPasteboardStringEquals("Recent 8")
  }

  func testStationaryWheelKeepsKeyboardSelection() async throws {
    continueAfterFailure = false
    // Opening the preview can shift the whole panel. XCUI would then move the mouse to follow the row.
    app.launchArguments += ["-openPreviewAutomatically", #"<plist version="1.0"><false/></plist>"#]
    app.launch()
    copyToClipboard(copy2)
    copyToClipboard(copy1)
    let running = try XCTUnwrap(NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.kuromesi.MaccyPersonal"
    ).first)
    _ = try await NSWorkspace.shared.openApplication(at: try XCTUnwrap(running.bundleURL), configuration: .init())
    let first = items[copy1]
    let second = items[copy2]
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    hover(first)
    app.typeKey(.downArrow, modifierFlags: [])
    XCTAssertTrue(second.wait(for: \.isSelected, toEqual: true, timeout: 2))
    let origin = first.frame.origin
    let pointer = NSEvent.mouseLocation
    first.scroll(byDeltaX: 0, deltaY: 3)
    XCTAssertEqual(first.frame.minY, origin.y, accuracy: 1)
    XCTAssertEqual(NSEvent.mouseLocation, pointer)
    XCTAssertTrue(second.isSelected, app.debugDescription)
    app.typeKey(.return, modifierFlags: [])
    assertPasteboardStringEquals(copy2)
  }

  func testCompactImagesAndPins() async throws {
    continueAfterFailure = false
    app.launchArguments += [
      "-windowSize", #""[340,300]""#,
      "-imageMaxHeight", #"<plist version="1.0"><integer>180</integer></plist>"#,
      "-openPreviewAutomatically", #"<plist version="1.0"><false/></plist>"#
    ]
    app.launch()
    for number in 1...3 {
      let image = NSImage(size: NSSize(width: 210 + number, height: 200), flipped: false) { rect in
        NSColor.systemTeal.setFill()
        rect.fill()
        return true
      }
      copyToClipboard(image)
    }
    copyToClipboard("Keep this visible")
    let running = try XCTUnwrap(NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.kuromesi.MaccyPersonal"
    ).first)
    _ = try await NSWorkspace.shared.openApplication(at: try XCTUnwrap(running.bundleURL), configuration: .init())
    let recents = app.scrollViews["history-scroll-view"].firstMatch
    let pins = app.scrollViews["history-pins-scroll-view"].firstMatch
    XCTAssertTrue(recents.waitForExistence(timeout: 4))
    for _ in 1...3 {
      app.typeKey(.upArrow, modifierFlags: .command)
      let text = items["Keep this visible"]
      scrollIntoViewIfNeeded(text, in: recents)
      hover(text)
      XCTAssertTrue(text.wait(for: \.isSelected, toEqual: true, timeout: 2))
      app.typeKey(.downArrow, modifierFlags: [])
      let selected = recents.buttons.matching(NSPredicate(format: "selected == true")).firstMatch
      XCTAssertTrue(selected.waitForExistence(timeout: 3))
      XCTAssertLessThanOrEqual(selected.frame.height, recents.frame.height + 1)
      app.typeKey("p", modifierFlags: .option)
      XCTAssertTrue(pins.waitForExistence(timeout: 3))
      XCTAssertTrue(selected.waitForNonExistence(timeout: 3))
    }
    XCTAssertLessThanOrEqual(app.dialogs.firstMatch.frame.height, 301)
    XCTAssertGreaterThanOrEqual(recents.frame.height, 24)
    XCTAssertLessThanOrEqual(pins.frame.maxY, recents.frame.minY)
    app.typeKey(.upArrow, modifierFlags: .command)
    let first = pins.buttons.matching(NSPredicate(format: "selected == true")).firstMatch
    XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 3))
    XCTAssertLessThanOrEqual(first.frame.height, pins.frame.height + 1)
  }

  func testRecentScrollSelection() async throws {
    continueAfterFailure = false
    app.launchArguments += compactWindowArguments
    app.launch()
    for number in 1...12 { copyToClipboard("Entry \(number)") }
    let running = try XCTUnwrap(NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.kuromesi.MaccyPersonal"
    ).first)
    _ = try await NSWorkspace.shared.openApplication(at: try XCTUnwrap(running.bundleURL), configuration: .init())
    let recents = app.scrollViews["history-scroll-view"].firstMatch
    XCTAssertTrue(recents.waitForExistence(timeout: 5))
    app.buttons.matching(NSPredicate(format: "identifier IN %@", ["sidebar.left", "sidebar.right"])).firstMatch.click()
    XCTAssertTrue(app.descendants(matching: .any)["history-item-metadata"].firstMatch.waitForExistence(timeout: 3))
    hover(recents)
    recents.scroll(byDeltaX: 0, deltaY: -recents.frame.height)
    try assertSelectionUnderPointer(in: recents)
    scrollIntoViewIfNeeded(items["Entry 1"], in: recents)
    try assertSelectionUnderPointer(in: recents)
    recents.scroll(byDeltaX: 0, deltaY: recents.frame.height)
    try assertSelectionUnderPointer(in: recents)
    scrollIntoViewIfNeeded(items["Entry 12"], in: recents)
    let selection = try assertSelectionUnderPointer(in: recents)
    let value = try XCTUnwrap(selection.label.components(separatedBy: ", ").first)
    app.typeKey(.return, modifierFlags: [])
    assertPasteboardStringEquals(value)
  }

  func testGroupMemberScrollSelection() async throws {
    continueAfterFailure = false
    app.launchArguments += compactWindowArguments
    app.launch()
    for number in 1...7 { copyToClipboard("Side \(number)") }
    let running = try XCTUnwrap(NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.kuromesi.MaccyPersonal"
    ).first)
    _ = try await NSWorkspace.shared.openApplication(at: try XCTUnwrap(running.bundleURL), configuration: .init())
    let folder = app.buttons["history-group-row"].firstMatch
    let members = app.scrollViews["history-group-members"].firstMatch
    for number in (1...7).reversed() {
      let row = items["Side \(number)"]
      XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 5), app.debugDescription)
      row.rightClick()
      app.menuItems["Move to Group"].firstMatch.hover()
      if number == 7 {
        app.menuItems["Move to New Group…"].firstMatch.click()
        let name = app.textFields["history-group-name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.typeText("Commands")
        app.buttons["history-group-icon"].firstMatch.click()
        let mint = app.buttons["group-tint-70d092"].firstMatch
        XCTAssertTrue(mint.waitForExistence(timeout: 3))
        mint.click()
        let close = app.buttons["group-icon-close"].firstMatch
        close.click()
        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
        app.buttons["history-group-save"].firstMatch.click()
      } else {
        let destination = app.menuItems["Commands"].firstMatch
        if number == 6 {
          XCTAssertTrue(destination.waitForExistence(timeout: 3))
          let screenshot = XCTAttachment(screenshot: destination.screenshot())
          screenshot.name = "Group menu icon"
          screenshot.lifetime = .keepAlways
          add(screenshot)
        }
        destination.click()
      }
      XCTAssertTrue(members.waitForExistence(timeout: 3), app.debugDescription)
    }
    hover(folder)
    hover(members)
    members.scroll(byDeltaX: 0, deltaY: members.frame.height)
    let first = try assertSelectionUnderPointer(in: members).label
    members.scroll(byDeltaX: 0, deltaY: -members.frame.height)
    let selection = try assertSelectionUnderPointer(in: members)
    XCTAssertNotEqual(selection.label, first)
    let actions = app.menuButtons["history-member-actions"].firstMatch
    XCTAssertTrue(actions.waitForExistence(timeout: 3))
    XCTAssertEqual(actions.frame.midY, selection.frame.midY, accuracy: 1)
    let screenshot = XCTAttachment(screenshot: app.dialogs.firstMatch.screenshot())
    screenshot.name = "Group scroll selection"
    screenshot.lifetime = .keepAlways
    add(screenshot)
    let value = try XCTUnwrap(selection.label.components(separatedBy: ", ").first)
    app.typeKey(.return, modifierFlags: [])
    assertPasteboardStringEquals(value)
  }

  @discardableResult
  private func assertSelectionUnderPointer(in list: XCUIElement) throws -> XCUIElement {
    let position = NSEvent.mouseLocation
    let screen = try XCTUnwrap(NSScreen.screens.first)
    let point = CGPoint(x: position.x, y: screen.frame.maxY - position.y)
    XCTAssertTrue(list.frame.contains(point), "Pointer \(point) outside \(list.frame)")
    let row = try XCTUnwrap(items.allElementsBoundByIndex.first { $0.frame.contains(point) })
    XCTAssertTrue(row.wait(for: \.isSelected, toEqual: true, timeout: 2), app.debugDescription)
    return row
  }

  func testCustomGroupIcon() async throws {
    continueAfterFailure = false
    let running = try XCTUnwrap(NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.kuromesi.MaccyPersonal"
    ).first)
    let url = try XCTUnwrap(running.bundleURL)
    _ = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
    let create = app.buttons["history-create-group"].firstMatch
    XCTAssertTrue(create.waitForExistence(timeout: 6))
    create.click()
    let name = app.textFields["history-group-name"].firstMatch
    XCTAssertTrue(name.waitForExistence(timeout: 3))
    name.typeText("Commands")
    app.buttons["history-group-icon"].firstMatch.click()
    let mint = app.buttons["group-tint-70d092"].firstMatch
    XCTAssertTrue(mint.waitForExistence(timeout: 3), app.debugDescription)
    mint.click()
    XCTAssertTrue(mint.isSelected)
    let close = app.buttons["group-icon-close"].firstMatch
    close.click()
    XCTAssertTrue(close.waitForNonExistence(timeout: 3))
    app.buttons["history-group-save"].firstMatch.click()
    let folder = app.buttons["history-group-row"].firstMatch
    XCTAssertTrue(folder.waitForExistence(timeout: 4), app.debugDescription)
    let rowIcon = app.buttons["history-group-icon-edit"].firstMatch
    rowIcon.click()
    XCTAssertTrue(mint.waitForExistence(timeout: 3))
    XCTAssertTrue(mint.isSelected)
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(close.waitForNonExistence(timeout: 3), app.debugDescription)
    hover(folder)
    let headerIcon = app.buttons["history-group-preview-icon-edit"].firstMatch
    XCTAssertTrue(headerIcon.waitForExistence(timeout: 3), app.debugDescription)
    headerIcon.click()
    XCTAssertTrue(mint.waitForExistence(timeout: 3))
    let anchor = close.frame.origin
    let picker = app.descendants(matching: .any)["group-icon-picker"].firstMatch
    func capture(_ name: String) {
      let attachment = XCTAttachment(screenshot: picker.screenshot())
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }
    capture("Folder icons")
    let symbol = app.buttons["Symbol"].firstMatch
    let emoji = app.buttons["Emoji"].firstMatch
    symbol.click()
    XCTAssertTrue(symbol.isSelected)
    XCTAssertFalse(emoji.isSelected)
    let blue = app.buttons["group-tint-1189fa"].firstMatch
    blue.click()
    XCTAssertTrue(blue.isSelected)
    XCTAssertFalse(app.buttons["group-icon-circle.fill"].firstMatch.isSelected)
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(close.waitForNonExistence(timeout: 3))
    // The swatch can be directly over Quit. Closing the picker must not select it.
    XCTAssertTrue(folder.isSelected, app.debugDescription)
    XCTAssertTrue(headerIcon.exists, app.debugDescription)
    headerIcon.click()
    XCTAssertTrue(mint.waitForExistence(timeout: 3))
    XCTAssertTrue(mint.isSelected)
    symbol.click()
    blue.click()
    app.buttons["group-icon-terminal.fill"].firstMatch.click()
    XCTAssertTrue(blue.isSelected)
    mint.click()
    XCTAssertTrue(app.buttons["group-icon-terminal.fill"].firstMatch.isSelected)
    XCTAssertEqual(close.frame.minY, anchor.y, accuracy: 1)
    XCTAssertTrue(mint.isSelected)
    capture("Symbol colors")
    emoji.click()
    XCTAssertTrue(emoji.isSelected)
    XCTAssertFalse(symbol.isSelected)
    let bulb = app.buttons["group-emoji-💡"].firstMatch
    bulb.click()
    XCTAssertEqual(close.frame.minY, anchor.y, accuracy: 1)
    XCTAssertTrue(bulb.isSelected)
    capture("Emoji grid")
    symbol.click()
    blue.click()
    XCTAssertFalse(app.buttons["group-icon-circle.fill"].firstMatch.isSelected)
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(close.waitForNonExistence(timeout: 3), app.debugDescription)
    XCTAssertTrue(folder.isSelected, app.debugDescription)
    XCTAssertTrue(headerIcon.exists, app.debugDescription)
    folder.rightClick()
    app.menuItems["Change Icon…"].firstMatch.click()
    XCTAssertTrue(bulb.waitForExistence(timeout: 3))
    XCTAssertTrue(bulb.isSelected)
    let reset = app.descendants(matching: .any)["group-icon-reset"].firstMatch
    reset.click()
    XCTAssertTrue(mint.waitForExistence(timeout: 3))
    XCTAssertFalse(mint.isSelected)
    XCTAssertFalse(reset.isEnabled)
    close.click()
    XCTAssertTrue(close.waitForNonExistence(timeout: 3))
    XCTAssertTrue(folder.exists)
  }

  func testSidebarGroupAndRename() async throws {
    continueAfterFailure = false
    let runningApp = try XCTUnwrap(NSRunningApplication.runningApplications(
      withBundleIdentifier: "com.kuromesi.MaccyPersonal"
    ).first)
    let appURL = try XCTUnwrap(runningApp.bundleURL)
    _ = try await NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
    let entry = items[copy2]
    XCTAssertTrue(entry.waitForExistence(timeout: 5), app.debugDescription)
    entry.rightClick()
    let move = app.menuItems["Move to Group"].firstMatch
    XCTAssertTrue(move.waitForExistence(timeout: 3), app.debugDescription)
    move.hover()
    app.menuItems["Move to New Group…"].firstMatch.click()
    let name = app.textFields["history-group-name"]
    assertExists(name)
    name.typeText("Work")
    app.buttons["history-group-save"].click()

    let folder = app.buttons.matching(identifier: "history-group-row").firstMatch
    assertExists(folder)
    assertNotExists(app.buttons["history-group-section"])
    hover(items[copy1])
    let recentFrame = items[copy1].frame
    hover(folder)
    assertExists(entry)
    XCTAssertTrue(entry.frame.maxX <= folder.frame.minX || entry.frame.minX >= folder.frame.maxX)
    XCTAssertEqual(items[copy1].frame.minY, recentFrame.minY, accuracy: 1)
    hover(entry)
    let sidebar = app.descendants(matching: .any)["history-group-sidebar"]
    assertExists(sidebar.descendants(matching: .any)["history-item-metadata"])
    let actions = app.menuButtons["history-member-actions"].firstMatch
    XCTAssertTrue(actions.waitForExistence(timeout: 3), app.debugDescription)
    actions.click()
    app.menuItems["Rename…"].firstMatch.click()
    let title = app.textFields["history-item-title"]
    assertExists(title)
    XCTAssertEqual(title.value as? String, copy2)
    title.typeKey("a", modifierFlags: .command)
    title.typeText("Saved command")
    XCTAssertEqual(title.value as? String, "Saved command")
    title.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(title.waitForNonExistence(timeout: 4), app.debugDescription)
    // The menu and sheet can leave the pointer over the footer on a small display.
    hover(folder)
    let renamed = items["Saved command"]
    XCTAssertTrue(renamed.waitForExistence(timeout: 4), app.debugDescription)

    renamed.rightClick()
    app.menuItems["Rename…"].firstMatch.click()
    title.typeKey("a", modifierFlags: .command)
    title.typeText("Discard me")
    title.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(title.waitForNonExistence(timeout: 4), app.debugDescription)
    hover(folder)
    assertExists(renamed)
    hover(renamed)
    let sidebarOnLeft = renamed.frame.midX < folder.frame.midX
    app.typeKey(sidebarOnLeft ? .rightArrow : .leftArrow, modifierFlags: [])
    assertExists(renamed)
    app.typeKey(sidebarOnLeft ? .leftArrow : .rightArrow, modifierFlags: [])
    assertExists(renamed)

    search(String(copy2.prefix(8)))
    assertExists(renamed)
    assertNotExists(items[copy1])
    app.typeKey("1", modifierFlags: [.command])
    assertPasteboardStringEquals(copy2)
  }

  func testCopyWithClick() {
    popUpWithMouse()
    scrollIntoViewIfNeeded(items[copy2].firstMatch)
    items[copy2].firstMatch.click()
    assertPasteboardStringEquals(copy2)
  }

  func testCopyWithEnter() {
    popUpWithMouse()
    scrollIntoViewIfNeeded(items[copy2].firstMatch)
    hover(items[copy2].firstMatch)
    app.typeKey(.enter, modifierFlags: [])
    assertPasteboardStringEquals(copy2)
  }

  func testCopyWithCommandShortcut() {
    popUpWithMouse()
    app.typeKey("2", modifierFlags: [.command])
    assertPasteboardStringEquals(copy2)
  }

  func testSearchAndCopyWithCommandShortcut() {
    popUpWithMouse()
    search(copy2)
    app.typeKey("1", modifierFlags: [.command])
    assertPasteboardStringEquals(copy2)
  }

  func testCopyImage() {
    copyToClipboard(image2)
    copyToClipboard(image1)
    popUpWithMouse()
    let allItems = items.allElementsBoundByIndex
    guard allItems.count > 1 else {
      XCTFail("Expected at least 2 history items, found \(allItems.count)")
      return
    }
    scrollIntoViewIfNeeded(allItems[1])
    hoverAndClick(allItems[1])
    assertPasteboardDataCountEquals(image2.tiffRepresentation!.count, forType: .tiff)
  }

  func testOCRRecognizesTextInImage() {
    copyToClipboard(textImage("Lighthouse"))
    popUpWithMouse()
    assertImageFound(bySearching: "lighthouse")
  }

  func testOCRCopiesRecognizedTextFromSidePanel() {
    copyToClipboard(textImage("Lighthouse"))
    popUpWithMouse()

    let imageItem = items.query.matching(NSPredicate(format: "label BEGINSWITH %@", "Image, ")).firstMatch
    assertExists(imageItem)
    hover(imageItem)

    let copyTextButton = app.buttons["Copy extracted text."].firstMatch
    XCTAssertTrue(copyTextButton.waitForExistence(timeout: 3), "Side panel has no copy extracted text button")
    expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: copyTextButton)
    waitForExpectations(timeout: 15)
    copyTextButton.click()

    assertExists(items["Lighthouse"])
    XCTAssertEqual(itemTitles.first, "Lighthouse")
    assertPasteboardStringEquals("Lighthouse")
  }

  func testCopyFile() {
    copyToClipboard(file2)
    copyToClipboard(file1)
    popUpWithMouse()

    XCTAssertEqual(Array(itemTitles.prefix(2)), [
      file1.absoluteString.removingPercentEncoding!,
      file2.absoluteString.removingPercentEncoding!
    ])
    scrollIntoViewIfNeeded(items[file2.absoluteString.removingPercentEncoding!].firstMatch)
    hoverAndClick(items[file2.absoluteString.removingPercentEncoding!].firstMatch)
    assertPasteboardStringEquals(file2.absoluteString, forType: .fileURL)
  }

  func testCopyRTF() {
    copyToClipboard(rtf2, .rtf)
    popUpWithHotkey()
    closePopupByClickingOutside()
    copyToClipboard(rtf1, .rtf)
    popUpWithHotkey()
    XCTAssertEqual(Array(itemTitles.prefix(2)), ["foo", "bar"])
    scrollIntoViewIfNeeded(items["bar"].firstMatch)
    hoverAndClick(items["bar"].firstMatch)
    XCTAssertEqual(pasteboard.data(forType: .rtf), rtf2)
  }

  func testCopyHTML() {
    copyToClipboard(html2, .html)
    copyToClipboard(html1, .html)
    popUpWithMouse()
    XCTAssertEqual(Array(itemTitles.prefix(2)), ["foo", "bar"])
    scrollIntoViewIfNeeded(items["bar"].firstMatch)
    hoverAndClick(items["bar"].firstMatch)
    assertPasteboardDataEquals(html2, forType: .html)
  }

  func testDownArrow() {
    popUpWithMouse()
    app.typeKey(.downArrow, modifierFlags: [])
    app.typeKey(.enter, modifierFlags: [])
    assertPasteboardStringEquals(copy2)
  }

  func testUpArrow() {
    popUpWithMouse()
    app.typeKey(.downArrow, modifierFlags: [])
    app.typeKey(.upArrow, modifierFlags: [])
    app.typeKey(.enter, modifierFlags: [])
    assertPasteboardStringEquals(copy1)
  }

  func testControlJ() {
    popUpWithMouse()
    app.typeKey("j", modifierFlags: [.control])
    app.typeKey(.enter, modifierFlags: [])
    assertPasteboardStringEquals(copy2)
  }

  func testControlK() {
    popUpWithMouse()
    app.typeKey("j", modifierFlags: [.control])
    app.typeKey("k", modifierFlags: [.control])
    app.typeKey(.enter, modifierFlags: [])
    assertPasteboardStringEquals(copy1)
  }

  func testDeleteEntry() {
    popUpWithMouse()
    app.typeKey(.delete, modifierFlags: [.option])
    assertNotExists(items[copy1])

    app.typeKey(.escape, modifierFlags: [])
    popUpWithMouse()
    assertNotExists(items[copy1])
  }

  func testDeleteEntryDuringSearch() {
    popUpWithMouse()
    search(copy2)
    app.typeKey(.delete, modifierFlags: [.option])
    assertNotExists(items[copy2])

    app.typeKey(.escape, modifierFlags: [])
    popUpWithMouse()
    assertNotExists(items[copy2])
  }

  func testClear() {
    popUpWithMouse()
    scrollIntoViewIfNeeded(items[copy2].firstMatch)
    pin(copy2)
    hoverAndClick(app.buttons["Clear"].firstMatch)
    confirmClear()
    popUpWithMouse()
    assertNotExists(items[copy1])
    assertExists(items[copy2])
  }

  func testClearDuringSearch() {
    popUpWithMouse()
    search(copy2)
    hoverAndClick(app.buttons["Clear"].firstMatch)
    confirmClear()
    popUpWithMouse()
    assertNotExists(items[copy1])
    assertNotExists(items[copy2])
  }

  func testClearAll() {
    popUpWithMouse()
    scrollIntoViewIfNeeded(items[copy2].firstMatch)
    pin(copy2)
    XCUIElement.perform(withKeyModifiers: [.shift]) {
      hoverAndClick(app.buttons["Clear all"].firstMatch)
    }
    confirmClear()
    popUpWithMouse()
    assertNotExists(items[copy1])
    assertNotExists(items[copy2])
  }

  func testPin() {
    popUpWithMouse()
    scrollIntoViewIfNeeded(items[copy2].firstMatch)
    pin(copy2)
    XCTAssertEqual(Array(itemTitles.prefix(2)), [copy2, copy1])

    app.typeKey(.escape, modifierFlags: [])
    popUpWithMouse()
    XCTAssertEqual(Array(itemTitles.prefix(2)), [copy2, copy1])
  }

  func testPinDuringSearch() {
    popUpWithMouse()
    search(copy2)
    scrollIntoViewIfNeeded(items[copy2].firstMatch)
    pin(copy2)
    assertSearchFieldValue("")
    XCTAssertEqual(Array(itemTitles.prefix(2)), [copy2, copy1])
  }

  func testUnpin() {
    popUpWithMouse()
    scrollIntoViewIfNeeded(items[copy2].firstMatch)
    pin(copy2)
    pin(copy2)
    XCTAssertEqual(Array(itemTitles.prefix(2)), [copy1, copy2])
  }

  func testReorderPinsByDragging() {
    popUpWithMouse()
    pin(copy1)
    pin(copy2)
    XCTAssertEqual(Array(itemTitles.prefix(2)), [copy1, copy2])

    drag(items[copy2].firstMatch, before: items[copy1].firstMatch)
    XCTAssertEqual(Array(itemTitles.prefix(2)), [copy2, copy1])

    app.typeKey(.escape, modifierFlags: [])
    popUpWithMouse()
    XCTAssertEqual(Array(itemTitles.prefix(2)), [copy2, copy1])
  }

  func testRemoveLastWordFromSearchWithControlW() {
    popUpWithMouse()
    search("foo bar")
    app.typeKey("w", modifierFlags: [.control])
    assertSearchFieldValue("foo ")
  }

  func testPasteToSearch() {
    popUpWithMouse()
    app.typeKey("v", modifierFlags: [.command])
    waitForSearch()
    assertSearchFieldValue(copy1)
    assertExists(items[copy1])
    assertNotExists(items[copy2])
  }

  func testDisablesOnOptionClickingMenubarIcon() {
    XCUIElement.perform(withKeyModifiers: .option) {
      clickStatusItem()
    }

    let copy3 = UUID().uuidString
    let copy4 = UUID().uuidString
    copyToClipboard(copy3)
    copyToClipboard(copy4)

    popUpWithMouse()
    assertNotExists(items[copy3])
    assertNotExists(items[copy4])

    app.typeKey(.escape, modifierFlags: [])
    XCUIElement.perform(withKeyModifiers: .option) {
      clickStatusItem()
    }
  }

  func testDisablesOnlyForNextCopyOnOptionShiftClickingMenubarIcon() {
    XCUIElement.perform(withKeyModifiers: [.option, .shift]) {
      clickStatusItem()
    }

    let copy3 = UUID().uuidString
    let copy4 = UUID().uuidString
    copyToClipboard(copy3)
    copyToClipboard(copy4)

    popUpWithMouse()
    assertNotExists(items[copy3])
    assertExists(items[copy4])
  }

  func testCreatesNewCopyOnEnterWhenSearchResultsAreEmpty() {
    popUpWithMouse()
    search("foo bar")
    app.typeKey(.return, modifierFlags: [])
    XCTAssertEqual(pasteboard.string(forType: .string), "foo bar")
    assertExists(items["foo bar"])
  }

  func testOpenAndClose() throws {
    // Simulate the popup hotkey press (Cmd + Shift + C).
    let cDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true)!
    cDown.flags = [.maskCommand, .maskShift]
    cDown.post(tap: .cghidEventTap)

    waitUntilPoppedUp()

    // Release the 'C' key but keep the popup open.
    let cUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false)!
    cUp.flags = [.maskCommand, .maskShift]
    cUp.post(tap: .cghidEventTap)

    waitUntilPoppedUp()

    // Release the 'Shift' key and assert that the popup remains open - "normal" mode.
    let shiftUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Shift), keyDown: false)!
    shiftUp.flags = [.maskCommand] // Command remains active, Shift released
    shiftUp.post(tap: .cghidEventTap)

    waitUntilPoppedUp()

    // Release the 'CMD' key and assert that the popup remains open - "normal" mode.
    let commandUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Command), keyDown: false)!
    commandUp.flags = []
    commandUp.post(tap: .cghidEventTap)

    waitUntilPoppedUp()

    // Press shortcut again and assert the window closes
    cDown.flags = [.maskCommand, .maskShift]
    cDown.post(tap: .cghidEventTap)

    assertPopupDismissed()
  }

  func testOpenAndSelectSecondItem() throws {
    // Simulate the popup hotkey press (Cmd + Shift + C).
    let cDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true)!
    cDown.flags = [.maskCommand, .maskShift]
    cDown.post(tap: .cghidEventTap)

    waitUntilPoppedUp()

    let cUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false)!
    cUp.flags = [.maskCommand, .maskShift]
    cUp.post(tap: .cghidEventTap)

    // Press C 1 more time while keeping the modifier keys pressed
    cDown.post(tap: .cghidEventTap)

    // Release all modifiers keys and assert that the popup closes.
    let modifiersUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Shift), keyDown: false)!
    modifiersUp.flags = []
    modifiersUp.post(tap: .cghidEventTap)

    assertPopupDismissed()
    assertPasteboardStringEquals(copy2)
  }

  func testOpenAndSelectThirdItem() throws {
    copyToClipboard(copy3)

    // Simulate the popup hotkey press (Cmd + Shift + C).
    let cDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true)!
    cDown.flags = [.maskCommand, .maskShift]
    cDown.post(tap: .cghidEventTap)

    waitUntilPoppedUp()

    let cUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false)!
    cUp.flags = [.maskCommand, .maskShift]
    cUp.post(tap: .cghidEventTap)

    // Press C 2 more times while keeping the modifier keys pressed
    cDown.post(tap: .cghidEventTap)
    cUp.post(tap: .cghidEventTap)
    cDown.post(tap: .cghidEventTap)

    // Release all modifiers keys and assert that the popup closes.
    let modifiersUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Shift), keyDown: false)!
    modifiersUp.flags = []
    modifiersUp.post(tap: .cghidEventTap)

    assertPopupDismissed()
    assertPasteboardStringEquals(copy2)
  }

  func testOpenAndSelectThirdItemRepeatedPress() throws {
    copyToClipboard(copy3)

    // Simulate the popup hotkey press (Cmd + Shift + C).
    let cDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true)!
    cDown.flags = [.maskCommand, .maskShift]
    cDown.post(tap: .cghidEventTap)

    waitUntilPoppedUp()

    // Press C 2 more times while keeping the modifier keys pressed
    cDown.post(tap: .cghidEventTap)
    cDown.post(tap: .cghidEventTap)

    // Release all modifiers keys and assert that the popup closes.
    let modifiersUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Shift), keyDown: false)!
    modifiersUp.flags = []
    modifiersUp.post(tap: .cghidEventTap)

    assertPopupDismissed()
    assertPasteboardStringEquals(copy2)
  }

  func testTogglePopupAndCloseOnClickOutside() {
    popUpWithHotkey()

    closePopupByClickingOutside()
    assertNotExists(items[copy1])

    // Assert that the hotkeys still work
    popUpWithHotkey()

    simulatePopupHotkey()
    assertPopupDismissed()
  }

  private func popUpWithHotkey() {
    simulatePopupHotkey()
    waitUntilPoppedUp()
  }

  // KeyboardShortcuts persists JSON strings in UserDefaults.standard. Passing them
  // as launch arguments places them in the isolated, higher-priority NSArgumentDomain.
  private func setKeyboardShortcut(_ name: String, keyCode: Int, modifiers: Int) {
    app.launchArguments.append(contentsOf: [
      "-KeyboardShortcuts_\(name)",
      #""{\"carbonKeyCode\":\#(keyCode),\"carbonModifiers\":\#(modifiers)}""#
    ])
  }

  // Click outside the popup to close it
  private func closePopupByClickingOutside() {
    let popup = app.dialogs.firstMatch
    guard popup.exists else {
      return
    }

    let popupFrame = popup.frame
    let screenWidth = NSScreen.screens.first?.frame.width ?? popupFrame.maxX + 100
    let margin: CGFloat = 50
    let targetX = popupFrame.maxX + margin < screenWidth
      ? popupFrame.maxX + margin
      : popupFrame.minX - margin
    popup.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: targetX - popupFrame.minX, dy: popupFrame.height / 2))
      .click()
  }

  private func popUpWithMouse() {
    clickStatusItem()
    waitUntilPoppedUp()
  }

  private var isRunningOnCI: Bool {
    ProcessInfo.processInfo.environment["CI"] == "true"
  }

  private func clickStatusItem() {
    if isRunningOnCI {
      pressStatusItemViaAccessibility()
      return
    }

    let statusItem = app.statusItems.firstMatch
    if statusItem.waitForExistence(timeout: 3), statusItem.isHittable {
      statusItem.click()
    } else {
      pressStatusItemViaAccessibility()
    }
  }

  private func pressStatusItemViaAccessibility() {
    let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.kuromesi.MaccyPersonal")
      .max { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }?
      .processIdentifier
    guard let pid else {
      XCTFail("Maccy is not running")
      return
    }

    let appElement = AXUIElementCreateApplication(pid)
    let deadline = Date.now.addingTimeInterval(3)
    var statusItem = axStatusItem(of: appElement)
    while statusItem == nil && Date.now < deadline {
      Thread.sleep(forTimeInterval: 0.1)
      statusItem = axStatusItem(of: appElement)
    }
    guard let statusItem else {
      XCTFail("Maccy has no status item exposed via accessibility")
      return
    }

    let result = AXUIElementPerformAction(statusItem, kAXPressAction as CFString)
    XCTAssertEqual(result, .success, "Failed to press status item via accessibility")
  }

  private func axStatusItem(of appElement: AXUIElement) -> AXUIElement? {
    guard let extrasMenuBar = axElement(appElement, attribute: kAXExtrasMenuBarAttribute) else {
      return nil
    }

    var children: CFTypeRef?
    guard AXUIElementCopyAttributeValue(extrasMenuBar, kAXChildrenAttribute as CFString, &children) == .success else {
      return nil
    }
    return (children as? [AXUIElement])?.first
  }

  private func axElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
          let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
      return nil
    }
    return (value as! AXUIElement) // swiftlint:disable:this force_cast
  }

  private func simulatePopupHotkey() {
    let commandDown = CGEvent(
      keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Command), keyDown: true)!
    let commandUp = CGEvent(
      keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Command), keyDown: false)!
    let shiftDown = CGEvent(
      keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Shift), keyDown: true)!
    let shiftUp = CGEvent(
      keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Shift), keyDown: false)!
    shiftDown.flags = [.maskCommand]
    shiftUp.flags = [.maskCommand]
    let cDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true)!
    let cUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false)!
    cDown.flags = [.maskCommand, .maskShift]
    cUp.flags = [.maskCommand, .maskShift]
    commandDown.post(tap: .cghidEventTap)
    shiftDown.post(tap: .cghidEventTap)
    cDown.post(tap: .cghidEventTap)
    cUp.post(tap: .cghidEventTap)
    shiftUp.post(tap: .cghidEventTap)
    commandUp.post(tap: .cghidEventTap)
  }

  private func waitUntilPoppedUp() {
    if !app.dialogs.firstMatch.waitForExistence(timeout: 3) {
      XCTFail("Maccy did not pop up")
    }
  }

  private func assertPopupDismissed() {
    if !app.dialogs.firstMatch.waitForNonExistence(timeout: 3) {
      XCTFail("Maccy did not dismiss")
    }
  }

  private func copyToClipboard(_ content: String) {
    pasteboard.clearContents()
    pasteboard.setString(content, forType: .string)
    waitTillClipboardCheck()
  }

  private func copyToClipboard(_ content: NSImage) {
    pasteboard.clearContents()
    pasteboard.setData(content.tiffRepresentation, forType: .tiff)
    waitTillClipboardCheck()
  }

  private func textImage(_ text: String) -> NSImage {
    let string = NSAttributedString(string: text, attributes: [
      .font: NSFont.boldSystemFont(ofSize: 48),
      .foregroundColor: NSColor.black
    ])
    let size = NSSize(width: string.size().width + 40, height: string.size().height + 40)
    return NSImage(size: size, flipped: false) { rect in
      NSColor.white.setFill()
      rect.fill()
      string.draw(at: NSPoint(x: 20, y: 20))
      return true
    }
  }

  private func assertImageFound(bySearching text: String) {
    let imageItem = items.query.matching(NSPredicate(format: "label BEGINSWITH %@", "Image, ")).firstMatch
    for _ in 0..<5 {
      search(text)
      if imageItem.waitForExistence(timeout: 2) {
        break
      }
      app.typeKey("w", modifierFlags: [.control])
      sleep(2)
    }
    XCTAssertTrue(imageItem.exists, "No image found by searching \"\(text)\"")
    XCTAssertEqual(items.allElementsBoundByIndex.count, 1)
  }

  private func copyToClipboard(_ content: URL) {
    pasteboard.clearContents()
    pasteboard.setData(content.dataRepresentation, forType: .fileURL)
    // WTF: The subsequent writes to pasteboard are not
    // visible unless we explicitly read the last one?!
    pasteboard.string(forType: .fileURL)
    waitTillClipboardCheck()
  }

  private func copyToClipboard(_ content: Data?, _ type: NSPasteboard.PasteboardType) {
    pasteboard.clearContents()
    pasteboard.setData(content, forType: type)
    waitTillClipboardCheck()
  }

  // Default interval for Maccy to check clipboard is 1 second
  private func waitTillClipboardCheck() {
    usleep(1_500_000)
  }

  private func pin(_ title: String) {
    hover(items[title].firstMatch)
    app.typeKey("p", modifierFlags: [.option])
    usleep(1_500_000)
  }

  private func drag(_ element: XCUIElement, before target: XCUIElement) {
    hover(element)
    let source = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    let destination = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
    source.click(forDuration: 0.5, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0.5)
    usleep(500_000)
  }

  private func hoverAndClick(_ element: XCUIElement) {
    let coordinate = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    coordinate.hover()
    usleep(200_000)
    coordinate.click()
  }

  private func scrollIntoViewIfNeeded(_ element: XCUIElement, in scrollView: XCUIElement? = nil) {
    guard element.exists else {
      return
    }

    let container = scrollView ?? app.scrollViews["history-scroll-view"].firstMatch
    guard container.exists else {
      return
    }

    var attempts = 0
    while !container.frame.contains(element.frame) && attempts < 15 {
      // Negative deltaY scrolls down (reveals elements below the viewport).
      let delta: CGFloat = element.frame.midY > container.frame.midY ? -10 : 10
      container.scroll(byDeltaX: 0, deltaY: delta)
      usleep(100_000)
      attempts += 1
    }
  }

  private func hover(_ element: XCUIElement) {
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).hover()
    usleep(50_000)
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).hover()
    usleep(200_000)
  }

  private func search(_ string: String) {
    // NOTE: app.typeText is broken in Sonoma and causes some
    //       Chars to be submitted with a .command mask (e.g. 'p', 'k' or 'j')
    string.forEach {
      app.typeKey("\($0)", modifierFlags: [])
    }
    waitForSearch()
  }

  private func waitForSearch() {
    // NOTE: This is a hack and is flaky.
    // Ideally we should wait for a proper condition to detect that search has settled down.
    usleep(500000)  // wait for search throttle
  }

  private func assertExists(_ element: XCUIElement) {
    expectation(for: NSPredicate(format: "exists = 1"), evaluatedWith: element)
    waitForExpectations(timeout: 3)
  }

  private func assertNotExists(_ element: XCUIElement) {
    expectation(for: NSPredicate(format: "exists = 0"), evaluatedWith: element)
    waitForExpectations(timeout: 3)
  }

  private func assertNotVisible(_ element: XCUIElement) {
    expectation(
      for: NSPredicate(format: "(exists = 0) || (isHittable = 0)"), evaluatedWith: element)
    waitForExpectations(timeout: 3)
  }

  private func assertPasteboardDataEquals(
    _ expected: Data?, forType: NSPasteboard.PasteboardType = .string
  ) {
    let predicate = NSPredicate { (object, _) -> Bool in
      guard let copy = object as? Data else {
        return false
      }

      return self.pasteboard.data(forType: forType) == copy
    }
    expectation(for: predicate, evaluatedWith: expected)
    waitForExpectations(timeout: 3)
  }

  private func assertPasteboardDataCountEquals(
    _ expected: Int, forType: NSPasteboard.PasteboardType = .string
  ) {
    let predicate = NSPredicate { (object, _) -> Bool in
      guard let count = object as? Int else {
        return false
      }

      return self.pasteboard.data(forType: forType)!.count == count
    }
    expectation(for: predicate, evaluatedWith: expected)
    waitForExpectations(timeout: 3)
  }

  private func assertPasteboardStringEquals(_ expected: String?, forType: NSPasteboard.PasteboardType = .string) {
      let predicate = NSPredicate { (object, _) -> Bool in
        guard let copy = object as? String else {
          return false
        }
        return self.pasteboard.string(forType: forType) == copy
      }
      expectation(for: predicate, evaluatedWith: expected)
      waitForExpectations(timeout: 3)
    }

  private func assertSearchFieldValue(_ string: String) {
    XCTAssertEqual(app.textFields.firstMatch.value as? String, string)
  }

  private func confirmClear() {
    let button = app.buttons["confirmation-confirm"].firstMatch
    expectation(for: NSPredicate(format: "isHittable = 1"), evaluatedWith: button)
    waitForExpectations(timeout: 3)
    button.click()
  }
}
// swiftlint:enable type_body_length
// swiftlint:enable file_length
