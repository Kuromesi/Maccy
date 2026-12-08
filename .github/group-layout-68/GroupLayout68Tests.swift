import AppKit
import ImageIO
import XCTest

@MainActor
final class GroupLayout68Tests: XCTestCase {
  private let app = XCUIApplication()
  private let board = NSPasteboard(name: .init("org.maccy.GroupLayout68Tests"))
  private let original = "git status --short"
  private let latestTitle = "Recent example"
  private let secondTitle = "Second recent example"
  private let emptyTitle = "03 Empty folder"
  private let longTitle = "02 用于检查窄窗口能否完整显示的超长文件夹名称 · 测试资料、终端命令、日志片段与跨项目开发文档"

  override func tearDown() async throws {
    try await super.tearDown()
    app.terminate()
  }

  func testCompactPopupPreservesHoverAndRecentCopy() {
    let app = launch("compact-layout")
    let first = folder("01 Commands", in: app)
    let second = folder(longTitle, in: app)
    let empty = folder(emptyTitle, in: app)
    let section = app.buttons["history-group-section"]
    let member = item("Working tree", in: app)
    let recent = item(latestTitle, in: app)
    let pin = item("Pinned example", in: app)
    XCTAssertTrue(first.waitForExistence(timeout: 8), app.debugDescription)
    XCTAssertLessThan(pin.frame.midY, section.frame.midY)
    XCTAssertLessThan(section.frame.midY, first.frame.midY)
    XCTAssertFalse(member.exists)
    assertVisibleRecent(recent, in: app)
    capture("01-compact-recent", app)

    hover(first)
    let preview = groupPreview(in: app)
    XCTAssertTrue(preview.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertTrue(member.waitForExistence(timeout: 5))
    XCTAssertLessThan(preview.frame.midX, first.frame.midX)
    XCTAssertTrue(app.staticTexts["Images"].exists && app.staticTexts["Files"].exists)
    assertVisibleRecent(recent, in: app)
    capture("02-compact-folder-overview", app)

    hover(member)
    XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertFalse(preview.exists)
    assertVisibleRecent(recent, in: app)
    capture("03-compact-member-original", app)

    app.typeKey(.leftArrow, modifierFlags: [])
    XCTAssertFalse(member.exists)
    hover(second)
    XCTAssertTrue(preview.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertEqual(title(of: preview), longTitle)
    XCTAssertGreaterThan(preview.frame.height, 45, "The long folder name should wrap past two lines")
    capture("04-compact-long-folder", app)
    app.typeKey(.leftArrow, modifierFlags: [])
    hover(empty)
    XCTAssertTrue(app.staticTexts["Right-click a clipboard entry and choose Move to Group to add it here."]
      .waitForExistence(timeout: 5))
    XCTAssertEqual(empty.value as? String, "Empty")

    section.click()
    XCTAssertFalse(first.exists)
    XCTAssertTrue(recent.waitForExistence(timeout: 5))
    XCTAssertLessThan(section.frame.midY, recent.frame.midY)
    section.click()
    XCTAssertTrue(first.waitForExistence(timeout: 5))
    assertVisibleRecent(recent, in: app)
    board.clearContents()
    app.typeKey("1", modifierFlags: [.command])
    assertCopied(latestTitle)
    XCTAssertFalse(recent.exists, "Command-1 should dismiss the panel after copying")
  }

  func testRoomyPopupKeepsBackgroundAndGroupedSelectionWidth() throws {
    let app = launch()
    let first = folder("01 Commands", in: app)
    let member = item("Working tree", in: app)
    let recent = item(latestTitle, in: app)
    let second = item(secondTitle, in: app)
    hover(first)
    XCTAssertTrue(groupPreview(in: app).waitForExistence(timeout: 5))
    XCTAssertTrue(member.waitForExistence(timeout: 5))
    let before = member.frame
    XCTAssertGreaterThan(before.width, 100)
    capture("05-roomy-member-before-selection", app)

    hover(member)
    XCTAssertTrue(app.staticTexts[original].waitForExistence(timeout: 5), app.debugDescription)
    let rename = app.buttons["history-item-rename"]
    XCTAssertTrue(rename.waitForExistence(timeout: 5))
    let after = member.frame
    XCTAssertEqual(before.minX, after.minX, accuracy: 1, "Selection must keep the text's column")
    XCTAssertEqual(before.maxX, after.maxX, accuracy: 1, "Showing the pencil must keep the row's right edge")
    XCTAssertGreaterThan(
      rename.frame.midX, after.maxX - after.width / 4, "The pencil belongs near the trailing shortcut column"
    )
    XCTAssertLessThan(rename.frame.midX, after.maxX - 10, "The pencil belongs inside the row, before its shortcut")
    print("QA68 member frame unselected=\(before) selected=\(after) pencil=\(rename.frame)")

    XCTAssertTrue(recent.isHittable && second.isHittable, app.debugDescription)
    XCTAssertEqual(recent.frame.height, second.frame.height, accuracy: 1)
    let shot = capture("06-roomy-member-and-recent-background", app)
    let difference = try backgroundDifference(shot, recent.frame, second.frame)
    print("QA68 ordinary recent rows' background difference=\(difference) RGB steps")
    XCTAssertLessThanOrEqual(difference, 3, "The unselected first recent row has a separate backdrop")

    board.clearContents()
    member.click()
    assertCopied(original)
  }

  func testRoomyFirstImageUsesConfiguredThumbnailHeight() {
    let app = launch("image-recent")
    let image = item("Image, ", in: app, prefix: true)
    let section = app.buttons["history-group-section"]
    XCTAssertTrue(image.waitForExistence(timeout: 8), app.debugDescription)
    let loadedThumbnail = NSPredicate { object, _ in
      guard let row = object as? XCUIElement, row.exists else { return false }
      return row.frame.height >= 72
    }
    let loaded = XCTNSPredicateExpectation(predicate: loadedThumbnail, object: image)
    XCTAssertEqual(
      XCTWaiter.wait(for: [loaded], timeout: 5), .completed,
      "The 72-point thumbnail did not reach its configured height. Row frame: \(image.frame)"
    )
    let openHeight = image.frame.height
    capture("07-roomy-image-with-groups", app)
    section.click()
    let closedHeight = image.frame.height
    print("QA68 configured thumbnail height=72, row with groups=\(openHeight), row without groups=\(closedHeight)")
    XCTAssertEqual(openHeight, closedHeight, accuracy: 1)
    capture("08-roomy-image-without-groups", app)
  }

  func testEmptyFolderDoesNotReplaceOpenGroup() {
    let app = launch()
    let first = folder("01 Commands", in: app)
    let empty = folder(emptyTitle, in: app)
    let member = item("Working tree", in: app)
    let preview = groupPreview(in: app)
    hover(first)
    XCTAssertTrue(member.waitForExistence(timeout: 5), app.debugDescription)
    hover(empty)
    let hint = app.staticTexts["Right-click a clipboard entry and choose Move to Group to add it here."]
    XCTAssertTrue(hint.waitForExistence(timeout: 5), app.debugDescription)
    XCTAssertEqual(title(of: preview), emptyTitle)
    XCTAssertEqual(empty.value as? String, "Empty")
    XCTAssertTrue(member.isHittable, "Hovering an empty folder collapsed the open group")
    capture("09-empty-folder-retains-open-group", app)

    board.clearContents()
    XCTAssertTrue(board.setString("Still in the popup", forType: .string))
    empty.click()
    XCTAssertTrue(member.isHittable, "Clicking an empty folder collapsed the open group")
    app.typeKey(.rightArrow, modifierFlags: [])
    XCTAssertTrue(member.isHittable, "Right Arrow expanded an empty folder")
    app.typeKey(.return, modifierFlags: [])
    XCTAssertTrue(member.isHittable, "Return expanded an empty folder or dismissed the popup")
    XCTAssertEqual(board.string(forType: .string), "Still in the popup")

    app.typeKey(.upArrow, modifierFlags: [])
    XCTAssertEqual(title(of: preview), longTitle)
    app.typeKey(.rightArrow, modifierFlags: [])
    XCTAssertTrue(item("docker compose logs --tail=50 api", in: app).waitForExistence(timeout: 5))
    XCTAssertFalse(member.exists, "Right Arrow should still expand a nonempty folder")
  }


  func testDefaultPreviewWindowGeometry() async throws {
    let app = launch("preview-window")
    continueAfterFailure = true
    let popup = app.dialogs.firstMatch
    let screen = try XCTUnwrap(NSScreen.main)
    let display = CGRect(origin: .zero, size: screen.frame.size)
    let closedOriginX = screen.visibleFrame.midX - 225
    let folder = folder("01 Commands", in: app)
    let member = item("Working tree", in: app)
    let recent = item(latestTitle, in: app)
    let summary = groupPreview(in: app)
    let originalText = app.staticTexts[original]
    let recentText = app.staticTexts[latestTitle]
    let editor = app.buttons["edit-item"]
    let show = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "to show preview.")).firstMatch
    let hide = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "to hide preview.")).firstMatch

    @discardableResult
    func measure(_ name: String, width: CGFloat, content: XCUIElement? = nil, editing: Bool = false) -> XCUIScreenshot {
      let toggle = width == 850 ? hide : show
      XCTAssertTrue(toggle.waitForExistence(timeout: 5), "\(name): preview toggle missing\n\(app.debugDescription)")
      // The control's label changes when the animation starts, before the panel settles.
      RunLoop.current.run(until: Date().addingTimeInterval(0.45))
      let bounds = popup.frame
      let toggleFrame = toggle.frame
      let textFrame = content.map { $0.exists ? $0.frame : .null } ?? .null
      let editorFrame = editing && editor.exists ? editor.frame : CGRect.null
      print("QA-PREVIEW \(name) display=\(display) window=\(bounds) text=\(textFrame) toggle=\(toggleFrame) edit=\(editorFrame)")
      let screenshot = capture(name, app)
      XCTAssertEqual(bounds.width, width, accuracy: 1, name)
      XCTAssertTrue(display.insetBy(dx: -1, dy: -1).contains(bounds), "\(name): popup extends beyond the display")
      if width == 450 {
        XCTAssertEqual(bounds.minX, closedOriginX, accuracy: 1, "\(name): the history column did not return to its original position")
      }
      let margin = bounds.insetBy(dx: -1, dy: -1)
      XCTAssertTrue(toggle.isHittable && margin.contains(toggleFrame), "\(name): header toggle is clipped")
      XCTAssertGreaterThan(toggleFrame.minX, bounds.maxX - 55, "\(name): header toggle moved away from the right edge")
      XCTAssertTrue(recent.isHittable && margin.contains(recent.frame), "\(name): recent entry is clipped")
      if let content {
        XCTAssertTrue(content.exists && margin.contains(textFrame), "\(name): preview text is clipped")
        XCTAssertLessThanOrEqual(textFrame.maxX, bounds.minX + 401, "\(name): preview should fit in the left 400 points")
      }
      if editing {
        XCTAssertTrue(editor.isHittable && margin.contains(editorFrame), "\(name): edit control is clipped")
        XCTAssertLessThanOrEqual(editorFrame.maxX, bounds.minX + 401, "\(name): edit should fit in the left pane")
      }
      return screenshot
    }

    hover(folder)
    XCTAssertTrue(member.waitForExistence(timeout: 6))
    XCTAssertTrue(summary.waitForExistence(timeout: 6))
    measure("01-automatic-folder-preview", width: 850, content: summary)

    hover(member)
    XCTAssertTrue(originalText.waitForExistence(timeout: 5))
    let memberScreenshot = measure("02-expanded-member-preview", width: 850, content: originalText, editing: true)
    let memberFrame = member.frame
    let viewport = app.scrollViews["history-scroll-view"]
    let clear = app.buttons["Clear"].firstMatch
    let recentFrame = recent.frame
    // The pinned recent footer starts with a 1 pt divider and 6 pt padding on each side.
    let separatorY = recentFrame.minY - 13
    print("QA-MEMBER popup=\(popup.frame) member=\(memberFrame) scroll=\(viewport.exists ? viewport.frame : .null) recent=\(recentFrame) separatorY=\(separatorY) footer=\(clear.exists ? clear.frame : .null)")
    XCTAssertLessThanOrEqual(memberFrame.maxY, separatorY + 1, "Grouped member overlaps the pinned recent footer")

    let imageSource = try XCTUnwrap(CGImageSourceCreateWithData(memberScreenshot.pngRepresentation as CFData, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
    let transform = CGAffineTransform(
      scaleX: CGFloat(image.width) / display.width, y: CGFloat(image.height) / display.height
    )
    let rowImage = try XCTUnwrap(image.cropping(to: memberFrame.applying(transform).integral))
    let bitmap = NSBitmapImageRep(cgImage: rowImage)
    let blankX = bitmap.pixelsWide * 2 / 3
    let upperY = bitmap.pixelsHigh / 5
    let lowerY = bitmap.pixelsHigh * 4 / 5
    // CI's default accent is blue. All three bands should contain the selected row's background.
    let tint = [upperY, bitmap.pixelsHigh / 2, lowerY].map { y in
      let color = bitmap.colorAt(x: blankX, y: y)!.usingColorSpace(.sRGB)!
      return max(color.redComponent, color.greenComponent, color.blueComponent)
        - min(color.redComponent, color.greenComponent, color.blueComponent)
    }
    XCTAssertGreaterThan(tint.min()!, 0.25, "The row background is clipped in the screenshot")

    // Selected labels are white. Count their bright pixels just inside the leading edge.
    let textPixels = (Int(5 * transform.a)..<Int(90 * transform.a)).reduce(0) { count, x in
      count + (upperY..<lowerY).count { y in
        let color = bitmap.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
        return min(color.redComponent, color.greenComponent, color.blueComponent) > 0.85
      }
    }
    let sampleArea = Int(85 * transform.a) * (lowerY - upperY)
    print("QA-MEMBER screenshot tint=\(tint) labelPixels=\(textPixels)/\(sampleArea)")
    XCTAssertGreaterThan(textPixels, sampleArea / 40, "The selected row has no legible label in the screenshot")
    XCTAssertLessThan(textPixels, sampleArea / 2, "The list background is drawn over the selected label")

    app.typeKey(.leftArrow, modifierFlags: [])
    XCTAssertTrue(member.waitForNonExistence(timeout: 5))
    measure("03-collapsed-folder-preview", width: 850)
    hide.click()
    measure("04-manual-preview-close", width: 450)
    XCTAssertFalse(recentText.exists)

    hover(folder)
    XCTAssertTrue(member.waitForExistence(timeout: 6))
    XCTAssertTrue(summary.waitForExistence(timeout: 6))
    measure("05-second-automatic-folder-preview", width: 850, content: summary)
    hover(recent)
    XCTAssertTrue(recentText.waitForExistence(timeout: 5))
    measure("06-recent-preview", width: 850, content: recentText, editing: true)
    app.typeKey(" ", modifierFlags: [.control])
    measure("07-second-preview-close", width: 450)
    XCTAssertFalse(recentText.exists)

    app.typeKey(" ", modifierFlags: [.control])
    XCTAssertTrue(recentText.waitForExistence(timeout: 5))
    measure("08-manual-recent-preview", width: 850, content: recentText, editing: true)

    let running = try XCTUnwrap(NSRunningApplication.runningApplications(withBundleIdentifier: popup.identifier).first)
    let bundleURL = try XCTUnwrap(running.bundleURL)
    let panelIdentifier = popup.identifier
    app.typeKey(.escape, modifierFlags: [])
    XCTAssertTrue(popup.waitForNonExistence(timeout: 5))
    let reopened = try await NSWorkspace.shared.openApplication(at: bundleURL, configuration: .init())
    print("QA-REOPEN oldPID=\(running.processIdentifier) reopenedPID=\(reopened.processIdentifier)")
    XCTAssertEqual(reopened.processIdentifier, running.processIdentifier)
    XCTAssertTrue(popup.waitForExistence(timeout: 6), "The popup did not reopen in the existing process")
    XCTAssertEqual(popup.identifier, panelIdentifier)
    hover(folder)
    XCTAssertTrue(member.waitForExistence(timeout: 6))
    measure("09-reopened-folder-preview", width: 850, content: summary)
    hide.click()
    measure("10-reopened-preview-close", width: 450)
  }

  private func launch(_ option: String? = nil) -> XCUIApplication {
    continueAfterFailure = false
    app.launchArguments = ["enable-testing", "layout-fixture"] + (option.map { [$0] } ?? [])
    app.launch()
    return app
  }

  private func title(of element: XCUIElement) -> String {
    (element.value as? String) ?? element.label
  }

  private func item(_ name: String, in app: XCUIApplication, prefix: Bool = false) -> XCUIElement {
    let predicate = prefix
      ? NSPredicate(format: "label BEGINSWITH %@", name)
      : NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, "\(name), ")
    return app.buttons.matching(identifier: "copy-history-item").matching(predicate).firstMatch
  }

  private func folder(_ name: String, in app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(identifier: "history-group-row")
      .matching(NSPredicate(format: "label == %@", name)).firstMatch
  }

  private func groupPreview(in app: XCUIApplication) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: "group-preview-name").firstMatch
  }

  private func hover(_ element: XCUIElement) {
    XCTAssertTrue(element.waitForExistence(timeout: 8))
    XCTAssertTrue(element.isHittable, element.debugDescription)
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)).hover()
    element.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)).hover()
  }

  private func assertVisibleRecent(_ recent: XCUIElement, in app: XCUIApplication) {
    XCTAssertTrue(recent.isHittable, "The newest entry must fit in the viewport.\n\(app.debugDescription)")
    let section = app.buttons["history-group-section"]
    let clear = app.buttons["Clear"].firstMatch
    XCTAssertGreaterThanOrEqual(recent.frame.minY + 1, section.frame.maxY)
    if clear.exists {
      XCTAssertLessThanOrEqual(recent.frame.maxY, clear.frame.minY + 1)
    }
    print("QA68 recent fully visible frame=\(recent.frame)")
  }

  private func assertCopied(_ expected: String) {
    let predicate = NSPredicate { (object, _) -> Bool in
      self.board.string(forType: .string) == (object as? String)
    }
    expectation(for: predicate, evaluatedWith: expected)
    waitForExpectations(timeout: 4)
  }

  @discardableResult
  private func capture(_ label: String, _ app: XCUIApplication) -> XCUIScreenshot {
    let screenshot = app.screenshot()
    let attachment = XCTAttachment(screenshot: screenshot)
    attachment.name = label
    attachment.lifetime = .keepAlways
    add(attachment)
    return screenshot
  }

  private func backgroundDifference(_ screenshot: XCUIScreenshot, _ latest: CGRect, _ next: CGRect) throws -> Int {
    let source = try XCTUnwrap(CGImageSourceCreateWithData(screenshot.pngRepresentation as CFData, nil))
    let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let context = try XCTUnwrap(CGContext(
      data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let rgba = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
    let display = try XCTUnwrap(NSScreen.main).frame
    let scale = CGFloat(image.width) / display.width
    let rowOffset = image.width * 4
    let latestY = Int(latest.midY * scale)
    let nextY = Int(next.midY * scale)
    XCTAssertTrue((0..<image.height).contains(latestY) && (0..<image.height).contains(nextY))
    let offsets: [CGFloat] = [0.60, 0.65, 0.70]
    let differences = offsets.map { offset in
      let x = Int((latest.minX + latest.width * offset) * scale)
      XCTAssertTrue((0..<image.width).contains(x))
      return (0..<3).map { channel in
        let a = Int(rgba[rowOffset * latestY + x * 4 + channel])
        let b = Int(rgba[rowOffset * nextY + x * 4 + channel])
        return abs(a - b)
      }.max()!
    }
    return differences.sorted()[1]
  }
}
