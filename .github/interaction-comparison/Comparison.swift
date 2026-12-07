import AppKit
import ApplicationServices
import XCTest

@MainActor
final class InteractionComparison: XCTestCase {
  private let latest = "Latest recent example"
  private let second = "Second recent example"
  private let rawCommand = "git status --short"
  private let board = NSPasteboard(name: .init("org.maccy.GroupClipboardQA68"))
  private let traceBoard = NSPasteboard(name: .init("org.maccy.GroupClipboardQA68.Trace"))
  private let usesFolders = /* personal fixture */ false

  func testRecentSelectionAndCopy() {
    continueAfterFailure = false
    let app = launch()
    let firstRow = item(latest, in: app)
    XCTAssertTrue(app.staticTexts[latest].waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertLessThan(item("Pinned example", in: app).frame.minY, firstRow.frame.minY)
    capture("01-open", app)

    app.typeKey(.downArrow, modifierFlags: [])
    XCTAssertTrue(app.staticTexts[second].waitForExistence(timeout: 5), app.debugDescription)
    app.typeKey(.upArrow, modifierFlags: [])
    XCTAssertTrue(app.staticTexts[latest].waitForExistence(timeout: 5), app.debugDescription)
    app.typeKey(.downArrow, modifierFlags: [])
    XCTAssertTrue(app.staticTexts[second].waitForExistence(timeout: 5), app.debugDescription)
    app.typeKey(.return, modifierFlags: [])
    assertCopied(second)
    XCTAssertFalse(firstRow.exists)

    app.terminate()
    app.launch()
    XCTAssertTrue(firstRow.waitForExistence(timeout: 8))
    app.typeKey("1", modifierFlags: [.command])
    assertCopied(latest)
    XCTAssertFalse(firstRow.exists)
    app.terminate()
  }

  func testNoMatchSearchKeepsCopyingTheTypedText() {
    continueAfterFailure = false
    let app = launch()
    defer { app.terminate() }
    XCTAssertTrue(item(latest, in: app).waitForExistence(timeout: 8), app.debugDescription)
    assertUnmatchedQueryCanCopy(in: app)
  }

  func testPreviewAndAlias() {
    continueAfterFailure = false
    let app = launch()
    XCTAssertTrue(app.staticTexts[latest].waitForExistence(timeout: 8))
    let folder = app.buttons.matching(identifier: "history-group-row").firstMatch
    let command = item(rawCommand, in: app)
    if usesFolders {
      XCTAssertTrue(folder.waitForExistence(timeout: 5), app.debugDescription)
      hover(folder)
      let preview = app.descendants(matching: .any).matching(identifier: "group-preview-name").firstMatch
      XCTAssertTrue(preview.waitForExistence(timeout: 5), app.debugDescription)
      XCTAssertTrue(command.waitForExistence(timeout: 5))
      capture("02-folder-preview", app)
    }
    hover(command)
    XCTAssertTrue(app.staticTexts[rawCommand].waitForExistence(timeout: 5), app.debugDescription)
    capture("03-item-preview", app)
    if !usesFolders {
      search(rawCommand, in: app)
      let results = app.buttons.matching(identifier: "copy-history-item")
      let onlyCommand = XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "count == 1"), object: results
      )
      XCTAssertEqual(XCTWaiter.wait(for: [onlyCommand], timeout: 5), .completed)
    }
    if usesFolders {
      let rename = app.buttons["history-item-rename"]
      XCTAssertTrue(rename.waitForExistence(timeout: 5), app.debugDescription)
      let row = command.frame
      let pencil = rename.frame
      attach("pencil-geometry", "row=\(row) pencil=\(pencil) hittable=\(rename.isHittable) AXTrusted=\(AXIsProcessTrusted())")
      let middle = CGPoint(x: pencil.midX, y: pencil.midY)
      XCTAssertTrue(row.contains(middle), "The accessible pencil must be inside the selected row.")
      let target = command.coordinate(withNormalizedOffset: CGVector(
        dx: (middle.x - row.minX) / row.width,
        dy: (middle.y - row.minY) / row.height
      ))
      target.hover()
      XCTAssertTrue(rename.exists, "The pencil must stay visible when the pointer moves along the selected row.")
      target.click()
    } else {
      app.buttons["edit-item"].click()
    }
    let title = app.textFields.matching(
      NSPredicate(format: "label == %@ OR identifier == %@", "Title", "history-item-title")
    ).firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(title.value as? String, rawCommand)
    capture("04-edit-title", app)

