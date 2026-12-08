import AppKit
import ImageIO
import XCTest

@MainActor
final class GroupPreviewMetadataQA: XCTestCase {
  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("org.maccy.GroupPreviewMetadataQA"))
  private let group = "元数据示例"
  private let latest = "最近复制样例"
  private let short = "npm run dev"
  private let alias = "检查发布分支"
  private let original = "git status --short --branch"

  override func tearDown() async throws {
    app.terminate()
    try await super.tearDown()
  }

  func testGroupedTextUsesSameMetadataAndRenamesWithoutChangingOriginal() {
    launch()
    hover(row("普通对照甲"))
    let ordinaryA = readMetadata(count: "7", source: "Finder")
    XCTAssertTrue(ordinaryA.contains(where: { $0.contains("2024") }))
    XCTAssertTrue(ordinaryA.contains(where: { $0.contains("2026") }))
    capture("01-ordinary-text-metadata")

    hover(row("普通对照乙"))
    let ordinaryB = readMetadata(count: "13")
    XCTAssertTrue(ordinaryB.contains(where: { $0.contains("2023") }))
    XCTAssertTrue(ordinaryB.contains(where: { $0.contains("2025") }))
    XCTAssertNotEqual(ordinaryA, ordinaryB)

    showGroup()
    hover(row(short))
    XCTAssertEqual(readMetadata(count: "7", source: "Finder"), ordinaryA)
    XCTAssertFalse(originalPane.exists)
    XCTAssertFalse(sidebar.staticTexts[short].exists)
    capture("02-group-short-metadata")

    hover(row(alias))
    XCTAssertTrue(originalPane.staticTexts[original].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertEqual(readMetadata(count: "13"), ordinaryB)
    capture("03-group-alias-original-and-metadata")

    hover(row(short))
    XCTAssertEqual(readMetadata(count: "7", source: "Finder"), ordinaryA)
    XCTAssertTrue(originalPane.waitForNonExistence(timeout: 5))

    let member = row(alias)
    hover(member)
    let pencil = app.buttons["history-item-rename"]
    XCTAssertTrue(pencil.waitForExistence(timeout: 5))
    let icon = pencil.frame
    XCTAssertTrue(member.frame.insetBy(dx: -1, dy: -1).contains(icon))
    let panel = app.dialogs.firstMatch
    let cursor = panel.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: icon.midX - panel.frame.minX, dy: icon.midY - panel.frame.minY))
    cursor.hover()
    cursor.click()
    let title = app.textFields["history-item-title"]
    XCTAssertTrue(title.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertEqual(title.value as? String, alias)
    title.typeKey("a", modifierFlags: [.command])
    let newAlias = "Release branch status"
    title.typeText(newAlias)
    app.buttons["history-item-save"].click()

    let renamed = row(newAlias)
    hover(renamed)
    XCTAssertEqual(readMetadata(count: "13"), ordinaryB)
    XCTAssertTrue(originalPane.staticTexts[original].waitForExistence(timeout: 5))
    capture("04-group-renamed-metadata")
    board.clearContents()
    renamed.click()
    let copied = NSPredicate { _, _ in self.board.string(forType: .string) == self.original }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: copied, object: nil)], timeout: 5),
                   .completed)
  }

  func testGroupedImageUsesSameMetadataAndShowsOriginal() throws {
    launch()
    hover(row("普通图片对照"))
    let ordinary = readMetadata(count: "4", source: "Finder")
    XCTAssertTrue(ordinary.contains("尺寸:"))
    XCTAssertTrue(ordinary.contains("160×96"))
    XCTAssertTrue(ordinary.contains("文件大小:"))
    capture("05-ordinary-image-metadata")

    showGroup()
    let member = row("组内图片样张")
    hover(member)
    XCTAssertTrue(originalPane.waitForExistence(timeout: 6), app.debugDescription)
    XCTAssertEqual(readMetadata(count: "4", source: "Finder"), ordinary)
    let members = app.scrollViews["history-group-members"]
    print("QA-IMAGE-ROW frame=\(member.frame) viewport=\(members.frame)")
    XCTAssertTrue(members.frame.insetBy(dx: -1, dy: -1).contains(member.frame))
    let screenshot = originalPane.screenshot().pngRepresentation
    let pixels = try paintedImagePixels(screenshot)
    let thumbnailPixels = try paintedImagePixels(member.screenshot().pngRepresentation)
    print("QA-ORIGINAL-IMAGE preview-pixels=\(pixels) thumbnail-pixels=\(thumbnailPixels)")
    XCTAssertGreaterThan(pixels, thumbnailPixels)
    capture("06-group-image-original-and-metadata")

    let scroll = app.scrollViews.containing(.any, identifier: "history-item-metadata").firstMatch
    XCTAssertTrue(scroll.waitForExistence(timeout: 5), app.debugDescription)
    let count = metadataCount("4")
    let viewport = scroll.frame.insetBy(dx: -1, dy: -1)
    let memberFrame = member.frame
    XCTAssertFalse(viewport.contains(count.frame))
    scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.6)).scroll(byDeltaX: 0, deltaY: -240)
    let visible = NSPredicate { _, _ in viewport.contains(count.frame) }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: visible, object: nil)], timeout: 5),
                   .completed, app.debugDescription)
    XCTAssertEqual(member.frame, memberFrame)
    capture("13-group-image-metadata-after-scroll")
  }

  func testCompactMetadataDoesNotMoveTheMemberRows() {
    launch(compact: true)
    showGroup()
    let panel = app.dialogs.firstMatch
    let first = row(short)
    let second = row(alias)
    let recent = row(latest)
    let members = app.scrollViews["history-group-members"]
    XCTAssertTrue(first.waitForExistence(timeout: 5) && second.waitForExistence(timeout: 5))
    XCTAssertTrue(panel.waitForExistence(timeout: 5))
    let paneFrame = panel.frame
    let firstFrame = first.frame
    let secondFrame = second.frame
    let recentFrame = recent.frame
    XCTAssertEqual(paneFrame.width, 850, accuracy: 1)
    XCTAssertEqual(paneFrame.height, 209, accuracy: 1)
    XCTAssertTrue(recent.isHittable)
    XCTAssertTrue(members.frame.insetBy(dx: -1, dy: -1).contains(secondFrame))

    hover(first)
    _ = readMetadata(count: "7", source: "Finder")
    XCTAssertFalse(originalPane.exists)
    XCTAssertEqual(first.frame, firstFrame)
    XCTAssertEqual(second.frame, secondFrame)
    capture("07-compact-short-metadata")

    hover(second)
    _ = readMetadata(count: "13")
    XCTAssertEqual(first.frame, firstFrame)
    XCTAssertEqual(second.frame, secondFrame)
    XCTAssertEqual(recent.frame, recentFrame)
    XCTAssertEqual(panel.frame, paneFrame)
    capture("08-compact-alias-metadata")

    let pointer = members.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
    pointer.hover()
    let last = row("归档记录 01")
    XCTAssertFalse(last.exists && members.frame.insetBy(dx: -1, dy: -1).contains(last.frame))
    for _ in 0..<4 {
      if last.exists && members.frame.insetBy(dx: -1, dy: -1).contains(last.frame) { break }
      pointer.scroll(byDeltaX: 0, deltaY: -700)
    }
    XCTAssertTrue(last.exists && members.frame.insetBy(dx: -1, dy: -1).contains(last.frame), app.debugDescription)
    hover(last)
    _ = readMetadata(count: "3")
    XCTAssertEqual(recent.frame, recentFrame)
    XCTAssertEqual(panel.frame, paneFrame)
    capture("09-compact-scroll-last-member")
  }

  func testCompactGroupedMetadataMatchesOrdinaryBottomInset() {
    launch(compact: true)
    let recent = row(latest)
    let panel = app.dialogs.firstMatch
    hover(recent)
    _ = readMetadata(count: "7", source: "Finder")
    let ordinaryFrame = panel.frame
    let ordinaryCount = metadataCount("7").frame
    let ordinaryInset = ordinaryFrame.maxY - ordinaryCount.maxY
    XCTAssertEqual(ordinaryFrame.width, 850, accuracy: 1)
    XCTAssertEqual(ordinaryFrame.height, 209, accuracy: 1)
    XCTAssertTrue(ordinaryFrame.contains(ordinaryCount))
    capture("10-compact-ordinary-bottom-inset")

    showGroup()
    let first = row(short)
    let second = row(alias)
    XCTAssertTrue(first.waitForExistence(timeout: 5) && second.waitForExistence(timeout: 5))
    let firstFrame = first.frame
    let secondFrame = second.frame
    let recentFrame = recent.frame

    hover(first)
    _ = readMetadata(count: "7", source: "Finder")
    let groupCount = metadataCount("7").frame
    let groupInset = panel.frame.maxY - groupCount.maxY
    print("QA-PREVIEW-INSET ordinary \(ordinaryInset) grouped \(groupInset)")
    XCTAssertTrue(panel.frame.contains(groupCount))
    XCTAssertEqual(panel.frame, ordinaryFrame)
    XCTAssertEqual(groupInset, ordinaryInset, accuracy: 2)
    XCTAssertFalse(originalPane.exists)
    XCTAssertEqual(first.frame, firstFrame)
    XCTAssertEqual(second.frame, secondFrame)
    capture("11-compact-group-bottom-inset")

    hover(second)
    _ = readMetadata(count: "13")
    XCTAssertTrue(originalPane.staticTexts[original].waitForExistence(timeout: 5))
    let aliasCount = metadataCount("13").frame
    print("QA-PREVIEW-INSET alias \(panel.frame.maxY - aliasCount.maxY)")
    XCTAssertTrue(panel.frame.contains(aliasCount))
    XCTAssertEqual(panel.frame, ordinaryFrame)
    XCTAssertEqual(first.frame, firstFrame)
    XCTAssertEqual(second.frame, secondFrame)
    XCTAssertEqual(recent.frame, recentFrame)
    capture("12-compact-alias-bottom-inset")
  }

  func testNarrowLightSidebarWithLongFolderAndBottomPin() {
    launchLight(narrow: true)
    let recent = row(latest)
    XCTAssertTrue(recent.waitForExistence(timeout: 6))
    let pin = row("固定备忘")
    XCTAssertTrue(pin.isHittable)
    let heading = "常用命令 · 部署发布与回滚检查 · 跨项目维护手册 · 构建流程和线上巡检说明"
    let folder = app.buttons.matching(identifier: "history-group-row")
      .matching(NSPredicate(format: "label == %@", heading)).firstMatch
    hover(folder)
    let title = item("group-preview-name")
    XCTAssertTrue(title.waitForExistence(timeout: 6), app.debugDescription)
    let titleViewport = sidebar.scrollViews.containing(.any, identifier: "group-preview-name").firstMatch
    let members = app.scrollViews["history-group-members"]
    XCTAssertTrue(titleViewport.exists)
    let member = row(short)
    XCTAssertTrue(member.waitForExistence(timeout: 5))
    let panelFrame = app.dialogs.firstMatch.frame
    let pinFrame = pin.frame
    let recentFrame = recent.frame
    let memberFrame = member.frame
    print("QA-LIGHT-NARROW panel=\(panelFrame) title=\(title.frame) title-viewport=\(titleViewport.frame) members=\(members.frame) member=\(memberFrame) recent=\(recentFrame) pin=\(pinFrame)")
    capture("14-light-narrow-long-folder")
    XCTAssertEqual(panelFrame.width, 530, accuracy: 1)
    XCTAssertGreaterThan(title.frame.width, 100)
    XCTAssertLessThan(title.frame.height, 200)
    XCTAssertTrue(members.frame.insetBy(dx: -1, dy: -1).contains(memberFrame))
    hover(member)
    let fields = readMetadata(count: "7", source: "Finder")
    XCTAssertTrue(fields.contains { $0.contains("2024") && $0.contains("9:05") }, fields.description)
    XCTAssertTrue(fields.contains { $0.contains("2026") && $0.contains("2:20") }, fields.description)
    let edit = app.buttons["edit-item"]
    XCTAssertTrue(edit.exists)
    XCTAssertGreaterThanOrEqual(edit.frame.minY, titleViewport.frame.maxY - 1)
    XCTAssertFalse(originalPane.exists)
    XCTAssertTrue(recent.isHittable)
    XCTAssertEqual(recent.frame, recentFrame)
    XCTAssertEqual(pin.frame, pinFrame)
    XCTAssertEqual(member.frame, memberFrame)
    assertCompactCopyCountVisible(in: panelFrame)
    capture("15-light-narrow-long-folder-member")
  }

  func testLightGroupedMultilineAndFilePreview() {
    launchLight(narrow: false)
    showGroup()
    let multiline = row("多行发布说明")
    hover(multiline)
    let source = "第一行：先核对构建号\n第二行：再检查发布记录\n第三行：确认回退方案"
    let fullText = originalPane.staticTexts.matching(
      NSPredicate(format: "label == %@ OR value == %@", source, source)
    ).firstMatch
    capture("16-light-multiline-preview")
    XCTAssertTrue(fullText.waitForExistence(timeout: 5), app.debugDescription)
    _ = readMetadata(count: "7", source: "Finder")

    let file = row("团队说明文件")
    hover(file)
    let filename = NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Maccy QA Notes.txt", "Maccy QA Notes.txt")
    let previewFile = originalPane.staticTexts.matching(filename).firstMatch
    capture("17-light-file-preview")
    XCTAssertTrue(previewFile.waitForExistence(timeout: 5), app.debugDescription)
    _ = readMetadata(count: "7", source: "Finder")
    board.clearContents()
    file.click()
    let copied = NSPredicate { _, _ in
      self.board.string(forType: .fileURL).flatMap(URL.init(string:))?.lastPathComponent == "Maccy QA Notes.txt"
    }
    XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: copied, object: nil)], timeout: 5),
                   .completed)
  }

  func testPointerPathIntoSelectedMembersDetails() {
    launchLight(narrow: false)
    showGroup()
    let upper = row("多行发布说明")
    let lower = row(alias)
    let panel = app.dialogs.firstMatch
    for attempt in 0..<3 {
      hover(upper)
      XCTAssertTrue(originalPane.waitForExistence(timeout: 5))
      XCTAssertTrue(upper.isSelected)
      let firstRow = upper.frame
      let nextRow = lower.frame
      let details = originalPane.frame
      let x = attempt == 1 ? firstRow.midX : firstRow.minX + firstRow.width * 0.6
      XCTAssertTrue((nextRow.minX...nextRow.maxX).contains(x))
      XCTAssertGreaterThanOrEqual(nextRow.minY, firstRow.maxY)
      XCTAssertGreaterThan(details.midY, nextRow.maxY)
      if attempt == 0 { capture("18-details-before-moving-pointer") }

      let destination = panel.coordinate(withNormalizedOffset: .zero)
        .withOffset(CGVector(dx: x - panel.frame.minX, dy: details.midY - panel.frame.minY))
      destination.hover()
      let selectionChanged = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !upper.isSelected }, object: nil)
      selectionChanged.isInverted = true
      let stillSelected = XCTWaiter.wait(for: [selectionChanged], timeout: 0.4)
      print("QA-DETAILS-POINTER attempt=\(attempt + 1) upper=\(firstRow) intermediate=\(nextRow) destination=\(destination.screenPoint) kept-selection=\(stillSelected == .completed)")
      if attempt == 0 { capture("19-details-after-moving-pointer") }
      XCTAssertEqual(stillSelected, .completed)
      hover(lower)
      XCTAssertTrue(lower.isSelected)
    }
  }

  func testNarrowDatesKeepLabelAndTimestampTogetherInEnglish() {
    launchLight(narrow: true, language: "en")
    showGroup(named: "常用命令 · 部署发布与回滚检查 · 跨项目维护手册 · 构建流程和线上巡检说明")
    hover(row(short))
    XCTAssertTrue(metadataCount("7").waitForExistence(timeout: 5))
    let fields = metadata.staticTexts.allElementsBoundByIndex.map { ($0.value as? String) ?? $0.label }
    XCTAssertTrue(fields.contains("First copy time:"), fields.description)
    XCTAssertTrue(fields.contains("Last copy time:"), fields.description)
    XCTAssertTrue(fields.contains { $0.contains("2024") && $0.contains("9:05") && $0.contains("AM") }, fields.description)
    XCTAssertTrue(fields.contains { $0.contains("2026") && $0.contains("2:20") && $0.contains("PM") }, fields.description)
    assertCompactCopyCountVisible(in: app.dialogs.firstMatch.frame)
    capture("20-light-narrow-time-in-english")
  }

  private func assertCompactCopyCountVisible(in panel: CGRect) {
    let count = metadataCount("7").frame
    let viewport = app.scrollViews.containing(.any, identifier: "history-item-metadata").firstMatch
    print("QA-COUNT-VISIBLE count=\(count) panel=\(panel) scroll=\(viewport.exists)")
    XCTAssertLessThanOrEqual(count.maxY, panel.maxY - 14)
    if viewport.exists {
      XCTAssertTrue(viewport.frame.insetBy(dx: -1, dy: -1).contains(count))
    }
  }

  private func launchLight(narrow: Bool, language: String = "zh-Hans") {
    continueAfterFailure = false
    app.launchArguments = ["enable-testing", "metadata-fixture", "audit-light", "-AppleLanguages", "(\(language))"]
      + (narrow ? ["audit-narrow"] : [])
    app.launch()
  }

  private var sidebar: XCUIElement { item("history-group-sidebar") }
  private var originalPane: XCUIElement { item("history-group-member-preview") }
  private var metadata: XCUIElement { item("history-item-metadata") }

  private func metadataCount(_ count: String) -> XCUIElement {
    metadata.staticTexts.matching(NSPredicate(format: "label == %@ OR value == %@", count, count)).firstMatch
  }

  private func readMetadata(count: String, source: String? = nil) -> [String] {
    XCTAssertTrue(metadataCount(count).waitForExistence(timeout: 6), app.debugDescription)
    let fields = metadata.staticTexts.allElementsBoundByIndex.map { ($0.value as? String) ?? $0.label }
    XCTAssertTrue(fields.contains("首次复制时间:"))
    XCTAssertTrue(fields.contains("上次复制时间:"))
    XCTAssertTrue(fields.contains("复制次数:"))
    XCTAssertTrue(fields.contains(count))
    if let source {
      XCTAssertTrue(fields.contains("应用:"))
      XCTAssertTrue(fields.contains(source))
    } else {
      XCTAssertFalse(fields.contains("应用:"))
      XCTAssertFalse(fields.contains("Finder"))
    }
    print("QA-METADATA \(count) \(fields)")
    return fields
  }

  private func paintedImagePixels(_ data: Data) throws -> Int {
    let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let context = try XCTUnwrap(CGContext(
      data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let rgba = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    return stride(from: 0, to: image.width * image.height * 4, by: 4).reduce(into: 0) { pixels, i in
      if rgba[i] < 65 && rgba[i + 1] > 130 && rgba[i + 2] > 110 { pixels += 1 }
    }
  }

  private func launch(compact: Bool = false) {
    continueAfterFailure = false
    app.launchArguments = [
      "enable-testing", "metadata-fixture", "-AppleLanguages", "(zh-Hans)", "-AppleInterfaceStyle", "Dark"
    ] + (compact ? ["metadata-compact"] : [])
    app.launch()
  }

  private func showGroup(named name: String? = nil) {
    let groupRow = app.buttons.matching(identifier: "history-group-row")
      .matching(NSPredicate(format: "label == %@", name ?? group)).firstMatch
    hover(groupRow)
    XCTAssertTrue(sidebar.waitForExistence(timeout: 6), app.debugDescription)
  }

  private func item(_ identifier: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: identifier).firstMatch
  }

  private func row(_ title: String) -> XCUIElement {
    app.buttons.matching(identifier: "copy-history-item")
      .matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).firstMatch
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
