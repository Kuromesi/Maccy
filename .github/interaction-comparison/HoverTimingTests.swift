import AppKit
import XCTest

@MainActor
final class GroupHoverTimingQA: XCTestCase {
  private struct Entry {
    let time: UInt64
    let kind: String
    let label: String
  }

  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("org.maccy.GroupHoverTiming"))
  private let variant = "__HOVER_VARIANT__"
  private let recentName = "明天的会议提纲"
  private let groupName = "内容预览"
  private var eventMarker: Int64 = 730_000

  override func tearDown() async throws {
    app.terminate()
    try await super.tearDown()
  }

  func testSingleMoveToRecentFromFolderAndMember() throws {
    launch()
    let folder = groupRow
    let recent = row(recentName)
    let member = row("查看分支状态")
    var downSamples: [Double] = []
    var backSamples: [Double] = []

    for _ in 0..<3 {
      enterGroup()
      let folderPointer = folder.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).screenPoint
      let straight = CGPoint(x: folderPointer.x, y: recent.frame.midY)
      downSamples.append(try measure(straight, route: "down-from-folder"))
      assertRecentPreview()

      enterGroup()
      hover(member)
      XCTAssertTrue(app.staticTexts["git status --short --branch"].waitForExistence(timeout: 5))
      let back = CGPoint(x: recent.frame.midX, y: recent.frame.midY)
      backSamples.append(try measure(back, route: "back-from-member"))
      assertRecentPreview()
    }

    print("QA-HOVER-SUMMARY \(variant) down-state-ms=\(downSamples) return-state-ms=\(backSamples)")
    capture("01-recent-preview-after-one-move")
  }

  func testDiagonalToImageInLeftSidebarAndRename() throws {
    launch()
    try diagonalEntry(to: "颜色样张", groupOnRight: true)
    XCTAssertTrue(originalPane.staticTexts["原文"].waitForExistence(timeout: 5), app.debugDescription)
    capture("02-left-diagonal-image")
    clickPencil(of: row("颜色样张"), expectedTitle: "颜色样张")
  }

  func testDiagonalToTextInRightSidebarAndRename() throws {
    launch(opensRight: true)
    try diagonalEntry(to: "npm run dev", groupOnRight: false)
    XCTAssertTrue(originalPane.waitForNonExistence(timeout: 5), app.debugDescription)
    capture("03-right-diagonal-text")
    clickPencil(of: row("npm run dev"), expectedTitle: "npm run dev")
  }

  private func measure(_ destination: CGPoint, route: String) throws -> Double {
    let posted = try move(to: destination)
    let token = String(eventMarker) + ","
    let deadline = posted + 1_500_000_000
    var received: Entry?
    var state: Entry?
    var highlight: Entry?
    var sidebar: Entry?

    while DispatchTime.now().uptimeNanoseconds < deadline {
      let samples = entries(after: posted)
      received = samples.first { $0.kind == "receipt" && $0.label.hasPrefix(token) }
      state = samples.first { $0.kind == "state" && $0.label == recentName }
      highlight = samples.first { $0.kind == "highlight" && $0.label.hasPrefix(recentName) }
      sidebar = samples.first { $0.kind == "sidebar" && $0.label == recentName }
      if received != nil && state != nil && highlight != nil && sidebar != nil { break }
      Thread.sleep(forTimeInterval: 0.004)
    }

    let delivered = try XCTUnwrap(received, "Tagged mouseMoved was not received: \(entries(after: posted))")
    let selected = try XCTUnwrap(state, "Selection never changed: \(entries(after: posted))")
    let shown = try XCTUnwrap(highlight, "The recent row did not highlight: \(entries(after: posted))")
    let updated = try XCTUnwrap(sidebar, "The preview did not switch: \(entries(after: posted))")

    let totalState = milliseconds(selected.time, after: posted)
    let deliveryState = milliseconds(selected.time, after: delivered.time)
    let deliveryHighlight = milliseconds(shown.time, after: delivered.time)
    let deliverySidebar = milliseconds(updated.time, after: delivered.time)
    print("QA-HOVER \(variant) \(route) delivered=\(delivered.label) post→delivery=\(milliseconds(delivered.time, after: posted))ms post→selection=\(totalState)ms delivery→selection=\(deliveryState)ms delivery→highlight=\(deliveryHighlight)ms delivery→sidebar=\(deliverySidebar)ms")

    if variant == "baseline" {
      XCTAssertGreaterThan(deliveryState, 240)
      XCTAssertLessThan(deliveryState, 800)
    } else {
      XCTAssertLessThan(deliveryState, 120)
      XCTAssertLessThan(deliveryHighlight, 160)
      XCTAssertLessThan(deliverySidebar, 160)
    }
    return deliveryState
  }

  private func diagonalEntry(to title: String, groupOnRight: Bool) throws {
    enterGroup()
    let folder = groupRow.frame
    let viewport = app.scrollViews["history-group-members"].frame
    let target = row(title)
    XCTAssertTrue(target.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(target.frame))
    if groupOnRight {
      XCTAssertLessThan(viewport.maxX, folder.minX)
    } else {
      XCTAssertGreaterThan(viewport.minX, folder.maxX)
    }

    let start = CGPoint(x: folder.midX + (groupOnRight ? 95 : -95), y: folder.midY)
    let end = CGPoint(x: target.frame.midX, y: target.frame.midY)
    let steps = (1...14).map { step in
      let fraction = CGFloat(step) / 14
      return CGPoint(x: start.x + fraction * (end.x - start.x), y: start.y + fraction * (end.y - start.y))
    }
    let historyRows = [row(recentName).frame, row("待复核的设计稿").frame, row("本周发布清单").frame]
    let crossing = try XCTUnwrap(steps.firstIndex { point in historyRows.contains { $0.contains(point) } },
                                 "The pointer must cross ordinary history on its way into the sidebar")
    XCTAssertGreaterThan(abs(end.x - start.x), abs(end.y - start.y))
    let started = try move(to: start)
    Thread.sleep(forTimeInterval: 0.025)
    var crossingMarker: Int64 = 0
    for (index, point) in steps.enumerated() {
      _ = try move(to: point)
      if index == crossing { crossingMarker = eventMarker }
      Thread.sleep(forTimeInterval: index == crossing ? 0.075 : 0.012)
    }

    let pencil = app.buttons["history-item-rename"]
    XCTAssertTrue(pencil.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(heading.exists)
    XCTAssertTrue(target.frame.insetBy(dx: -1, dy: -1).contains(pencil.frame))
    let samples = entries(after: started)
    XCTAssertTrue(samples.contains { $0.kind == "receipt" && $0.label.hasPrefix(String(crossingMarker) + ",") })
    XCTAssertFalse(samples.contains { $0.kind == "state" && historyRowsLabels.contains($0.label) })
    print("QA-DIAGONAL \(variant) \(groupOnRight ? "left" : "right") \(title) start=\(start) crossing=\(steps[crossing]) end=\(end)")
  }

  private var historyRowsLabels: [String] {
    [recentName, "待复核的设计稿", "本周发布清单"]
  }

  private func entries(after start: UInt64) -> [Entry] {
    (board.string(forType: .string) ?? "").split(separator: "\n").compactMap { line in
      let values = line.split(separator: "\t", maxSplits: 2)
      guard values.count == 3, let timestamp = UInt64(values[0]), timestamp >= start else { return nil }
      return Entry(time: timestamp, kind: String(values[1]), label: String(values[2]))
    }
  }

  private func milliseconds(_ time: UInt64, after origin: UInt64) -> Double {
    (Double(time) - Double(origin)) / 1_000_000
  }

  @discardableResult
  private func move(to point: CGPoint) throws -> UInt64 {
    let event = try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                      mouseCursorPosition: point, mouseButton: .left))
    eventMarker += 1
    event.setIntegerValueField(.eventSourceUserData, value: eventMarker)
    let posted = DispatchTime.now().uptimeNanoseconds
    event.timestamp = posted
    event.post(tap: .cghidEventTap)
    return posted
  }

  private var groupRow: XCUIElement {
    app.buttons.matching(identifier: "history-group-row")
      .matching(NSPredicate(format: "label == %@", groupName)).firstMatch
  }

  private var heading: XCUIElement {
    app.descendants(matching: .any).matching(identifier: "group-preview-name")
      .matching(NSPredicate(format: "label == %@ OR value == %@", groupName, groupName)).firstMatch
  }

  private var originalPane: XCUIElement {
    app.descendants(matching: .any).matching(identifier: "history-group-member-preview").firstMatch
  }

  private func row(_ title: String) -> XCUIElement {
    app.buttons.matching(identifier: "copy-history-item")
      .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).firstMatch
  }

  private func launch(opensRight: Bool = false) {
    continueAfterFailure = false
    app.launchArguments = [
      "enable-testing", "group-sidebar-fixture", "hover-timing", "-AppleLanguages", "(zh-Hans)",
      "-AppleInterfaceStyle", "Dark"
    ] + (opensRight ? ["timing-right"] : [])
    app.launch()
  }

  private func enterGroup() {
    hover(groupRow)
    XCTAssertTrue(heading.waitForExistence(timeout: 6), app.debugDescription)
  }

  private func hover(_ element: XCUIElement) {
    XCTAssertTrue(element.waitForExistence(timeout: 6), app.debugDescription)
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.45)).hover()
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).hover()
  }

  private func assertRecentPreview() {
    XCTAssertTrue(app.staticTexts[recentName].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(heading.exists)
  }

  private func clickPencil(of member: XCUIElement, expectedTitle: String) {
    let pencil = app.buttons["history-item-rename"]
    let icon = pencil.frame
    XCTAssertTrue(member.frame.insetBy(dx: -1, dy: -1).contains(icon))
    let panel = app.dialogs.firstMatch
    let origin = panel.frame.origin
    let cursor = panel.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: icon.midX - origin.x, dy: icon.midY - origin.y))
    cursor.hover()
    cursor.click()
    let name = app.textFields["history-item-title"]
    XCTAssertTrue(name.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertEqual(name.value as? String, expectedTitle)
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(name.waitForNonExistence(timeout: 5))
  }

  private func capture(_ label: String) {
    let attachment = XCTAttachment(screenshot: app.dialogs.firstMatch.screenshot())
    attachment.name = label
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
