import AppKit
import XCTest

@MainActor
final class GroupHoverTimingQA: XCTestCase {
  private struct Entry {
    let time: UInt64
    let kind: String
    let label: String

    var point: CGPoint? {
      guard kind == "receipt" else { return nil }
      let values = label.split(separator: ",")
      guard values.count == 3, let x = Double(values[1]), let y = Double(values[2]) else { return nil }
      return CGPoint(x: x, y: y)
    }
  }

  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("org.maccy.GroupHoverTiming"))
  private let variant = "build90"
  private let recentName = "明天的会议提纲"
  private let groupName = "内容预览"

  override func tearDown() async throws {
    app.terminate()
    try await super.tearDown()
  }

  func testHoverAndMemberMenu() throws {
    launch()
    enterGroup()
    let upperName = "查看最新提交 50"
    let lowerName = "查看最新提交 49"
    let upper = row(upperName)
    let lower = row(lowerName)
    hover(upper)
    XCTAssertTrue(upper.isSelected)
    let members = app.scrollViews["history-group-members"].frame
    let upperFrame = upper.frame
    let lowerFrame = lower.frame
    XCTAssertTrue(members.contains(upperFrame) && members.contains(lowerFrame))
    XCTAssertGreaterThan(lowerFrame.midY, upperFrame.midY)
    let x = upperFrame.midX
    let upperPoint = CGPoint(x: x, y: upperFrame.midY)
    let lowerPoint = CGPoint(x: x, y: lowerFrame.midY)
    var down: [Double] = []
    var up: [Double] = []

    for _ in 0..<3 {
      down.append(try measure(lowerPoint, target: lowerFrame, route: "member-down", title: lowerName))
      XCTAssertTrue(lower.isSelected)
      up.append(try measure(upperPoint, target: upperFrame, route: "member-up", title: upperName))
      XCTAssertTrue(upper.isSelected)
    }

    XCTAssertTrue(originalPane.staticTexts["git log --oneline -50"].waitForExistence(timeout: 5))

    print("QA-NATIVE-MEMBERS down-ms=\(down) up-ms=\(up)")
    capture("01-members")
    let other = app.buttons.matching(identifier: "history-group-row").matching(NSPredicate(format: "label == %@", "工作链接")).firstMatch
    let original = groupRow
    for (target,name) in [(other, "工作链接"), (original, groupName)] {
      let start = move(to: CGPoint(x: target.frame.midX, y: target.frame.midY))
      let head = app.descendants(matching: .any).matching(identifier: "group-preview-name")
        .matching(NSPredicate(format: "label == %@ OR value == %@", name, name)).firstMatch
      XCTAssertTrue(head.waitForExistence(timeout: 4), app.debugDescription)
      let samples = entries(after: start)
      if let enter = samples.first(where: { $0.kind == "folder-enter" && $0.label == name }),
         let state = samples.first(where: { $0.kind == "folder-state" && $0.label == name }),
         let pane = samples.first(where: { $0.kind == "folder-sidebar" && $0.label == name }) {
        print("QA-NATIVE-FOLDER \(name) state-ms=\(milliseconds(state.time,after:enter.time)) sidebar-ms=\(milliseconds(pane.time,after:enter.time))")
      }
    }
    hover(lower)
    let menu = app.descendants(matching: .any).matching(identifier: "history-member-actions").firstMatch
    XCTAssertTrue(menu.waitForExistence(timeout: 4), app.debugDescription)
    XCTAssertTrue(lower.frame.insetBy(dx: -2,dy: -2).contains(menu.frame))
    coordinate(at:CGPoint(x:menu.frame.midX,y:menu.frame.midY)).click()
    let rename = app.menuItems["重命名…"].firstMatch
    XCTAssertTrue(rename.waitForExistence(timeout: 4), app.debugDescription)
    capture("02-member-actions")
    rename.click()
    let field = app.textFields["history-item-title"]
    XCTAssertTrue(field.waitForExistence(timeout: 5),app.debugDescription)
    XCTAssertEqual(field.value as? String,lowerName)
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
  }

  private func measure(
    _ destination: CGPoint, target: CGRect, route: String, title: String? = nil
  ) throws -> Double {
    let rowTitle = title ?? recentName
    let started = move(to: destination)
    let deadline = DispatchTime.now().uptimeNanoseconds + 1_500_000_000
    var entry: Entry?
    var state: Entry?
    var highlight: Entry?
    var sidebar: Entry?

    while DispatchTime.now().uptimeNanoseconds < deadline {
      let samples = entries(after: started)
      entry = samples.first { $0.kind == "enter" && $0.label == rowTitle }
      state = samples.first { $0.kind == "state" && $0.label == rowTitle }
      highlight = samples.first { $0.kind == "highlight" && $0.label.hasPrefix(rowTitle) }
      sidebar = samples.first { $0.kind == "sidebar" && $0.label == rowTitle }
      if entry != nil && state != nil && highlight != nil && sidebar != nil { break }
      Thread.sleep(forTimeInterval: 0.004)
    }

    let samples = entries(after: started)
    let entered = try XCTUnwrap(entry, "The recent row did not receive a native hover: \(samples)")
    let selected = try XCTUnwrap(state, "Selection never changed: \(samples)")
    let shown = try XCTUnwrap(highlight, "The recent row did not highlight: \(samples)")
    let updated = try XCTUnwrap(sidebar, "The preview did not switch: \(samples)")

    let deliveryState = milliseconds(selected.time, after: entered.time)
    let deliveryHighlight = milliseconds(shown.time, after: entered.time)
    let deliverySidebar = milliseconds(updated.time, after: entered.time)
    let count = samples.filter { $0.point.map(target.contains) ?? false }.count
    print("QA-HOVER \(variant) \(route) native-events-in-row=\(count) enter→selection=\(deliveryState)ms enter→highlight=\(deliveryHighlight)ms enter→sidebar=\(deliverySidebar)ms")

    XCTAssertGreaterThanOrEqual(deliveryState, 0)
    if title == nil {
      if variant == "baseline" {
        XCTAssertGreaterThan(deliveryState, 240)
        XCTAssertLessThan(deliveryState, 800)
      } else {
        XCTAssertLessThan(deliveryState, 120)
      }
    }
    return deliveryState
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
  private func move(to point: CGPoint) -> UInt64 {
    let target = coordinate(at: point)
    let started = DispatchTime.now().uptimeNanoseconds
    target.hover()
    return started
  }

  private func coordinate(at point: CGPoint) -> XCUICoordinate {
    let panel = app.dialogs.firstMatch
    let origin = panel.frame.origin
    return panel.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: point.x - origin.x, dy: point.y - origin.y))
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

  private func launch(opensRight: Bool = false, singleMember: Bool = false) {
    continueAfterFailure = false
    app.launchArguments = [
      "enable-testing", "group-sidebar-fixture", "hover-timing", "-AppleLanguages", "(zh-Hans)",
      "-AppleInterfaceStyle", "Dark"
    ] + (opensRight ? ["timing-right"] : []) + (singleMember ? ["single-member"] : [])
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

  private func capture(_ label: String) {
    let attachment = XCTAttachment(screenshot: app.dialogs.firstMatch.screenshot())
    attachment.name = label
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
