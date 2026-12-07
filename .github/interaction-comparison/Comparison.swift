import AppKit
import Vision
import XCTest

@MainActor
final class GroupSearchQA: XCTestCase {
  private let groupName = "Terminal Helpers"
  private let alias = "Git report"
  private let pinnedAlias = "Pinned note"
  private let pinnedOriginal = "Copper relay"
  private let rawMatch = "meadow"
  private let moveExample = "Clip for existing destination"
  private let createExample = "Clip for new destination"

  func testSearchShowsMatchingContextInsideTheHistoryRow() throws {
    let app = launch()
    let pin = row(pinnedAlias, in: app)
    XCTAssertTrue(pin.waitForExistence(timeout: 8), app.debugDescription)
    let pinText = try displayedText(in: pin)
    XCTAssertTrue(pinText.localizedCaseInsensitiveContains(pinnedAlias), pinText)
    XCTAssertFalse(pinText.localizedCaseInsensitiveContains(pinnedOriginal), pinText)
    capture("01-pinned-alias-only", app)

    search(rawMatch, in: app)
    let result = row(alias, in: app)
    assertContext(rawMatch, in: result)
    let rawContextText = try displayedText(in: result)
    XCTAssertTrue(rawContextText.localizedCaseInsensitiveContains(rawMatch), rawContextText)
    capture("02-search-original-in-row", app)

    search(groupName, in: app)
    assertContext(groupName, in: result)
    let groupContextText = try displayedText(in: result)
    XCTAssertTrue(groupContextText.localizedCaseInsensitiveContains(groupName), groupContextText)
    capture("03-search-destination-in-row", app)
    app.terminate()
  }

  func testKeyboardRenameCancelsWithEscapeAndSavesWithReturn() {
    let app = launch()
    search(groupName, in: app)
    let oldRow = row(alias, in: app)
    XCTAssertTrue(oldRow.waitForExistence(timeout: 6), app.debugDescription)
    let editButton = app.buttons["edit-item"]
    XCTAssertTrue(editButton.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(editButton.isEnabled)

    let title = app.textFields["history-item-title"]
    app.typeKey(.F2, modifierFlags: [])
    XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertEqual(title.value as? String, alias)
    XCTAssertTrue(editButton.exists)
    XCTAssertFalse(editButton.isEnabled)
    capture("04-f2-only-inline-editor", app)

    replaceText(with: "Discarded edit", using: app)
    XCTAssertEqual(title.value as? String, "Discarded edit")
    app.typeKey(.escape, modifierFlags: [])
    assertDismissed(title)
    XCTAssertTrue(oldRow.waitForExistence(timeout: 5))
    XCTAssertTrue(editButton.isEnabled)

    app.typeKey(.F2, modifierFlags: [])
    XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(editButton.isEnabled)
    replaceText(with: "Current git report", using: app)
    XCTAssertEqual(title.value as? String, "Current git report")
    app.typeKey(.return, modifierFlags: [])
    assertDismissed(title)
    XCTAssertTrue(row("Current git report", in: app).waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(editButton.isEnabled)
    capture("05-return-saves-title", app)
    app.terminate()
  }

  func testGroupFormCanMoveToExistingOrCreateNew() {
    let app = launch()
    search(moveExample, in: app)
    var editor = openGroupForm(for: row(moveExample, in: app), in: app)
    XCTAssertFalse(editor.save.isEnabled)
    editor.name.typeText(groupName)
    assertButtonLabel("Move to Existing Group", on: editor.save)
    capture("06-existing-destination", app)
    editor.save.click()
    assertDismissed(editor.name)
    search(groupName, in: app)
    XCTAssertTrue(row(moveExample, in: app).waitForExistence(timeout: 5), app.debugDescription)

    search(createExample, in: app)
    editor = openGroupForm(for: row(createExample, in: app), in: app)
    let newGroup = "Release Care"
    editor.name.typeText(newGroup)
    assertButtonLabel("Create and Move", on: editor.save)
    capture("07-create-destination", app)
    editor.save.click()
    assertDismissed(editor.name)
    search(newGroup, in: app)
    XCTAssertTrue(row(createExample, in: app).waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(row(moveExample, in: app).exists)
    app.terminate()
  }

  private func launch() -> XCUIApplication {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["enable-testing", "interaction-comparison", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 8), app.debugDescription)
    return app
  }

  private func row(_ title: String, in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(identifier: "copy-history-item")
      .matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
  }

  private func search(_ text: String, in app: XCUIApplication) {
    let field = app.textFields.firstMatch
    XCTAssertTrue(field.exists, app.debugDescription)
    field.click()
    replaceText(with: text, using: field)
  }

  private func replaceText(with text: String, using element: XCUIElement) {
    element.typeKey("a", modifierFlags: [.command])
    element.typeText(text)
  }

  private func assertContext(_ context: String, in row: XCUIElement,
                             file: StaticString = #filePath, line: UInt = #line) {
    let match = NSPredicate(format: "exists == true AND label CONTAINS[c] %@", context)
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: row)], timeout: 5),
                   .completed, row.debugDescription, file: file, line: line)
  }

  private func assertDismissed(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
    XCTAssertEqual(XCTWaiter.wait(for: [gone], timeout: 5), .completed, file: file, line: line)
  }

  private func openGroupForm(for row: XCUIElement, in app: XCUIApplication) -> (name: XCUIElement, save: XCUIElement) {
    XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
    row.rightClick()
    let move = app.menuItems["Move to Group"].firstMatch
    XCTAssertTrue(move.waitForExistence(timeout: 4), app.debugDescription)
    move.hover()
    let create = app.menuItems["New Group…"].firstMatch
    XCTAssertTrue(create.waitForExistence(timeout: 4), app.debugDescription)
    create.click()
    let field = app.textFields["history-group-name"]
    let save = app.buttons["history-group-save"]
    XCTAssertTrue(field.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(save.exists, app.debugDescription)
    return (field, save)
  }

  private func assertButtonLabel(_ label: String, on button: XCUIElement,
                                 file: StaticString = #filePath, line: UInt = #line) {
    let labelReady = NSPredicate(format: "label == %@ AND enabled == true", label)
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: labelReady, object: button)], timeout: 4),
                   .completed, button.debugDescription, file: file, line: line)
  }

  // Scope OCR to the row so the query text or side preview cannot satisfy the visual assertion.
  private func displayedText(in row: XCUIElement) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["en-US"]
    try VNImageRequestHandler(data: row.screenshot().pngRepresentation).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
  }

  private func capture(_ label: String, _ app: XCUIApplication) {
    let screenshot = XCTAttachment(screenshot: app.screenshot())
    screenshot.name = label
    screenshot.lifetime = .keepAlways
    add(screenshot)
  }
}
