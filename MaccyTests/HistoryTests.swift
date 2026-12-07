import AppKit
import Testing
import Defaults
import SwiftData
@testable import Maccy

extension SharedStateTests {
  @MainActor
  final class HistoryTests { // swiftlint:disable:this type_body_length
    let savedSize = Defaults[.size]
    let savedSortBy = Defaults[.sortBy]
    let savedPinOrder = Defaults[.pinOrder]
    let savedPinTo = Defaults[.pinTo]
    let history = History.shared

    init() {
      History.shared.clearAll()
      Defaults[.size] = 10
      Defaults[.sortBy] = .firstCopiedAt
      Defaults[.pinOrder] = PinOrder()
      Defaults[.pinTo] = .bottom
    }

    deinit {
      Defaults[.size] = savedSize
      Defaults[.sortBy] = savedSortBy
      Defaults[.pinOrder] = savedPinOrder
      Defaults[.pinTo] = savedPinTo
    }

    @Test("Default is empty")
    func defaultIsEmpty() {
      #expect(history.items.toArray() == [])
    }

    @Test("Adding")
    func adding() {
      let first = history.add(historyItem("foo"))
      let second = history.add(historyItem("bar"))
      #expect(history.items.toArray() == [second, first])
    }

    @Test("Expanded folders contain grouped pins and history exactly once; collapsed items have no number")
    func inlineGroups() async throws {
      defer {
        history.searchQuery = ""
        history.expand(nil)
      }
      let status = history.add(historyItem("git status"))
      let diff = history.add(historyItem("git diff"))
      let outside = history.add(historyItem("git diff --stat"))
      history.togglePin(diff)
      try history.move(status, toGroupNamed: "Commands")
      try history.move(diff, toGroupNamed: "Commands")

      let commands = try #require(status.item.group)
      #expect(history.visiblePins.isEmpty)
      #expect(history.scrollRows.compactMap(\.entry) == [status, diff, outside])
      #expect(history.scrollRows.contains(.group(commands, count: 2)))
      #expect(history.navigationRows.first == .group(commands, count: 2))
      #expect(outside.shortcuts.first?.key == KeyShortcut.create(character: "1").first?.key)
      #expect(status.shortcuts.first?.key == KeyShortcut.create(character: "2").first?.key)
      let navigator = AppState.shared.navigator
      navigator.selectInitialRow()
      #expect(navigator.leadHistoryItem == outside)
      navigator.selectGroup(commands)
      #expect(navigator.hasPreview)
      #expect(navigator.leadHistoryItem == nil)
      let summary = HistoryGroupSummary(group: commands, items: history.items)
      #expect(summary.textCount == 2 && summary.fileCount == 0 && summary.imageCount == 0)
      #expect(summary.lastCopiedAt == max(status.item.lastCopiedAt, diff.item.lastCopiedAt))
      history.toggleGroupSection()
      #expect(Defaults[.groupSectionCollapsed])
      #expect(history.scrollRows == [.item(outside)])
      #expect(navigator.leadHistoryItem == outside)
      history.toggleGroupSection()
      #expect(!Defaults[.groupSectionCollapsed])
      #expect(history.scrollRows.first == .group(commands, count: 2))
      history.expand(nil)
      #expect(history.scrollRows.compactMap(\.entry) == [outside])
      #expect(status.shortcuts.isEmpty)
      #expect(!diff.shortcuts.isEmpty)
      try history.rename(status, to: "Working tree")
      let copiedAgain = history.add(historyItem("git status"))
      #expect(copiedAgain.title == "Working tree")
      #expect(copiedAgain.item.text == "git status")
      #expect(copiedAgain.item.group?.name == "Commands")
      #expect(throws: CocoaError.self) {
        try history.move(status, toGroupNamed: "Missing")
      }
      #expect(!history.groups.contains { $0.name == "Missing" })
      for query in ["Working tree", "git status", "Commands"] {
        history.searchQuery = query
        try await history.load()
        #expect(history.scrollRows.compactMap(\.entry).map(\.title) == ["Working tree"])
        #expect(!history.scrollRows.contains { $0.entry == nil })
      }
      let restored = try #require(history.unpinnedItems.first)
      #expect(restored.item.alias == "Working tree")
      try history.rename(restored, to: "")
      #expect(restored.title == "git status")
      #expect(restored.item.alias == nil)
      try history.move(restored, toGroupNamed: nil)
      #expect(!history.items.contains(restored))
      #expect(AppState.shared.navigator.leadHistoryItem?.item.title == "git diff")
      history.searchQuery = ""
      history.expand(commands)
      #expect(history.scrollRows.compactMap(\.entry).contains(restored))
      #expect(history.groups.filter { $0.name == "Commands" }.count == 1)
    }

