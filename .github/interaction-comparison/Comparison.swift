import AppKit
import Vision
import XCTest

@MainActor
final class ChineseGroupScreenshots: XCTestCase {
  private let commands = "常用命令"
  private let alias = "查看工作区状态"
  private let original = "git status --short"

  func testCaptureChineseDarkPopup() throws {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = [
      "enable-testing", "interaction-comparison",
      "-AppleLanguages", "(zh-Hans)", "-AppleInterfaceStyle", "Dark"
    ]
    app.launch()
    let panel = app.dialogs.matching(identifier: "com.kuromesi.MaccyPersonal").firstMatch
    XCTAssertTrue(panel.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertEqual(app.buttons["history-group-section"].label, "分组")

    let folder = app.buttons.matching(identifier: "history-group-row")
      .matching(NSPredicate(format: "label == %@", commands)).firstMatch
    let recent = row("明天的会议提纲", in: app)
    let command = row(alias, in: app)
    XCTAssertTrue(folder.waitForExistence(timeout: 6), app.debugDescription)
    hover(folder)
    XCTAssertTrue(command.waitForExistence(timeout: 6), app.debugDescription)
    let groupPreview = app.descendants(matching: .any).matching(identifier: "group-preview-name").firstMatch
    XCTAssertTrue(groupPreview.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertEqual(folder.value as? String, "已展开")
    XCTAssertTrue(recent.isHittable)
    XCTAssertLessThan(folder.frame.minY, recent.frame.minY)
    XCTAssertLessThan(groupPreview.frame.midX, folder.frame.midX)
    capture("01-folders-expanded", panel)

    hover(command)
    let rawPreview = app.staticTexts[original]
    XCTAssertTrue(rawPreview.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertLessThan(rawPreview.frame.midX, command.frame.midX)
    let rename = app.buttons["history-item-rename"]
    XCTAssertTrue(rename.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(command.frame.insetBy(dx: -1, dy: -1).contains(rename.frame), app.debugDescription)
    capture("02-selected-item-original-preview", panel)

    let search = app.textFields.firstMatch
    search.click()
    search.typeText("status")
    let match = NSPredicate(format: "exists == true AND label CONTAINS[c] %@", "status")
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: match, object: command)], timeout: 6),
                   .completed, app.debugDescription)
    XCTAssertFalse(recent.exists)

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = false
    request.recognitionLanguages = ["zh-Hans", "en-US"]
    try VNImageRequestHandler(data: command.screenshot().pngRepresentation).perform([request])
    let visibleText = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    XCTAssertTrue(visibleText.localizedCaseInsensitiveContains("status"), visibleText)
    capture("03-search-original-in-list", panel)
    app.terminate()
  }

  private func row(_ title: String, in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(identifier: "copy-history-item")
      .matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
  }

  private func hover(_ row: XCUIElement) {
    row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).hover()
    row.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)).hover()
  }

  private func capture(_ label: String, _ panel: XCUIElement) {
    let result = XCTAttachment(screenshot: panel.screenshot())
    result.name = label
    result.lifetime = .keepAlways
    add(result)
  }
}
