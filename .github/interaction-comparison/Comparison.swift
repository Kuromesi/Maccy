import AppKit
import ImageIO
import Vision
import XCTest

@MainActor
final class GroupSidebarQA: XCTestCase {
  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("org.maccy.GroupSidebarQA"))
  private let commands = "常用命令"
  private let links = "工作链接"
  private let notes = "项目备忘"
  private let commandAlias = "查看工作区状态"
  private let denseGroup = "常用命令 · 部署发布、线上巡检、回滚核对与跨项目协作手册"
  private let oldestCommand = "查看全部远程分支及各环境发布候选分支的跟踪状态并核对命名"
  private let oldestOriginal = "git branch --remotes"
  private let lastFolder = "高频资料归档"
  private let longOriginal = "Deploy checklist: confirm build version and owner before release. MIDDLEPROBE verify rollback steps before publishing the final changelog."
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
    XCTAssertFalse(app.buttons["history-group-section"].exists)
    XCTAssertFalse(app.staticTexts["分组"].exists)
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

  func testOriginalPreviewMatchesTheSelectedContent() throws {
    launch("preview-variants")
    let panel = app.dialogs.firstMatch
    let preview = element("history-group-member-preview")
    let short = showFolder("内容预览", member: "npm run dev")

    let alias = row("查看分支状态")
    hover(alias)
    XCTAssertTrue(preview.staticTexts["git status --short --branch"].waitForExistence(timeout: 6), app.debugDescription)
    let shortFrame = short.frame

    hover(short)
    let pencil = app.buttons["history-item-rename"]
    XCTAssertTrue(pencil.waitForExistence(timeout: 6))
    XCTAssertTrue(shortFrame.insetBy(dx: -1, dy: -1).contains(pencil.frame))
    XCTAssertTrue(preview.waitForNonExistence(timeout: 6), app.debugDescription)
    XCTAssertEqual(short.frame, shortFrame)
    capture("05-short-original-shown-once", panel)

    let long = row(longOriginal)
    let viewport = app.scrollViews["history-group-members"]
    let bounds = viewport.frame
    let longRow = long.frame
    let point = viewport.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: 76, dy: longRow.midY - bounds.minY))
    XCTAssertTrue(bounds.contains(point.screenPoint))
    point.hover()
    let fullText = preview.staticTexts.matching(
      NSPredicate(format: "label == %@ OR value == %@", longOriginal, longOriginal)
    ).firstMatch
    XCTAssertTrue(fullText.waitForExistence(timeout: 6), app.debugDescription)
    let selectedRow = long.frame
    let selectedViewport = viewport.frame
    let followUp = long.coordinate(withNormalizedOffset: CGVector(dx: 0.60, dy: 0.55))
    print("QA-ORIGINAL before=\(longRow) after=\(selectedRow) viewport before=\(bounds) after=\(selectedViewport) first=\(point.screenPoint) second=\(followUp.screenPoint)")
    XCTAssertTrue(selectedViewport.insetBy(dx: -1, dy: -1).contains(selectedRow))
    XCTAssertEqual(selectedRow.minX, longRow.minX, accuracy: 1)
    XCTAssertEqual(selectedRow.width, longRow.width, accuracy: 1)
    XCTAssertTrue(selectedViewport.contains(followUp.screenPoint))
    followUp.hover()
    XCTAssertTrue(heading("内容预览").exists)
    XCTAssertTrue(fullText.waitForExistence(timeout: 6), app.debugDescription)
    capture("06-untruncated-original", panel)
    let cropped = try visibleText(in: viewport)
    XCTAssertTrue(cropped.localizedCaseInsensitiveContains("Deploy"), cropped)
    XCTAssertFalse(cropped.localizedCaseInsensitiveContains("MIDDLEPROBE"), cropped)
  }

  func testImageUsesOriginalPreview() throws {
    launch("preview-variants")
    let panel = app.dialogs.firstMatch
    let sample = showFolder("内容预览", member: "颜色样张")
    hover(sample)
    let preview = element("history-group-member-preview")
    XCTAssertTrue(preview.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(preview.staticTexts["原文"].exists)
    capture("07-image-original", panel)
    let picture = preview.screenshot().pngRepresentation
    XCTAssertGreaterThan(try tealPixelCount(in: picture), 100, "The preview must draw the actual sample image")
  }

  func testNarrowScreenWith24FoldersAnd40Members() throws {
    launch("crowded")
    let panel = app.dialogs.firstMatch
    let latest = row(recentTitle)
    XCTAssertTrue(latest.waitForExistence(timeout: 8), app.debugDescription)

    let command = showFolder(denseGroup, member: commandAlias)
    let viewport = app.scrollViews["history-group-members"]
    XCTAssertTrue(viewport.waitForExistence(timeout: 6), app.debugDescription)
    let main = app.scrollViews["history-scroll-view"]
    XCTAssertTrue(main.exists, app.debugDescription)
    let name = heading(denseGroup)
    let nameFrame = name.frame
    XCTAssertGreaterThan(nameFrame.height, 25, "The long folder name should wrap")
    XCTAssertLessThanOrEqual(nameFrame.maxY, viewport.frame.minY + 1)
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
    capture("08-crowded-first-members", panel)

    scroll(viewport, to: last, deltaY: -1700)
    XCTAssertEqual(name.frame, nameFrame, "The complete group name should remain visible above the scrolled list")
    assertRightFrames([latest], [beforeScroll])
    hover(last)
    let original = element("history-group-member-preview").staticTexts[oldestOriginal]
    XCTAssertTrue(original.waitForExistence(timeout: 6), app.debugDescription)
    capture("09-crowded-last-member", panel)

    scroll(viewport, to: command, deltaY: 1700)
    XCTAssertEqual(name.frame, nameFrame)
    assertRightFrames([latest], [beforeScroll])
    scroll(viewport, to: last, deltaY: -1700)

    let archiveFolder = folder(lastFolder)
    scroll(main, to: archiveFolder, deltaY: -90, steps: 8, above: latest)
    XCTAssertEqual(name.frame, nameFrame)
    XCTAssertTrue(last.exists && viewport.frame.insetBy(dx: -1, dy: -1).contains(last.frame))
    _ = showFolder(lastFolder, member: "发布归档索引")
    XCTAssertFalse(last.exists)
    XCTAssertTrue(latest.isHittable)
    capture("10-crowded-last-folder", panel)

    scroll(main, to: folder(links), deltaY: 1800, above: latest)
    _ = showFolder(denseGroup, member: commandAlias)
    XCTAssertFalse(row("发布归档索引").exists)
    XCTAssertFalse(last.exists && viewport.frame.insetBy(dx: -1, dy: -1).contains(last.frame))
    XCTAssertTrue(latest.isHittable)
    scroll(viewport, to: last, deltaY: -1700)
    hover(last)
    XCTAssertTrue(original.waitForExistence(timeout: 6), app.debugDescription)

    board.clearContents()
    last.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).click()
    waitForClipboard(oldestOriginal)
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
    XCTAssertTrue(heading(name).waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(element("history-group-sidebar").exists)
    let member = row(member)
    XCTAssertTrue(member.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertTrue(member.isHittable)
    return member
  }

  private func heading(_ name: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: "group-preview-name")
      .matching(NSPredicate(format: "label == %@ OR value == %@", name, name)).firstMatch
  }

  private func scroll(
    _ viewport: XCUIElement, to row: XCUIElement, deltaY: CGFloat, steps: Int = 1, above sticky: XCUIElement? = nil
  ) {
    let pointer = viewport.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
    let reached: () -> Bool = {
      guard row.exists else { return false }
      let frame = row.frame
      return viewport.frame.insetBy(dx: -1, dy: -1).contains(frame)
        && (sticky.map { frame.maxY <= $0.frame.minY } ?? true)
    }
    for _ in 0..<steps {
      if reached() { return }
      pointer.scroll(byDeltaX: 0, deltaY: deltaY)
    }
    let target = NSPredicate { _, _ in reached() }
    XCTAssertEqual(
      XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: target, object: nil)], timeout: 6),
      .completed, "Could not scroll to \(row)"
    )
  }

  private func visibleText(in row: XCUIElement) throws -> String {
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    try VNImageRequestHandler(data: row.screenshot().pngRepresentation).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
  }

  private func tealPixelCount(in data: Data) throws -> Int {
    let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let context = try XCTUnwrap(CGContext(
      data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let rgba = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    return stride(from: 0, to: image.width * image.height * 4, by: 4).reduce(into: 0) { count, i in
      if rgba[i] < 65 && rgba[i + 1] > 130 && rgba[i + 2] > 110 { count += 1 }
    }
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
