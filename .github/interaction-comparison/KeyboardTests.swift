import AppKit
import XCTest

@MainActor
final class GroupKeyboardQA82: XCTestCase {
  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("org.maccy.GroupKeyboardQA82"))
  private let original = "git status --short"
  private let pinned = "Pinned deployment command"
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

  func testClosingSidebarRestoresFolderFocusAndReturnReopensIt() {
    launch()
    enterGroup()
    let count = resetClipboard()
    closeSidebar()
    XCTAssertTrue(folder.isSelected, app.debugDescription)
    XCTAssertFalse(row(original).exists)
    capture("closed-sidebar-parent-selected")

    openSelectedFolder()
    XCTAssertTrue(folder.isSelected, app.debugDescription)
    XCTAssertTrue(row(original).waitForExistence(timeout: 5), app.debugDescription)
    assertClipboardUnchanged(since: count, action: "Return after closing the sidebar")
    capture("return-reopens-folder")

    selectFirstMember()
    closeSidebar()
    app.typeKey(.downArrow, modifierFlags: [])
    XCTAssertTrue(row(recent).isSelected, app.debugDescription)
    XCTAssertFalse(sidebar.exists)
    XCTAssertEqual(board.changeCount, count)
    capture("down-selects-recent-after-close")
    app.typeKey("1", modifierFlags: [.command])
    assertCopied(recent, since: count, action: "Command-1 on the recent item after closing the sidebar")
  }

  func testGroupNumberCopiesOnlyWhileMemberIsVisible() {
    launch()
    highlightFolder()
    XCTAssertFalse(sidebar.exists)
    XCTAssertFalse(row(original).exists)
    capture("selected-group-with-preview-disabled")

    let count = resetClipboard()
    app.typeKey("2", modifierFlags: [.command])
    assertClipboardUnchanged(since: count, action: "Command-2 while the group member is hidden")
    XCTAssertFalse(sidebar.exists)
    XCTAssertTrue(folder.isSelected, app.debugDescription)

    openSelectedFolder()
    XCTAssertTrue(row(original).waitForExistence(timeout: 5), app.debugDescription)
    capture("visible-member-with-group-number")
    app.typeKey("2", modifierFlags: [.command])
    assertCopied(original, since: count, action: "Command-2 with the group member visible")
  }

  func testGroupedPinKeyCopiesOnlyWhileMemberIsVisible() {
    launch(withPinnedMember: true)
    highlightFolder()
    XCTAssertFalse(sidebar.exists)
    XCTAssertFalse(row(pinned).exists)

    let count = resetClipboard()
    app.typeKey("k", modifierFlags: [.command])
    assertClipboardUnchanged(since: count, action: "Command-K while the pinned member is hidden")
    XCTAssertFalse(sidebar.exists)
    XCTAssertTrue(folder.isSelected, app.debugDescription)

    openSelectedFolder()
    XCTAssertTrue(row(pinned).waitForExistence(timeout: 5), app.debugDescription)
    capture("visible-member-with-pin-key")
    app.typeKey("k", modifierFlags: [.command])
    assertCopied(pinned, since: count, action: "Command-K with the pinned member visible")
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
    assertCopied(original, since: count, action: "Command-1 after searching the original content")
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

  private func launch(withPinnedMember: Bool = false) {
    continueAfterFailure = false
    app.launchArguments = ["enable-testing", "keyboard-fixture-82", "-AppleLanguages", "(en)"]
    if withPinnedMember { app.launchArguments.append("keyboard-fixture-pinned-member") }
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
    openSelectedFolder()
    selectFirstMember()
  }

  private func openSelectedFolder() {
    app.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(sidebar.waitForExistence(timeout: 5), app.debugDescription)
  }

  private func closeSidebar() {
    app.typeKey(.space, modifierFlags: [.control])
    XCTAssertTrue(sidebar.waitForNonExistence(timeout: 5), app.debugDescription)
  }

  private func selectFirstMember() {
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
    let evidence = recordClipboard(since: count, action: action)
    XCTAssertEqual(result, .completed, evidence)
    XCTAssertEqual(board.string(forType: .string), sentinel, evidence)
  }

  private func assertCopied(_ expected: String, since count: Int, action: String) {
    let copied = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      self.board.string(forType: .string) == expected
    }, object: nil)
    let result = XCTWaiter.wait(for: [copied], timeout: 4)
    let evidence = recordClipboard(since: count, action: action)
    XCTAssertEqual(result, .completed, evidence)
    XCTAssertGreaterThan(board.changeCount, count, evidence)
  }

  private func recordClipboard(since count: Int, action: String) -> String {
    let evidence = "\(action)\nClipboard count \(count) → \(board.changeCount), text \(String(reflecting: board.string(forType: .string)))"
    let trace = XCTAttachment(string: evidence)
    trace.name = "clipboard-evidence"
    trace.lifetime = .keepAlways
    add(trace)
    return evidence
  }

  private func capture(_ name: String) {
    let picture = XCTAttachment(screenshot: app.dialogs.firstMatch.screenshot())
    picture.name = name
    picture.lifetime = .keepAlways
    add(picture)
  }
}