    @Test("History limit preserves grouped items across copies and reloads")
    func historyLimitKeepsGroupedItems() async throws {
      Defaults[.size] = 3
      let command = history.add(historyItem("git status"))
      try history.move(command, toGroupNamed: "Kept commands")
      try history.rename(command, to: "Working tree")
      let log = history.add(historyItem("tail app.log"))
      try history.move(log, toGroupNamed: "Kept commands")

      for index in 1...6 {
        history.add(historyItem("Recent \(index)"))
      }
      let beforeCopy = history.unpinnedItems.filter { $0.item.group == nil }
      #expect(beforeCopy.map(\.title) == ["Recent 6", "Recent 5", "Recent 4"])
      #expect(history.unpinnedItems.contains(log))

      let copiedAgain = history.add(historyItem("git status"))
      #expect(copiedAgain.item.group?.name == "Kept commands")
      #expect(copiedAgain.title == "Working tree")
      #expect(copiedAgain.item.numberOfCopies == 2)
      #expect(history.unpinnedItems.filter { $0.item.group == nil } == beforeCopy)

      Defaults[.size] = 1
      try await history.load()
      #expect(history.unpinnedItems.filter { $0.item.group == nil }.map(\.title) == ["Recent 6"])
      let saved = history.unpinnedItems.filter { $0.item.group?.name == "Kept commands" }
      #expect(Set(saved.map(\.title)) == ["Working tree", "tail app.log"])
      try assertStorageCounts(items: 3, contents: 3)
    }

