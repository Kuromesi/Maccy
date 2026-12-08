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
  private let variant = "__HOVER_VARIANT__"
  private let recentName = "明天的会议提纲"
  private let groupName = "内容预览"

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
      downSamples.append(try measure(straight, target: recent.frame, route: "down-from-folder"))
      assertRecentPreview()

      enterGroup()
      hover(member)
      XCTAssertTrue(app.staticTexts["git status --short --branch"].waitForExistence(timeout: 5))
      let back = CGPoint(x: recent.frame.midX, y: recent.frame.midY)
      backSamples.append(try measure(back, target: recent.frame, route: "back-from-member"))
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

  func testRecentToFolderWithSidebarOpen() throws {
    try verifyRecentToFolder(closesSidebar: false)
  }

  func testRecentToFolderWithSidebarClosed() throws {
    try verifyRecentToFolder(closesSidebar: true)
  }

  private func verifyRecentToFolder(closesSidebar: Bool) throws {
    launch()
    let recent = row(recentName)
    let route = closesSidebar ? "sidebar-closed" : "sidebar-open"
    let panel = app.dialogs.firstMatch
    for endsAtEntryEdge in [false, true] {
      hover(recent)
      assertRecentPreview()
      if closesSidebar {
        app.typeKey(" ", modifierFlags: [.control])
        XCTAssertTrue(app.staticTexts[recentName].waitForNonExistence(timeout: 5), app.debugDescription)
        let finished = NSPredicate { _, _ in abs(panel.frame.width - 420) <= 1 }
        XCTAssertEqual(
          XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: finished, object: nil)], timeout: 6),
          .completed, "The standalone panel must finish closing before the measured move")
      }
      let origin = recent.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).screenPoint
      let folder = groupRow.frame
      // Finish just inside the row on the second pass so the rest of the motion stays outside it.
      let target = CGPoint(x: origin.x, y: endsAtEntryEdge ? folder.maxY - 1 : folder.midY)
      let pass = endsAtEntryEdge ? "entry-edge" : "center"
      XCTAssertTrue(folder.contains(target))
      print("QA-FOLDER-ROUTE \(route) \(pass) current=\(CGEvent(source: nil)?.location as Any) origin=\(origin) target=\(target) recent=\(recent.frame) folder=\(folder) panel=\(panel.frame)")
      try measureFolderPresentation(at: target, route: "\(route)-\(pass)")
    }
    capture(closesSidebar ? "06-folder-from-closed-sidebar" : "05-folder-from-open-sidebar")
  }

  func testFirstEntryToSingleTextFolder() throws {
    launch(singleMember: true)
    let recent = row(recentName)
    hover(recent)
    assertRecentPreview()
    let origin = recent.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).screenPoint
    let target = CGPoint(x: origin.x, y: groupRow.frame.midY)
    try measureFolderPresentation(at: target, route: "first-single-member-sidebar-open")
    let member = row("npm run dev")
    XCTAssertTrue(member.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertEqual(app.scrollViews["history-group-members"].buttons.matching(identifier: "copy-history-item").count, 1)
    capture("07-first-single-member-folder")
  }

  private func measureFolderPresentation(at target: CGPoint, route: String) throws {
    let folder = groupRow.frame
    let began = move(to: target)
    let opened = heading.waitForExistence(timeout: 6)
    let events = entries(after: began)
    print("QA-FOLDER-DELIVERY \(route) opened=\(opened) current=\(CGEvent(source: nil)?.location as Any) \(events.map { "\($0.kind):\($0.label)" })")
    if !opened {
      capture("14-missed-folder-first-move")
    }
    XCTAssertTrue(opened, "The first movement must open the folder")
    let samples = events.filter { $0.label == groupName }
    let pointerMoves = events.filter {
      $0.label.hasPrefix("\(NSEvent.EventType.mouseMoved.rawValue),") && ($0.point.map(folder.contains) ?? false)
    }
    let entered = try XCTUnwrap(pointerMoves.first, "No native movement entered \(folder): \(events)")
    let state = try XCTUnwrap(samples.first { $0.kind == "folder-state" }, "\(samples)")
    let highlight = try XCTUnwrap(samples.first { $0.kind == "folder-highlight" }, "\(samples)")
    let sidebar = try XCTUnwrap(samples.first { $0.kind == "folder-sidebar" }, "\(samples)")
    let movesBeforeSelection = pointerMoves.filter { $0.time <= state.time }.count
    let selectionMs = milliseconds(state.time, after: entered.time)
    let highlightMs = milliseconds(highlight.time, after: entered.time)
    let sidebarMs = milliseconds(sidebar.time, after: entered.time)
    print("QA-FOLDER \(variant) \(route) native-moves-in-row=\(pointerMoves.count) native-moves-before-selection=\(movesBeforeSelection) enter→selection=\(selectionMs)ms enter→highlight=\(highlightMs)ms enter→sidebar=\(sidebarMs)ms")
    XCTAssertEqual(movesBeforeSelection, 1, "One movement in the folder must be sufficient to select it")
    XCTAssertGreaterThanOrEqual(selectionMs, 0)
    XCTAssertLessThan(selectionMs, 120)
  }

  func testDiagonalAcrossFolderKeepsOrdinaryPreviewToolbar() throws {
    launch()
    let recent = row(recentName)
    hover(recent)
    assertRecentPreview()
    let edit = app.buttons["edit-item"]
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    let toolbar = CGPoint(x: edit.frame.midX, y: edit.frame.midY)
    let folder = groupRow.frame
    let pinned = row("随手备忘").frame
    XCTAssertLessThan(toolbar.x, folder.minX)
    let start = CGPoint(x: recent.frame.maxX - 35, y: recent.frame.midY)
    move(to: start)
    let began = move(to: toolbar)
    let delivered = NSPredicate { _, _ in
      let points = self.entries(after: began).compactMap(\.point)
      return points.contains(where: folder.contains) && points.contains(where: pinned.contains)
    }
    let received = XCTWaiter.wait(
      for: [XCTNSPredicateExpectation(predicate: delivered, object: nil)], timeout: 4
    )
    let samples = entries(after: began)
    print("QA-TOOLBAR-ROUTE start=\(start) folder=\(folder) pinned=\(pinned) end=\(toolbar) \(samples.map { "\($0.kind):\($0.label)" })")
    XCTAssertEqual(received, .completed, "A native movement must cross both the folder and the pinned row")
    let crossing = try XCTUnwrap(samples.compactMap(\.point).first(where: folder.contains),
                                 "No native event crossed the folder: \(samples)")
    let pinnedCrossing = try XCTUnwrap(samples.compactMap(\.point).first(where: pinned.contains),
                                       "No native event crossed the pinned row: \(samples)")
    XCTAssertTrue(samples.contains {
      ($0.kind == "folder-enter" && $0.label == groupName)
        || ($0.kind == "folder-hover-edge" && $0.label == "\(groupName)=true")
    })
    XCTAssertFalse(samples.contains { $0.kind == "folder-state" })
    XCTAssertFalse(samples.contains { $0.kind == "state" && $0.label == "随手备忘" })
    assertRecentPreview()
    XCTAssertTrue(edit.isEnabled && edit.isHittable)
    print("QA-TOOLBAR \(variant) start=\(start) folder-crossing=\(crossing) pinned-crossing=\(pinnedCrossing) toolbar=\(toolbar)")
    capture("04-recent-preview-toolbar")
    coordinate(at: toolbar).click()
    let editor = app.textFields.matching(NSPredicate(format: "value == %@", recentName)).firstMatch
    XCTAssertTrue(editor.waitForExistence(timeout: 6), app.debugDescription)
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
  }

  private func measure(_ destination: CGPoint, target: CGRect, route: String) throws -> Double {
    let started = move(to: destination)
    let deadline = DispatchTime.now().uptimeNanoseconds + 1_500_000_000
    var entry: Entry?
    var state: Entry?
    var highlight: Entry?
    var sidebar: Entry?

    while DispatchTime.now().uptimeNanoseconds < deadline {
      let samples = entries(after: started)
      entry = samples.first { $0.kind == "enter" }
      state = samples.first { $0.kind == "state" && $0.label == recentName }
      highlight = samples.first { $0.kind == "highlight" && $0.label.hasPrefix(recentName) }
      sidebar = samples.first { $0.kind == "sidebar" && $0.label == recentName }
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
    if variant == "baseline" {
      XCTAssertGreaterThan(deliveryState, 240)
      XCTAssertLessThan(deliveryState, 800)
    } else {
      XCTAssertLessThan(deliveryState, 120)
    }
    return deliveryState
  }

  private func diagonalEntry(to title: String, groupOnRight: Bool) throws {
    enterGroup()
    let folder = groupRow.frame
    let members = app.scrollViews["history-group-members"]
    let target = row(title)
    let panel = app.dialogs.firstMatch
    XCTAssertTrue(target.waitForExistence(timeout: 6), app.debugDescription)
    let panelFrame = panel.frame
    let initialViewport = members.frame
    let initialTarget = target.frame
    let recentFrame = row(recentName).frame
    print("QA-DIAGONAL-LAYOUT \(title) panel=\(panelFrame) viewport=\(initialViewport) row=\(initialTarget)")
    XCTAssertLessThanOrEqual(initialTarget.height, initialViewport.height + 1)
    if !initialViewport.insetBy(dx: -1, dy: -1).contains(initialTarget) {
      capture("15-sidebar-image-before-scroll")
      // Expose the member with a real wheel gesture and keep the original diagonal path.
      let pointer = members.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.6))
      pointer.scroll(byDeltaX: 0, deltaY: -120)
      let visible = NSPredicate { _, _ in members.frame.insetBy(dx: -1, dy: -1).contains(target.frame) }
      XCTAssertEqual(
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)], timeout: 4),
        .completed, "The clipped member must be reachable by scrolling. \(app.debugDescription)"
      )
      XCTAssertTrue(heading.exists)
      XCTAssertEqual(panel.frame, panelFrame)
      XCTAssertEqual(row(recentName).frame, recentFrame)
      print("QA-DIAGONAL-LAYOUT after-scroll \(title) viewport=\(members.frame) row=\(target.frame)")
      capture("16-sidebar-image-after-scroll")
    }
    let viewport = members.frame
    XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(target.frame))
    if groupOnRight {
      XCTAssertLessThan(viewport.maxX, folder.minX)
    } else {
      XCTAssertGreaterThan(viewport.minX, folder.maxX)
    }

    let start = CGPoint(x: folder.midX + (groupOnRight ? 95 : -95), y: groupOnRight ? folder.midY : folder.maxY - 2)
    let end = CGPoint(x: target.frame.midX, y: target.frame.midY)
    XCTAssertTrue(folder.contains(start))
    XCTAssertTrue(viewport.contains(end))
    let steps = (1...14).map { step in
      let fraction = CGFloat(step) / 14
      return CGPoint(x: start.x + fraction * (end.x - start.x), y: start.y + fraction * (end.y - start.y))
    }
    let historyRows = [row(recentName).frame, row("待复核的设计稿").frame, row("本周发布清单").frame]
    let crossing = try XCTUnwrap(steps.firstIndex { point in historyRows.contains { $0.contains(point) } },
                                 "The pointer must cross ordinary history on its way into the sidebar")
    XCTAssertGreaterThan(abs(end.x - start.x), abs(end.y - start.y))
    print("QA-DIAGONAL-CONFIG \(variant) start=\(start) end=\(end) folder=\(folder) viewport=\(viewport) recent rows=\(historyRows)")
    let pencil = app.buttons["history-item-rename"]
    let activated = NSPredicate { _, _ in self.groupRow.isSelected }
    var crossed: CGPoint?
    var samples: [Entry] = []
    for _ in 0..<3 {
      move(to: start)
      XCTAssertEqual(
        XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: activated, object: nil)], timeout: 5),
        .completed, "The pointer path starts on the selected folder")
      XCTAssertTrue(viewport.insetBy(dx: -1, dy: -1).contains(target.frame))
      let started = move(to: end)
      XCTAssertTrue(pencil.waitForExistence(timeout: 5), app.debugDescription)
      XCTAssertTrue(heading.exists)
      XCTAssertTrue(target.frame.insetBy(dx: -1, dy: -1).contains(pencil.frame))
      samples = entries(after: started)
      XCTAssertFalse(samples.contains { $0.kind == "state" && historyRowsLabels.contains($0.label) })
      crossed = samples.compactMap(\.point).first { point in historyRows.contains { $0.contains(point) } }
      if crossed != nil { break }
    }
    let actualCrossing = try XCTUnwrap(crossed, "The native input coalesced all intermediate events: \(samples)")
    print("QA-DIAGONAL \(variant) \(groupOnRight ? "left" : "right") \(title) start=\(start) planned-crossing=\(steps[crossing]) native-crossing=\(actualCrossing) end=\(end)")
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
