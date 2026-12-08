import AppKit
import XCTest

@MainActor
final class GroupKeyboardQA82: XCTestCase {
  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("org.maccy.GroupKeyboardQA82"))
  private let original = "git status --short"
  private let recent = "Latest ordinary example"
  private let sentinel = "Independent clipboard sentinel"

  private var sidebar: XCUIElement {
    app.descendants(matching: .any).matching(identifier: "history-group-sidebar").firstMatch
  }

  private var folder: XCUIElement {
    app.buttons.matching(identifier: "history-group-row").firstMatch
  }

  override func tearDown() async throws {
    app.terminate()
    try await super.tearDown()
  }

  func testClosingSidebarKeepsReturnFromCopyingHiddenMember() {
    launch()
    enterGroup()
    app.typeKey(.space, modifierFlags: [.control])
    XCTAssertTrue(sidebar.waitForNonExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(folder.exists)
    XCTAssertFalse(row(original).exists)
    capture("closed-sidebar-before-Return")

    let count = resetClipboard()
    app.typeKey(.return, modifierFlags: [])
    assertClipboardUnchanged(since: count, action: "Return after closing the sidebar")
  }

  func testFolderNumbersDoNotCopyBeforeSidebarIsShown() {
    launch()
    highlightFolder()
    XCTAssertFalse(sidebar.exists)
    XCTAssertFalse(row(original).exists)
    capture("selected-group-with-preview-disabled")

    let count = resetClipboard()
    app.typeKey("2", modifierFlags: [.command])
    assertClipboardUnchanged(since: count, action: "Command-2 while the group member is hidden")
  }

  func testF2AndSearchShortcutPreserveOriginal() {
    launch()
    enterGroup()
    app.typeKey(.F2, modifierFlags: [])
    let title = app.textFields["history-item-title"]
    XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertEqual(title.value as? String, original)
    title.typeKey("a", modifierFlags: [.command])
    title.typeText("Working tree")
    title.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(row("Working tree").waitForExistence(timeout: 5), app.debugDescription)
    capture("keyboard-renamed-member")

    search("Working tree")
    XCTAssertTrue(sidebar.waitForNonExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(row("Working tree").waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(row(recent).waitForNonExistence(timeout: 5), app.debugDescription)

    search("Keyboard Commands")
    assertResult("Working tree", shows: "Keyboard Commands")
    search("git status")
    assertResult("Working tree", shows: original)
    let count = resetClipboard()
    app.typeKey("1", modifierFlags: [.command])
    let copied = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      self.board.string(forType: .string) == self.original
    }, object: nil)
    XCTAssertEqual(XCTWaiter.wait(for: [copied], timeout: 4), .completed, clipboardDescription(count))
    XCTAssertGreaterThan(board.changeCount, count)
  }

  func testCreateFolderAndMoveMemberToExistingFolder() {
    launch()
    openMoveMenu(for: row(recent))
    app.menuItems["New Group…"].firstMatch.click()
    let name = app.textFields["history-group-name"]
    XCTAssertTrue(name.waitForExistence(timeout: 5), app.debugDescription)
    name.typeText("Release commands")
    app.buttons["history-group-save"].click()
    XCTAssertTrue(name.waitForNonExistence(timeout: 5), app.debugDescription)

    let createdFolder = app.buttons.matching(identifier: "history-group-row")
      .matching(NSPredicate(format: "label == %@", "Release commands")).firstMatch
    XCTAssertTrue(createdFolder.waitForExistence(timeout: 5), app.debugDescription)
    createdFolder.click()
    assertSidebarTitle("Release commands")
    XCTAssertTrue(row(recent).waitForExistence(timeout: 5), app.debugDescription)
    capture("native-created-folder")

    openMoveMenu(for: row(recent))
    app.menuItems["Keyboard Commands"].firstMatch.click()
    assertSidebarTitle("Keyboard Commands")
    XCTAssertTrue(row(original).exists && row(recent).exists, app.debugDescription)
    capture("native-member-moved-to-existing-folder")

    createdFolder.click()
    assertSidebarTitle("Release commands")
    XCTAssertTrue(row(recent).waitForNonExistence(timeout: 5), app.debugDescription)
  }

  private func launch() {
    continueAfterFailure = false
    app.launchArguments = ["enable-testing", "keyboard-fixture-82", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(row(recent).waitForExistence(timeout: 8), app.debugDescription)
  }

  private func highlightFolder() {
    XCTAssertTrue(folder.waitForExistence(timeout: 5), app.debugDescription)
    app.typeKey(.upArrow, modifierFlags: [])
    XCTAssertTrue(folder.isSelected, app.debugDescription)
  }

  private func enterGroup() {
    highlightFolder()
    app.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(sidebar.waitForExistence(timeout: 5), app.debugDescription)
    let member = row(original)
    XCTAssertTrue(member.waitForExistence(timeout: 5), app.debugDescription)
    app.typeKey(member.frame.midX < folder.frame.midX ? .leftArrow : .rightArrow, modifierFlags: [])
    XCTAssertTrue(member.isSelected, app.debugDescription)
  }

  private func row(_ title: String) -> XCUIElement {
    app.buttons.matching(identifier: "copy-history-item")
      .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).firstMatch
  }

  private func search(_ query: String) {
    let field = app.textFields.firstMatch
    field.click()
    field.typeKey("a", modifierFlags: [.command])
    field.typeText(query)
  }

  private func assertResult(_ name: String, shows snippet: String) {
    let result = row(name)
    let context = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS %@", snippet), object: result
    )
    XCTAssertEqual(XCTWaiter.wait(for: [context], timeout: 5), .completed, app.debugDescription)
  }

  private func openMoveMenu(for item: XCUIElement) {
    item.rightClick()
    let menu = app.menuItems["Move to Group"].firstMatch
    XCTAssertTrue(menu.waitForExistence(timeout: 5), app.debugDescription)
    menu.hover()
  }

  private func assertSidebarTitle(_ name: String) {
    let title = sidebar.descendants(matching: .any).matching(identifier: "group-preview-name")
      .matching(NSPredicate(format: "label == %@ OR value == %@", name, name)).firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
  }

  private func resetClipboard() -> Int {
    board.clearContents()
    XCTAssertTrue(board.setString(sentinel, forType: .string))
    return board.changeCount
  }

  private func assertClipboardUnchanged(since count: Int, action: String) {
    let change = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      self.board.changeCount != count
    }, object: nil)
    change.isInverted = true
    let result = XCTWaiter.wait(for: [change], timeout: 1)
    let evidence = "\(action)\n\(clipboardDescription(count))"
    let trace = XCTAttachment(string: evidence)
    trace.name = "clipboard-evidence"
    trace.lifetime = .keepAlways
    add(trace)
    XCTAssertEqual(result, .completed, evidence)
    XCTAssertEqual(board.string(forType: .string), sentinel, evidence)
  }

  private func clipboardDescription(_ previousCount: Int) -> String {
    "Clipboard count \(previousCount) → \(board.changeCount), text \(String(reflecting: board.string(forType: .string)))"
  }

  private func capture(_ name: String) {
    let picture = XCTAttachment(screenshot: app.screenshot())
    picture.name = name
    picture.lifetime = .keepAlways
    add(picture)
  }
}