    @Test("Many folder groups and copies through the pasteboard")
    func groupStress() throws {
      let board = NSPasteboard(name: .init("com.kuromesi.MaccyPersonal.GroupStressTests"))
      let clipboard = Clipboard.shared
      let savedIgnore = Defaults[.ignoreEvents]
      let savedIgnoreApps = Defaults[.ignoreAllAppsExceptListed]
      let savedApps = Defaults[.ignoredApps]
      let savedTypes = Defaults[.enabledPasteboardTypes]
      Defaults[.size] = 200
      Defaults[.pinTo] = .top
      Defaults[.ignoreEvents] = false
      Defaults[.ignoreAllAppsExceptListed] = false
      Defaults[.ignoredApps] = []
      Defaults[.enabledPasteboardTypes] = Set(StorageType.all.types)
      clipboard.clearHooks()
      clipboard.onNewCopy { [history] in history.add($0) }
      defer {
        clipboard.clearHooks()
        Defaults[.ignoreEvents] = savedIgnore
        Defaults[.ignoreAllAppsExceptListed] = savedIgnoreApps
        Defaults[.ignoredApps] = savedApps
        Defaults[.enabledPasteboardTypes] = savedTypes
      }

      @MainActor func copy(_ type: NSPasteboard.PasteboardType, data: Data) {
        board.declareTypes([type], owner: nil)
        #expect(board.setData(data, forType: type))
        clipboard.checkForChangesInPasteboard()
      }

      for index in 1...12 {
        let raw = "Command \(index)"
        copy(.string, data: Data(raw.utf8))
        let item = try #require(history.unpinnedItems.first { $0.item.text == raw })
        try history.move(item, toGroupNamed: String(format: "Folder %02d", index))
      }

      let commands = try #require(history.groups.first { $0.name == "Folder 01" })
      let command = try #require(history.unpinnedItems.first { $0.item.text == "Command 1" })
      try history.rename(command, to: "Command alias")

      let symbol = try #require(NSImage(systemSymbolName: "star.fill", accessibilityDescription: nil))
      let tiff = try #require(symbol.tiffRepresentation)
      copy(.tiff, data: tiff)
      let image = try #require(history.unpinnedItems.first { $0.item.hasImageRepresentation })
      try history.move(image, toGroupNamed: commands.name)
      copy(.fileURL, data: Data("file:///tmp/group-preview-qa.txt".utf8))
      let file = try #require(history.unpinnedItems.first { !$0.item.fileURLs.isEmpty })
      try history.move(file, toGroupNamed: commands.name)

      let longCopy = String(repeating: "A long clipboard example line.\n", count: 40)
      copy(.string, data: Data(longCopy.utf8))
      let pin = try #require(history.unpinnedItems.first { $0.item.text == longCopy })
      history.togglePin(pin)

      for index in 1...80 {
        copy(.string, data: Data("Recent example \(index)".utf8))
      }
      #expect(history.groups.count == 12)
      #expect(history.visiblePins == [pin])
      #expect(history.navigationRows.first == .item(pin))
      #expect(history.scrollRows.first == .group(commands, count: 3))
      #expect(history.unpinnedItems.filter { $0.item.group == nil }.count == 80)
      let latest = try #require(history.firstRecentItem)
      #expect(latest.item.text == "Recent example 80")
      #expect(latest.shortcuts.first?.key == KeyShortcut.create(character: "1").first?.key)
      let summary = HistoryGroupSummary(group: commands, items: history.items)
      #expect(summary.textCount == 1 && summary.fileCount == 1 && summary.imageCount == 1)

      copy(.string, data: Data("Command 1".utf8))
      let copiedAgain = try #require(history.unpinnedItems.first { $0.item.text == "Command 1" })
      #expect(copiedAgain.title == "Command alias")
      #expect(copiedAgain.item.group == commands)
      #expect(copiedAgain.item.numberOfCopies == 2)
      #expect(history.unpinnedItems.filter { $0.item.text == "Command 1" }.count == 1)

      for index in 81...205 {
        copy(.string, data: Data("Recent example \(index)".utf8))
      }
      let groupedAfterLimit = history.unpinnedItems.filter { $0.item.group != nil }.count
      #expect(groupedAfterLimit == 14)
      #expect(history.unpinnedItems.filter { $0.item.group == nil }.count == 200)
      #expect(history.groups.count == 12)
      #expect(history.visiblePins == [pin])
      print("QA retention: limit=200, unpinned=\(history.unpinnedItems.count), groups=\(history.groups.count), groupMembersBefore=14, groupMembersAfter=\(groupedAfterLimit)")
    }

