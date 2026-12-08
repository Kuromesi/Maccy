import AppKit
import XCTest

@MainActor
final class GroupSidebarQA: XCTestCase {
  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("org.maccy.GroupSidebarQA"))
  private let commands = "常用命令"
  private let links = "工作链接"
  private let notes = "项目备忘"
  private let commandAlias = "查看工作区状态"
  private let oldestCommand = "查看全部远程分支"
  private let original = "git status --short"
  private let recentTitle = "明天的会议提纲"
  private let pinTitle = "随手备忘"

  override func tearDown() async throws {
    app.terminate()
    try await super.tearDown()
  }

  func testHoverSwitchesOnlyTheSidebar() {
    launch()
    let panel = app.dialogs.firstMatch
    let recent = row(recentTitle)
    XCTAssertTrue(recent.waitForExistence(timeout: 8), app.debugDescription)
    let rightRows = [row(pinTitle), folder(commands), folder(links), folder(notes), recent]
    let originalFrames = rightRows.map(\.frame)
    XCTAssertLessThan(originalFrames[0].midY, originalFrames[1].midY)
    XCTAssertLessThan(originalFrames[1].midY, originalFrames[4].midY)
    XCTAssertFalse(row(commandAlias).exists)

    let worktree = showFolder(commands, member: commandAlias)
    XCTAssertTrue(row("查看最近提交").exists)
    XCTAssertTrue(row("查看当前分支").exists)
    XCTAssertFalse(row("团队开发手册").exists)
    assertRightFrames(rightRows, originalFrames)
    XCTAssertEqual(app.buttons.matching(identifier: "copy-history-item")
      .matching(NSPredicate(format: "label BEGINSWITH %@", commandAlias)).count, 1)
    XCTAssertLessThan(worktree.frame.maxX, recent.frame.minX)
    capture("01-folder-commands", panel)

    let handbook = showFolder(links, member: "团队开发手册")
    XCTAssertFalse(worktree.exists)
    XCTAssertLessThan(handbook.frame.maxX, recent.frame.minX)
    assertRightFrames(rightRows, originalFrames)
    capture("02-folder-links", panel)

    _ = showFolder(notes, member: "发版核对表")
    assertRightFrames(rightRows, originalFrames)
    _ = showFolder(commands, member: commandAlias)
    assertRightFrames(rightRows, originalFrames)
  }

  func testRenameAndCopyFromTheSidebar() {
    launch()
    let panel = app.dialogs.firstMatch
    let command = showFolder(commands, member: commandAlias)
    hover(command)
    let preview = element("history-group-member-preview")
    let raw = preview.staticTexts[original]
    XCTAssertTrue(raw.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(row("查看最近提交").isHittable)
    XCTAssertLessThan(raw.frame.maxX, row(recentTitle).frame.minX)
    capture("03-sidebar-original", panel)

    let rename = app.buttons["history-item-rename"]
    XCTAssertTrue(rename.waitForExistence(timeout: 6), app.debugDescription)
    let icon = rename.frame
    XCTAssertTrue(command.frame.insetBy(dx: -1, dy: -1).contains(icon))
    let panelFrame = panel.frame
    let pencil = panel.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: icon.midX - panelFrame.minX, dy: icon.midY - panelFrame.minY))
    // Click the painted pencil without XCTest auto-scrolling its enclosing ScrollView.
    pencil.hover()
    pencil.click()
    let title = app.textFields["history-item-title"]
    XCTAssertTrue(title.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertEqual(title.value as? String, commandAlias)
    title.typeKey("a", modifierFlags: [.command])
    let alias = "Working tree status"
    title.typeText(alias)
    app.buttons["history-item-save"].click()

    let renamed = row(alias)
    XCTAssertTrue(renamed.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertFalse(command.exists)
    hover(renamed)
    XCTAssertTrue(raw.waitForExistence(timeout: 6), app.debugDescription)
    capture("04-sidebar-renamed", panel)

    board.clearContents()
    renamed.click()
    waitForClipboard(original)
    XCTAssertTrue(panel.waitForNonExistence(timeout: 6))
  }

  func testNarrowScreenKeepsTheSidebarAndLatestCopyReachable() throws {
    launch("crowded")
    let panel = app.dialogs.firstMatch
    let latest = row(recentTitle)
    XCTAssertTrue(latest.waitForExistence(timeout: 8), app.debugDescription)

    let command = showFolder(commands, member: commandAlias)
    let viewport = app.scrollViews["history-group-members"]
    XCTAssertTrue(viewport.waitForExistence(timeout: 6), app.debugDescription)
    let last = row(oldestCommand)
    let beforeScroll = latest.frame
    XCTAssertLessThan(viewport.frame.maxX, beforeScroll.minX)
    XCTAssertTrue(viewport.frame.insetBy(dx: -1, dy: -1).contains(command.frame))
    XCTAssertFalse(last.exists && viewport.frame.insetBy(dx: -1, dy: -1).contains(last.frame))

    let screen = try XCTUnwrap(NSScreen.main)
    let visible = screen.visibleFrame
    let available = CGRect(
      x: visible.minX - screen.frame.minX, y: screen.frame.maxY - visible.maxY,
      width: visible.width, height: visible.height
    )
    print("QA-SIDEBAR display=\(screen.frame) visible=\(available) panel=\(panel.frame) latest=\(beforeScroll)")
    XCTAssertTrue(available.insetBy(dx: -2, dy: -2).contains(panel.frame))
    XCTAssertTrue(latest.isHittable)
    XCTAssertTrue(panel.frame.insetBy(dx: -1, dy: -1).contains(beforeScroll))
    capture("05-narrow-window", panel)

    let scrollTarget = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    scrollTarget.scroll(byDeltaX: 0, deltaY: -620)
    let reachedLast = NSPredicate { _, _ in
      last.exists && viewport.frame.insetBy(dx: -1, dy: -1).contains(last.frame)
    }
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: reachedLast, object: nil)], timeout: 6),
      .completed, "The last member must scroll into the left viewport"
    )
    assertRightFrames([latest], [beforeScroll])
    XCTAssertTrue(latest.isHittable)

    board.clearContents()
    app.typeKey("1", modifierFlags: [.command])
    waitForClipboard(recentTitle)
    XCTAssertTrue(panel.waitForNonExistence(timeout: 6))
  }

  private func launch(_ size: String? = nil) {
    continueAfterFailure = false
    app.launchArguments = [
      "enable-testing", "group-sidebar-fixture", "-AppleLanguages", "(zh-Hans)", "-AppleInterfaceStyle", "Dark"
    ] + (size.map { [$0] } ?? [])
    app.launch()
  }

  private func showFolder(_ name: String, member: String) -> XCUIElement {
    hover(folder(name))
    let heading = app.descendants(matching: .any).matching(identifier: "group-preview-name")
      .matching(NSPredicate(format: "label == %@ OR value == %@", name, name)).firstMatch
    XCTAssertTrue(heading.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(element("history-group-sidebar").exists)
    let member = row(member)
    XCTAssertTrue(member.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(member.isHittable)
    return member
  }

  private func folder(_ name: String) -> XCUIElement {
    app.buttons.matching(identifier: "history-group-row")
      .matching(NSPredicate(format: "label == %@", name)).firstMatch
  }

  private func row(_ title: String) -> XCUIElement {
    app.buttons.matching(identifier: "copy-history-item")
      .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).firstMatch
  }

  private func element(_ identifier: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: identifier).firstMatch
  }

  private func hover(_ element: XCUIElement) {
    XCTAssertTrue(element.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(element.isHittable, element.debugDescription)
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.45)).hover()
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.55)).hover()
  }

  private func assertRightFrames(_ rows: [XCUIElement], _ original: [CGRect]) {
    for (row, reference) in zip(rows, original) {
      XCTAssertTrue(row.isHittable, row.debugDescription)
      let now = row.frame
      print("QA-SIDEBAR right row '\(row.label)' before=\(reference) after=\(now)")
      XCTAssertEqual(now.minX, reference.minX, accuracy: 1)
      XCTAssertEqual(now.minY, reference.minY, accuracy: 1)
      XCTAssertEqual(now.width, reference.width, accuracy: 1)
      XCTAssertEqual(now.height, reference.height, accuracy: 1)
    }
  }

  private func waitForClipboard(_ text: String) {
    let copied = NSPredicate { _, _ in self.board.string(forType: .string) == text }
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: copied, object: nil)], timeout: 5),
      .completed, "Unexpected pasteboard text: \(board.string(forType: .string) ?? "<empty>")"
    )
  }

  private func capture(_ label: String, _ panel: XCUIElement) {
    let attachment = XCTAttachment(screenshot: panel.screenshot())
    attachment.name = label
    attachment.lifetime = .keepAlways
    add(attachment)
  }
}