    app.typeKey("a", modifierFlags: [.command])
    app.typeText("Working tree")
    app.typeKey(.return, modifierFlags: [])
    let editorClosed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: title)
    XCTAssertEqual(XCTWaiter.wait(for: [editorClosed], timeout: 5), .completed)
    if !usesFolders {
      search("Working tree", in: app)
    }
    let renamed = item("Working tree", in: app)
    XCTAssertTrue(renamed.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(app.staticTexts[rawCommand].waitForExistence(timeout: 5), app.debugDescription)
    capture("05-renamed-preview", app)
    renamed.click()
    assertCopied(rawCommand)
    let destination = NSTextView(frame: .init(x: 0, y: 0, width: 200, height: 40))
    XCTAssertTrue(destination.readSelection(from: board, type: .string))
    XCTAssertEqual(destination.string, rawCommand, "AppKit must paste the original value from the named board.")
    app.terminate()
  }

  func testCopyExtractedTextUsesOCRBeforeAndAfterImageRename() {
    continueAfterFailure = false
    traceBoard.clearContents()
    let app = launch("ocr-fixture")
    defer { app.terminate() }
    let searchField = app.textFields.firstMatch
    if !searchField.waitForExistence(timeout: 3) {
      // The first fixture window can lose focus when the runner is starting its desktop.
      app.typeKey("c", modifierFlags: [.command, .shift])
      XCTAssertTrue(searchField.waitForExistence(timeout: 5), app.debugDescription)
    }

    if usesFolders {
      let folder = app.buttons.matching(identifier: "history-group-row").firstMatch
      XCTAssertTrue(folder.waitForExistence(timeout: 8), app.debugDescription)
      app.typeKey(.rightArrow, modifierFlags: [])
      waitForRows(2, in: app)
      app.typeKey(.downArrow, modifierFlags: [])
    }

    let copyOCR = app.buttons["Copy extracted text."]
    XCTAssertTrue(copyOCR.waitForExistence(timeout: 8), app.debugDescription)
    copyExtractedText(with: copyOCR, in: app, phase: "ocr-before-rename")
    if usesFolders {
      renameSelectedImage(to: "Receipt alias", in: app)
      copyExtractedText(with: copyOCR, in: app, phase: "ocr-after-rename")
    }
    capture("06-ocr-copy-enabled", app)

    app.typeKey(.downArrow, modifierFlags: [])
    let disabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == false"), object: copyOCR)
    XCTAssertEqual(XCTWaiter.wait(for: [disabled], timeout: 5), .completed, app.debugDescription)
    XCTAssertTrue(copyOCR.exists)
    if usesFolders {
      renameSelectedImage(to: "Blue image alias", in: app)
      XCTAssertTrue(copyOCR.exists)
      XCTAssertFalse(copyOCR.isEnabled, "Adding a title must not create OCR text.")
    }
    capture("07-ocr-copy-disabled", app)
  }

  func testFoldedOnlyGroupsKeepClipboardOnEmptyReturn() throws {
    try assertEmptyReturnAfterFoldingGroup(withFooter: false)
  }

  func testFoldedOnlyGroupsWithDefaultFooterKeepClipboardOnEmptyReturn() throws {
    try assertEmptyReturnAfterFoldingGroup(withFooter: true)
  }

  private func assertEmptyReturnAfterFoldingGroup(withFooter: Bool) throws {
    try XCTSkipUnless(usesFolders, "Only the personal edition has a collapsible group section.")
    continueAfterFailure = false
    let app = launch(withFooter ? "group-only-with-footer-fixture" : "group-only-fixture")
    defer { app.terminate() }
    let section = app.buttons["history-group-section"]
    let folder = app.buttons.matching(identifier: "history-group-row").firstMatch
    XCTAssertTrue(section.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertTrue(folder.exists)
    if withFooter {
      hover(folder)
      let preview = app.descendants(matching: .any).matching(identifier: "group-preview-name").firstMatch
      XCTAssertTrue(preview.waitForExistence(timeout: 5), app.debugDescription)
    }
    section.click()

    let disappeared = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: folder)
    XCTAssertEqual(XCTWaiter.wait(for: [disappeared], timeout: 5), .completed)
    waitForRows(0, in: app)
    let searchField = app.textFields.firstMatch
    XCTAssertTrue(searchField.exists)
    searchField.click()
    if withFooter {
      let footer = app.buttons.matching(NSPredicate(format: "label IN %@", ["Clear", "Preferences…", "About", "Quit"]))
      XCTAssertEqual(footer.count, 4, app.debugDescription)
      XCTAssertFalse(footer.allElementsBoundByIndex.contains(where: \.isSelected), app.debugDescription)
    }
    let originalCount = setSentinel()

    searchField.typeKey(.return, modifierFlags: [])
    let overwritten = XCTNSPredicateExpectation(
      predicate: NSPredicate { _, _ in self.board.changeCount != originalCount },
      object: nil
    )
    overwritten.isInverted = true
    XCTAssertEqual(XCTWaiter.wait(for: [overwritten], timeout: 0.4), .completed)
    XCTAssertEqual(board.changeCount, originalCount)
    XCTAssertEqual(board.string(forType: .string), "Clipboard sentinel")
    XCTAssertTrue(searchField.exists, "Empty Return with no selection must leave the popup open.")
    attach("folded-empty-return-clipboard", "text=\(String(reflecting: board.string(forType: .string))) "
      + "changeCount=\(originalCount) → \(board.changeCount)")
    capture(withFooter ? "09-folded-with-default-footer" : "08-folded-with-no-selection", app)

    assertUnmatchedQueryCanCopy(in: app)
  }

  private func launch(_ fixture: String? = nil) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["enable-testing", "group-clipboard-qa", "-AppleLanguages", "(en)"]
    if let fixture {
      app.launchArguments.append(fixture)
    }
    app.launch()
    return app
  }

  private func renameSelectedImage(to name: String, in app: XCUIApplication) {
    let rename = app.buttons["history-item-rename"]
    XCTAssertTrue(rename.waitForExistence(timeout: 5), app.debugDescription)
    rename.click()
    let title = app.textFields["history-item-title"]
    XCTAssertTrue(title.waitForExistence(timeout: 5))
    app.typeKey("a", modifierFlags: [.command])
    app.typeText(name)
    app.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(item(name, in: app).waitForExistence(timeout: 5), app.debugDescription)
  }

  private func copyExtractedText(with button: XCUIElement, in app: XCUIApplication, phase: String) {
    XCTAssertTrue(button.isEnabled, app.debugDescription)
    let buttonFrame = button.frame
    let originalCount = setSentinel()
    capture("\(phase)-before-click", app)
    button.click()
    let copied = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
      self.board.string(forType: .string) == "Invoice 42"
    }, object: board)
    let result = XCTWaiter.wait(for: [copied], timeout: 4)
    let summary = "button=\(buttonFrame) text=\(String(reflecting: board.string(forType: .string))) "
      + "changeCount=\(originalCount) → \(board.changeCount)\n"
      + (traceBoard.string(forType: .string) ?? "")
    attach("\(phase)-clipboard", summary)
    if result != .completed { capture("\(phase)-after-click", app) }
    XCTAssertEqual(result, .completed, summary)
    XCTAssertGreaterThan(board.changeCount, originalCount, summary)
  }

  private func waitForRows(_ count: Int, in app: XCUIApplication) {
    let rows = app.buttons.matching(identifier: "copy-history-item")
    let matches = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count == %d", count), object: rows)
    XCTAssertEqual(XCTWaiter.wait(for: [matches], timeout: 5), .completed, app.debugDescription)
  }

  private func assertUnmatchedQueryCanCopy(in app: XCUIApplication) {
    let query = "Query with no matching clip"
    search(query, in: app)
    waitForRows(0, in: app)
    _ = setSentinel()
    app.typeKey(.return, modifierFlags: [])
    assertCopied(query)
  }

  private func setSentinel() -> Int {
    board.clearContents()
    XCTAssertTrue(board.setString("Clipboard sentinel", forType: .string))
    return board.changeCount
  }

  private func item(_ title: String, in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(identifier: "copy-history-item")
      .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).firstMatch
  }

  private func hover(_ item: XCUIElement) {
    XCTAssertTrue(item.exists)
    item.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).hover()
    item.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)).hover()
  }

  private func search(_ text: String, in app: XCUIApplication) {
    let field = app.textFields.firstMatch
    XCTAssertTrue(field.exists)
    field.click()
    field.typeKey("a", modifierFlags: [.command])
    field.typeText(text)
  }

  private func assertCopied(_ expected: String) {
    let predicate = NSPredicate { (object, _) -> Bool in
      self.board.string(forType: .string) == (object as? String)
    }
    expectation(for: predicate, evaluatedWith: expected)
    waitForExpectations(timeout: 4)
  }

  private func capture(_ label: String, _ app: XCUIApplication) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = label
    attachment.lifetime = .keepAlways
    add(attachment)
  }

  private func attach(_ label: String, _ text: String) {
    let attachment = XCTAttachment(string: text)
    attachment.name = label
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