    @Test("Adding persisted duplicate")
    func addingPersistedDuplicate() throws {
      let first = historyItem("foo")
      first.title = "xyz"
      first.application = "iTerm.app"
      history.add(first)
      first.pin = "f"

      let third = historyItem("foo")
      third.application = "Xcode.app"
      let transferredContents = first.contents
      let merged = history.add(third)

      #expect(history.items.toArray() == [merged])
      #expect(Set(merged.item.contents) == Set(transferredContents))
      #expect(merged.item.lastCopiedAt > merged.item.firstCopiedAt)
      #expect(merged.item.numberOfCopies == 2)
      #expect(merged.item.pin == "f")
      #expect(merged.item.title == "xyz")
      #expect(merged.item.application == "iTerm.app")
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Adding unsaved duplicate")
    @available(macOS 15.0, *)
    func addingUnsavedDuplicate() throws {
      let first = historyItem("foo")
      first.title = "xyz"
      first.application = "iTerm.app"
      history.add(first)
      first.pin = "f"

      let second = historyItem("foo", persisted: false)
      second.application = "Xcode.app"
      let transferredContents = first.contents
      let merged = history.add(second)

      #expect(history.items.toArray() == [merged])
      #expect(Set(merged.item.contents) == Set(transferredContents))
      #expect(merged.item.lastCopiedAt > merged.item.firstCopiedAt)
      #expect(merged.item.numberOfCopies == 2)
      #expect(merged.item.pin == "f")
      #expect(merged.item.title == "xyz")
      #expect(merged.item.application == "iTerm.app")
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Adding item that is superseded by existing")
    func addingItemThatIsSupersededByExisting() throws {
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.rtf.rawValue,
          value: "two".data(using: .utf8)!
        )
      ]
      let firstItem = HistoryItem()
      Storage.shared.context.insert(firstItem)
      firstItem.application = "Maccy.app"
      firstItem.contents = firstContents
      firstItem.title = firstItem.generateTitle()
      history.add(firstItem)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        )
      ]
      let secondItem = HistoryItem()
      Storage.shared.context.insert(secondItem)
      secondItem.application = "Maccy.app"
      secondItem.contents = secondContents
      secondItem.title = secondItem.generateTitle()
      let second = history.add(secondItem)

      #expect(history.items.toArray() == [second])
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
      try assertStorageCounts(items: 1, contents: firstContents.count)
    }

    @Test("Adding item with different modified type")
    func addingItemWithDifferentModifiedType() {
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.modified.rawValue,
          value: "1".data(using: .utf8)!
        )
      ]
      let firstItem = HistoryItem()
      Storage.shared.context.insert(firstItem)
      firstItem.contents = firstContents
      history.add(firstItem)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)!
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.modified.rawValue,
          value: "2".data(using: .utf8)!
        )
      ]
      let secondItem = HistoryItem()
      Storage.shared.context.insert(secondItem)
      secondItem.contents = secondContents
      let second = history.add(secondItem)

      #expect(history.items.toArray() == [second])
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
    }

    @Test("Adding item from Maccy")
    func addingItemFromMaccy() {
      let firstContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)
        )
      ]
      let first = HistoryItem()
      Storage.shared.context.insert(first)
      first.application = "Xcode.app"
      first.contents = firstContents
      history.add(first)

      let secondContents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: "one".data(using: .utf8)
        ),
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.fromMaccy.rawValue,
          value: "".data(using: .utf8)
        )
      ]
      let second = HistoryItem()
      Storage.shared.context.insert(second)
      second.application = "Maccy.app"
      second.contents = secondContents
      let secondDecorator = history.add(second)

      #expect(history.items.toArray() == [secondDecorator])
      #expect(history.items[0].item.application == "Xcode.app")
      #expect(Set(history.items[0].item.contents) == Set(firstContents))
    }

    @Test("Modified after copying")
    func modifiedAfterCopying() {
      history.add(historyItem("foo"))

      let modifiedItem = historyItem("bar")
      modifiedItem.contents.append(HistoryItemContent(
        type: NSPasteboard.PasteboardType.modified.rawValue,
        value: String(Clipboard.shared.changeCount).data(using: .utf8)
      ))
      let modifiedItemDecorator = history.add(modifiedItem)

      #expect(history.items.toArray() == [modifiedItemDecorator])
      #expect(history.items[0].text == "bar")
    }

    @Test("Clearing unpinned")
    func clearingUnpinned() throws {
      let pinned = history.add(historyItem("foo"))
      history.togglePin(pinned)
      history.add(historyItem("bar"))
      let orphan = HistoryItemContent(
        type: NSPasteboard.PasteboardType.string.rawValue,
        value: "orphan".data(using: .utf8)
      )
      Storage.shared.context.insert(orphan)
      try Storage.shared.context.save()

      history.clear()

      #expect(history.items.toArray() == [pinned])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Clearing all")
    func clearingAll() throws {
      history.add(historyItem("foo"))
      let pinned = history.add(historyItem("bar"))
      history.togglePin(pinned)
      Storage.shared.context.insert(HistoryItemContent(
        type: NSPasteboard.PasteboardType.string.rawValue,
        value: "orphan".data(using: .utf8)
      ))
      try Storage.shared.context.save()

      history.clearAll()

      #expect(history.items.toArray() == [])
      try assertStorageCounts(items: 0, contents: 0)
    }

    @Test("Max size")
    func maxSize() throws {
      var items: [HistoryItemDecorator] = []
      for index in 0...10 {
        items.append(history.add(historyItem(String(index))))
      }

      #expect(history.items.count == 10)
      #expect(history.items.contains(items[10]))
      #expect(!history.items.contains(items[0]))
      try assertStorageCounts(items: 10, contents: 10)
    }

    @Test("Max size ignores pinned")
    func maxSizeIgnoresPinned() {
      var items: [HistoryItemDecorator] = []

      let item = history.add(historyItem("0"))
      items.append(item)
      history.togglePin(item)

      for index in 1...11 {
        items.append(history.add(historyItem(String(index))))
      }

      #expect(history.items.count == 11)
      #expect(history.items.contains(items[10]))
      #expect(history.items.contains(items[0]))
      #expect(!history.items.contains(items[1]))
    }

    @Test("Pinning updates pin order")
    func pinningUpdatesPinOrder() {
      let item = history.add(historyItem("foo"))
      history.togglePin(item)

      #expect(history.pinnedItems == [item])
      #expect(Defaults[.pinOrder].pins == [item.item.pin].compactMap { $0 })
    }

    @Test("Pinning after all shortcuts are assigned")
    func pinningAfterAllShortcutsAreAssigned() async throws {
      let supportedPins = HistoryItem.supportedPins
      for index in 0..<supportedPins.count {
        let item = history.add(historyItem("keyed \(index)"))
        history.togglePin(item)
      }

      #expect(history.availablePins.isEmpty)
      #expect(Set(history.pinnedItems.compactMap(\.item.pin)) == supportedPins)

      let first = history.add(historyItem("first without shortcut"))
      history.togglePin(first)
      let second = history.add(historyItem("second without shortcut"))
      history.togglePin(second)

      #expect(first.item.pin == "")
      #expect(second.item.pin == "")
      #expect(history.pinnedItems.suffix(2) == [first, second])
      #expect(history.unpinnedItems.isEmpty)

      for index in 0...Defaults[.size] {
        history.add(historyItem("unpinned \(index)"))
      }

      let expectedCount = supportedPins.count + 2
      #expect(history.pinnedItems.count == expectedCount)
      try assertStorageCounts(
        items: expectedCount + Defaults[.size],
        contents: expectedCount + Defaults[.size]
      )

      try await history.load()
      #expect(history.pinnedItems.count == expectedCount)
      #expect(
        Set(history.pinnedItems.filter { $0.item.pin == "" }.map(\.title)) ==
        ["first without shortcut", "second without shortcut"]
      )
    }

    @Test("Unpinning updates pin order")
    func unpinningUpdatesPinOrder() {
      let item = history.add(historyItem("foo"))
      history.togglePin(item)
      history.togglePin(item)

      #expect(history.pinnedItems == [])
      #expect(Defaults[.pinOrder].pins == [])
    }

    @Test("Moving pins updates pin order")
    func movingPinsUpdatesPinOrder() {
      let first = history.add(historyItem("foo"))
      let second = history.add(historyItem("bar"))
      history.togglePin(first)
      history.togglePin(second)

      history.movePin(from: IndexSet(integer: 0), to: 2)

      #expect(history.pinnedItems == [second, first])
      #expect(Defaults[.pinOrder].pins == [second.item.pin, first.item.pin].compactMap { $0 })
    }

    @Test("Max size is changed")
    func maxSizeIsChanged() {
      var items: [HistoryItemDecorator] = []
      for index in 0...10 {
        items.append(history.add(historyItem(String(index))))
      }
      Defaults[.size] = 5
      history.add(historyItem("11"))

      #expect(history.items.count == 5)
      #expect(history.items.contains(items[10]))
      #expect(!history.items.contains(items[5]))
    }

    @Test("Re-adding bottom-most pinned item at full capacity")
    func readdingBottomMostPinnedItemAtFullCapacity() {
      // Regression test for a crash when re-copying (invoking) the bottom-most
      // pinned item while history is at full capacity and pins are sorted to the
      // bottom. The stale insert index used to trap with an out-of-bounds insert.
      // Issue link: https://github.com/p0deje/Maccy/issues/1466
      // `pinTo` is restored to its default value(.top) in `deinit`.
      Defaults[.pinTo] = .bottom

      // Pin an item; `history.togglePin` re-sorts `all`, so with `.bottom` the
      // pinned item ends up as the last element.
      let pinned = history.add(historyItem("pinned"))
      history.togglePin(pinned)

      // Fill unpinned history to full capacity.
      for index in 0..<Defaults[.size] {
        history.add(historyItem(String(index)))
      }

      #expect(history.items.last == pinned)

      // Re-copy the pinned item. It is detected as a duplicate, removed and
      // re-inserted while `limitHistorySize` trims an exceeding unpinned item.
      // Before the fix this inserted at a stale, out-of-bounds index and crashed.
      let readded = history.add(historyItem("pinned"))

      #expect(history.items.contains(readded))
      #expect(history.items.filter(\.isPinned).count == 1)
    }

    @Test("Removing")
    func removing() throws {
      let foo = history.add(historyItem("foo"))
      let bar = history.add(historyItem("bar"))
      history.delete(foo)
      #expect(history.items.toArray() == [bar])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Cleaning up orphaned contents")
    func cleaningUpOrphanedContents() throws {
      let live = history.add(historyItem("live"))
      let liveContent = live.item.contents[0]
      for value in ["orphan-1", "orphan-2"] {
        Storage.shared.context.insert(HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: value.data(using: .utf8)
        ))
      }
      try Storage.shared.context.save()

      #expect(try Storage.shared.cleanupOrphanedContents() == 2)
      #expect(try Storage.shared.cleanupOrphanedContents() == 0)
      #expect(live.item.contents == [liveContent])
      try assertStorageCounts(items: 1, contents: 1)
    }

    @Test("Removing unpersistable contents")
    func removingUnpersistableContents() throws {
      let live = history.add(historyItem("live"))
      live.item.contents.append(HistoryItemContent(
        type: NSPasteboard.PasteboardType.safariWebArchve.rawValue,
        value: Data(repeating: 0x61, count: 1024)
      ))
      try Storage.shared.context.save()

      #expect(try Storage.shared.removeUnpersistableContents() == 1)
      #expect(try Storage.shared.removeUnpersistableContents() == 0)
      #expect(live.item.contents.map(\.type) == [NSPasteboard.PasteboardType.string.rawValue])
      try assertStorageCounts(items: 1, contents: 1)
    }

    private func assertStorageCounts(
      items: Int,
      contents: Int,
      orphaned: Int = 0,
      fileID: String = #fileID,
      filePath: String = #filePath,
      line: Int = #line,
      column: Int = #column
    ) throws {
      let sourceLocation = SourceLocation(fileID: fileID, filePath: filePath, line: line, column: column)
      let context = Storage.shared.context
      context.processPendingChanges()
      try context.save()
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItem>()) == items,
        sourceLocation: sourceLocation
      )
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItemContent>()) == contents,
        sourceLocation: sourceLocation
      )
      #expect(
        try context.fetchCount(FetchDescriptor<HistoryItemContent>(
          predicate: #Predicate { $0.item == nil }
        )) == orphaned,
        sourceLocation: sourceLocation
      )
    }

    private func historyItem(_ value: String, persisted: Bool = true) -> HistoryItem {
      let contents = [
        HistoryItemContent(
          type: NSPasteboard.PasteboardType.string.rawValue,
          value: value.data(using: .utf8)
        )
      ]
      let item = HistoryItem()
      if persisted {
        Storage.shared.context.insert(item)
      }
      item.contents = contents
      item.numberOfCopies = 1
      item.title = item.generateTitle()

      return item
    }
  }
}
