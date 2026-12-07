import AppKit
import XCTest

@MainActor
final class InteractionComparison: XCTestCase {
  private let latest = "Latest recent example"
  private let second = "Second recent example"
  private let rawCommand = "git status --short"
  private let board = NSPasteboard(name: .init("org.maccy.InteractionComparison"))

  func testRecentSelectionAndCopy() {
    continueAfterFailure = false
    let app = launch()
    let firstRow = item(latest, in: app)
    XCTAssertTrue(app.staticTexts[latest].waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertLessThan(item("Pinned example", in: app).frame.minY, firstRow.frame.minY)
    capture("01-open", app)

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

  func testPreviewAndAlias() {
    continueAfterFailure = false
    let app = launch()
    XCTAssertTrue(app.staticTexts[latest].waitForExistence(timeout: 8))
    let folder = app.buttons.matching(identifier: "history-group-row").firstMatch
    let command = item(rawCommand, in: app)
    if folder.exists {
      hover(folder)
      let preview = app.descendants(matching: .any).matching(identifier: "group-preview-name").firstMatch
      XCTAssertTrue(preview.waitForExistence(timeout: 5), app.debugDescription)
      XCTAssertTrue(command.waitForExistence(timeout: 5))
      capture("02-folder-preview", app)
    }
    hover(command)
    XCTAssertTrue(app.staticTexts[rawCommand].waitForExistence(timeout: 5), app.debugDescription)
    capture("03-item-preview", app)
    let rename = app.buttons["history-item-rename"]
    let editor = rename.exists ? rename : app.buttons["edit-item"]
    XCTAssertTrue(editor.exists)
    editor.click()
    let title = app.textFields.matching(
      NSPredicate(format: "label == %@ OR identifier == %@", "Title", "history-item-title")
    ).firstMatch
    XCTAssertTrue(title.waitForExistence(timeout: 8), app.debugDescription)
    capture("04-edit-title", app)

    app.typeKey("a", modifierFlags: [.command])
    app.typeText("Working tree")
    app.typeKey(.return, modifierFlags: [])
    let renamed = item("Working tree", in: app)
    XCTAssertTrue(renamed.waitForExistence(timeout: 8), app.debugDescription)
    capture("05-renamed-preview", app)
    hover(renamed)
    app.typeKey(.return, modifierFlags: [])
    assertCopied(rawCommand)
    app.terminate()
  }

  private func launch() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["enable-testing", "interaction-comparison"]
    app.launch()
    return app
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
}
