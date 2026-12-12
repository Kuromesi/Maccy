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

    @Test("Recent rows bound long labels and share app names without changing the original")
    func recentRowPresentation() throws {
      let original = "Start " + String(repeating: "长文本", count: 200) + " End"
      let first = historyItem(original)
      let second = historyItem("Second")
      first.application = "com.apple.finder"
      second.application = first.application
      let entry = HistoryItemDecorator(first)
      let other = HistoryItemDecorator(second)
      #expect(entry.applicationImage === other.applicationImage)
      #expect(entry.application == "Finder")
      #expect(entry.application == other.application)
      #expect(entry.rowTitle == "\(original.prefix(128))…\(original.suffix(128))")
      #expect(entry.title == original)
      #expect(entry.previewText.string == original)
      #expect(entry.accessibilityLabel.hasPrefix(original))
      entry.title = "Updated"
      #expect(entry.rowTitle == "Updated")
      #expect(other.rowTitle == "Second")
    }

    @Test("A match after the first 500 characters stays visible without changing the title")
    func longTitleMatch() throws {
      let text = String(repeating: "A", count: 600) + "订单号"
      let entry = HistoryItemDecorator(historyItem(text))
      let range = try #require(entry.title.range(of: "订单号"))
      entry.highlight("订单号", [range])
      let result = try #require(entry.attributedTitle)
      #expect(String(result.characters).hasSuffix("订单号"))
      #expect(entry.title == text)
      #expect(entry.previewText.string == text)
    }

    @Test("A stationary wheel preserves keyboard selection and old momentum cannot take it back")
    func recentScrollInput() {
      var scroll = ScrollSelection()
      let point = CGPoint(x: 25, y: 50)
      let stationary = scroll.track(at: point, contentY: 0, momentum: false)
      let unchanged = scroll.finish(contentY: 0, interrupted: true)
      #expect(stationary && unchanged == nil)
      for chord in [KeyChord.selectCurrentItem, .deleteCurrentItem, .pinOrUnpin, .renameItem, .moveToNext] {
        let first = scroll.track(at: point, contentY: 0, momentum: false)
        let next = scroll.track(at: point, contentY: -24, momentum: true)
        let target = scroll.finish(contentY: -24, interrupted: true)
        #expect(chord.usesCurrentSelection && first && next && target == point)
        let momentum = scroll.track(at: point, contentY: -48, momentum: true)
        #expect(!momentum)
      }
      #expect(!KeyChord.close.usesCurrentSelection)
      let fresh = scroll.track(at: point, contentY: -48, momentum: false)
      let end = scroll.finish(contentY: -72, interrupted: false)
      #expect(fresh && end == point)
    }

    @Test("The folder viewport uses whole rows and leaves room for recent copies")
    func groupViewport() {
      let row = Popup.itemHeight
      let full = 30 * row
      #expect(Popup.groupViewportHeight(count: 0, availableHeight: 12 * row, recentHeight: full) == 0)
      #expect(Popup.groupViewportHeight(count: 30, availableHeight: 2 * row, recentHeight: full) == row)
      #expect(Popup.groupViewportHeight(count: 30, availableHeight: 6 * row, recentHeight: full) == 2 * row)
      #expect(Popup.groupViewportHeight(count: 30, availableHeight: 12 * row, recentHeight: full) == 4 * row)
      #expect(Popup.groupViewportHeight(count: 30, availableHeight: 25 * row, recentHeight: full) == 8 * row)
      #expect(Popup.groupViewportHeight(count: 3, availableHeight: 25 * row, recentHeight: full) == 3 * row)
      #expect(Popup.groupViewportHeight(count: 8, availableHeight: 12 * row, recentHeight: row) == 8 * row)
      #expect(Popup.groupViewportHeight(count: 30, availableHeight: 12 * row, recentHeight: 3 * row) == 9 * row)
      #expect(Popup.groupViewportHeight(count: 8, availableHeight: 5 * row, recentHeight: 2.5 * row) == 2 * row)
    }

    @Test("Folder members stay in the sidebar and recent shortcuts keep their order")
    func sidebarGroups() async throws {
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
      #expect(history.scrollRows.compactMap(\.entry) == [outside])
      #expect(history.members(of: commands) == [status, diff])
      let folderIndex = try #require(history.navigationRows.firstIndex(of: .group(commands, count: 2)))
      let itemIndex = try #require(history.navigationRows.firstIndex(of: .item(outside)))
      #expect(folderIndex < itemIndex)
      #expect(outside.shortcuts.first?.key == KeyShortcut.create(character: "1").first?.key)
      #expect(status.shortcuts.first?.key == KeyShortcut.create(character: "2").first?.key)
      let navigator = AppState.shared.navigator
      navigator.selectInitialRow()
      #expect(navigator.leadHistoryItem == outside)
      navigator.selectGroup(commands)
      #expect(navigator.hasPreview)
      #expect(navigator.leadHistoryItem == nil)
      navigator.select(item: outside)
      #expect(navigator.leadHistoryItem == outside)
      #expect(history.expandedGroup == nil)
      #expect(history.scrollRows.contains(.group(commands, count: 2)))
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
        let match = try #require(history.scrollRows.first?.entry)
        if query == "Working tree" {
          #expect(match.searchContext == nil)
        } else {
          let context = try #require(match.searchContext)
          #expect(String(context.text.characters) == query)
          #expect(context.isGroup == (query == "Commands"))
        }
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

    @Test("Folder edits preserve clipboard entries, aliases, and pins")
    func groupManagementPreservesEntries() async throws {
      let group = try history.createGroup(named: "Release notes")
      let other = try history.createGroup(named: "Reference folder")
      let reloadedHistory = History()
      try await reloadedHistory.load()
      let emptyGroup = try #require(reloadedHistory.groups.first { $0.name == "Release notes" })
      #expect(reloadedHistory.scrollRows.contains(.group(emptyGroup, count: 0)))
      #expect(throws: HistoryGroupNameError.self) {
        try history.createGroup(named: other.name)
      }

      let pinned = history.add(historyItem("Pinned reference"))
      let snippet = history.add(historyItem("git log -1"))
      history.togglePin(pinned)
      let shortcut = try #require(pinned.item.pin)
      try history.move(pinned, toGroupNamed: group.name)
      try history.move(snippet, toGroupNamed: group.name)
      try history.rename(snippet, to: "Latest commit")
      #expect(throws: HistoryGroupNameError.self) {
        try history.renameGroup(group, to: other.name)
      }
      #expect(group.name == "Release notes")
      try history.renameGroup(group, to: "Build notes")
      #expect(history.scrollRows.contains(.group(group, count: 2)))
      #expect(snippet.item.group?.name == "Build notes")

      AppState.shared.navigator.selectGroup(group)
      try history.dissolveGroup(group)
      #expect(history.expandedGroup == nil)
      #expect(AppState.shared.navigator.selectedGroup == nil)
      #expect(history.visiblePins.contains(pinned))
      #expect(history.scrollRows.compactMap(\.entry).contains(snippet))

      try await reloadedHistory.load()
      #expect(!reloadedHistory.groups.contains { $0.name == "Build notes" || $0.name == "Release notes" })
      #expect(reloadedHistory.groups.contains { $0.name == "Reference folder" })
      let released = try #require(reloadedHistory.unpinnedItems.first { $0.title == "Latest commit" })
      #expect(released.item.group == nil)
      #expect(released.text == "git log -1")
      #expect(reloadedHistory.visiblePins.first { $0.item.text == "Pinned reference" }?.item.pin == shortcut)
      try history.dissolveGroup(other)
    }

    @Test("Group icons follow their folder across moves and renames")
    func groupIcons() throws {
      let folder = GroupIcon(tint: 0x70D092)
      let terminal = GroupIcon(glyph: "terminal.fill", tint: 0x1189FA)
      let commands = try history.createGroup(named: "My commands", icon: folder)
      let item = history.add(historyItem("swift build"))
      try history.move(item, toGroupNamed: "Swift", newGroupIcon: terminal)
      let swift = try #require(item.item.group)
      #expect(swift.icon == terminal)
      try history.move(item, toGroupNamed: commands.name)
      try history.renameGroup(commands, to: "Daily")
      #expect(commands.icon == folder)
      #expect(swift.icon == terminal)
      try history.renameGroup(commands, to: "Daily", icon: GroupIcon(glyph: "👩🏽‍💻"))
      #expect(item.item.group?.icon.isEmoji == true)
      try history.renameGroup(commands, to: commands.name, icon: GroupIcon())
      #expect(commands.icon == GroupIcon())
      #expect(item.text == "swift build")
      try history.dissolveGroup(commands)
      try history.dissolveGroup(swift)
    }

    @Test("One complete emoji is accepted as a group icon")
    func groupEmoji() {
      for value in ["👩🏽‍💻", "🇨🇳", "1️⃣", "🏳️‍🌈", "❤️", "💡"] {
        #expect(GroupIcon.acceptsEmoji(value))
      }
      for value in ["", "1", "#", "a", "文", "🚀📝", "folder.fill"] {
        #expect(!GroupIcon.acceptsEmoji(value))
      }
    }

    @Test("A saved collapse preference does not hide stored folders")
    func savedCollapsePreferenceDoesNotHideGroups() async throws {
      let snippet = history.add(historyItem("git status"))
      try history.move(snippet, toGroupNamed: "Legacy commands")

      let preferences = try #require(UserDefaults(suiteName: Defaults.Keys.testingSuiteName))
      let key = "groupSectionCollapsed"
      let previousValue = preferences.object(forKey: key)
      defer { preferences.set(previousValue, forKey: key) }
      preferences.set(true, forKey: key)
      #expect(preferences.bool(forKey: key))

      let reloadedHistory = History()
      try await reloadedHistory.load()
      let group = try #require(reloadedHistory.groups.first { $0.name == "Legacy commands" })
      #expect(reloadedHistory.scrollRows.contains(.group(group, count: 1)))
      #expect(reloadedHistory.members(of: group).map(\.title) == ["git status"])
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

    @Test("Popup cycling skips folders and the sidebar supports keyboard navigation on either side")
    func folderNavigationPreservesCopyActions() throws {
      let showFooter = Defaults[.showFooter]
      let preview = AppState.shared.preview
      let previewState = preview.state
      let previewPlacement = preview.placement
      Defaults[.showFooter] = false
      defer {
        Defaults[.showFooter] = showFooter
        preview.cancelAutoOpen()
        preview.state = previewState
        preview.placement = previewPlacement
        history.expand(nil)
      }
      let saved = history.add(historyItem("Saved command"))
      try history.move(saved, toGroupNamed: "Shortcut commands")
      let second = history.add(historyItem("Another command"))
      try history.move(second, toGroupNamed: "Shortcut commands")
      let recent = history.add(historyItem("Latest copy"))
      let folder = try #require(saved.item.group)
      history.expand(nil)

      let navigator = AppState.shared.navigator
      navigator.selectInitialRow()
      navigator.highlightNext(allowCycle: true)
      #expect(navigator.leadHistoryItem == recent)
      navigator.selectGroup(folder)
      #expect(navigator.selectedGroup == folder)
      navigator.highlightNext(allowCycle: true)
      #expect(navigator.leadHistoryItem == recent)
      #expect(navigator.selectedGroup == nil)

      navigator.addToSelection(item: recent)
      #expect(navigator.isManualMultiSelect)
      navigator.selectGroup(folder)
      #expect(!navigator.isManualMultiSelect)
      history.expand(folder)
      navigator.addToSelection(item: saved)
      #expect(navigator.leadHistoryItem == saved)
      #expect(navigator.selectedGroup == nil)

      let members = history.members(of: folder)
      #expect(members.count == 2)
      preview.state = .open
      for side in [SlideoutPlacement.left, .right] {
        let opposite: SlideoutPlacement = side == .left ? .right : .left
        preview.placement = side
        navigator.selectGroup(folder)
        #expect(!navigator.moveHorizontally(toward: opposite))
        #expect(navigator.moveHorizontally(toward: side))
        #expect(navigator.leadHistoryItem == members.first)
        #expect(navigator.scrollTarget == nil)
        navigator.highlightNext()
        #expect(navigator.leadHistoryItem == members.last)
        navigator.highlightNext()
        #expect(navigator.leadHistoryItem == members.last)
        navigator.highlightPrevious()
        #expect(navigator.leadHistoryItem == members.first)
        #expect(navigator.moveHorizontally(toward: opposite))
        #expect(navigator.selectedGroup == folder)
        #expect(history.expandedGroup == folder)
      }
      navigator.select(item: recent)
      #expect(history.expandedGroup == nil)
    }

    @Test("Keyboard navigation stays in a large sidebar group and preserves Command-1")
    func keyboardNavigatesLargeSidebarGroup() throws {
      let groupNames = ["Archive", "Commands", "Links", "Notes", "Templates"]
      for name in groupNames {
        for index in 1...12 {
          let item = history.add(historyItem("\(name) \(index)"))
          try history.move(item, toGroupNamed: name)
        }
      }
      let previous = history.add(historyItem("Previous copy"))
      let latest = history.add(historyItem("Latest copy"))
      let folder = try #require(history.groups.first { $0.name == "Links" })
      let members = history.members(of: folder)
      let mainRows = history.scrollRows
      #expect(history.groups.filter { groupNames.contains($0.name) }.count == groupNames.count)
      #expect(mainRows.compactMap(\.entry) == [latest, previous])
      #expect(members.count == 12)
      let groupIndex = try #require(mainRows.firstIndex(of: .group(folder, count: members.count)))
      let latestIndex = try #require(mainRows.firstIndex(of: .item(latest)))
      try #require(groupIndex < latestIndex)

      let preview = AppState.shared.preview
      let previewState = preview.state
      let previewPlacement = preview.placement
      defer {
        preview.cancelAutoOpen()
        preview.state = previewState
        preview.placement = previewPlacement
        history.expand(nil)
      }
      preview.state = .open
      preview.placement = .left

      let navigator = AppState.shared.navigator
      navigator.selectInitialRow()
      #expect(navigator.leadHistoryItem == latest)
      for _ in groupIndex..<latestIndex { navigator.highlightPrevious() }
      #expect(navigator.selectedGroup == folder)
      #expect(navigator.moveHorizontally(toward: .left))
      #expect(navigator.leadHistoryItem == members.first)

      navigator.highlightLast()
      #expect(navigator.leadHistoryItem == members.last)
      navigator.highlightNext()
      #expect(navigator.leadHistoryItem == members.last)
      #expect(navigator.moveHorizontally(toward: .right))
      #expect(navigator.selectedGroup == folder)
      #expect(navigator.scrollTarget == folder.rowID)
      #expect(history.scrollRows == mainRows)

      let commandOne = try #require(KeyShortcut.create(character: "1").first?.key)
      let shortcutTargets = history.items.filter { item in item.shortcuts.contains { $0.key == commandOne } }
      #expect(shortcutTargets == [latest])
    }

    @Test("Only a recent horizontal approach protects the sidebar on either side")
    func previewPointerDirection() {
      var path = PreviewPointerPath()
      let start = NSPoint(x: 100, y: 120)
      path.record(start, at: 0)
      let edge = NSPoint(x: 95, y: 114)
      path.record(edge, at: 0.010)
      let toward = NSPoint(x: 74, y: 108)
      #expect(path.isHeading(toward: .left, from: edge, to: toward, at: 0.020))
      #expect(!path.isHeading(toward: .right, from: edge, to: toward, at: 0.020))
      #expect(!path.isHeading(toward: .left, from: edge, to: NSPoint(x: 92, y: 112), at: 0.020))
      #expect(!path.isHeading(toward: .left, from: edge, to: NSPoint(x: 80, y: 88), at: 0.020))
      #expect(!path.isHeading(toward: .left, from: edge, to: toward, at: 0.100))
      path.record(toward, at: 0.110)
      #expect(path.isHeading(toward: .right, from: toward, to: start, at: 0.125))
    }

    @Test("Sidebar members follow moves, pins, copies, searches and deletions")
    func groupMemberUpdates() throws {
      let first = history.add(historyItem("First sidebar command"))
      let second = history.add(historyItem("Second sidebar command"))
      try history.move(first, toGroupNamed: "Source folder")
      try history.move(second, toGroupNamed: "Source folder")
      let source = try #require(first.item.group)
      #expect(history.members(of: source) == [second, first])
      history.togglePin(second)
      #expect(history.members(of: source) == [first, second])
      let replacement = history.add(historyItem("First sidebar command"))
      #expect(history.members(of: source) == [replacement, second])
      try history.renameGroup(source, to: "Renamed source folder")
      try history.move(replacement, toGroupNamed: "Destination folder")
      let destination = try #require(replacement.item.group)
      #expect(history.members(of: source) == [second])
      #expect(history.members(of: destination) == [replacement])
      history.searchQuery = "First sidebar command"
      history.searchThrottler.flush()
      #expect(history.members(of: destination) == [replacement])
      history.searchQuery = ""
      history.searchThrottler.flush()
      #expect(history.members(of: source) == [second])
      history.delete(replacement)
      #expect(history.members(of: destination).isEmpty)
      #expect(history.scrollRows.contains(.group(destination, count: 0)))
      try history.dissolveGroup(source)
      #expect(history.members(of: source).isEmpty)
      #expect(history.visiblePins.contains(second))
      try history.dissolveGroup(destination)
    }

    @Test("Search confirmation and duplicate aliases use the current results")
    func groupSearchConfirmation() throws {
      let previousMode = Defaults[.searchMode]
      Defaults[.searchMode] = .exact
      defer {
        history.searchQuery = ""
        history.searchThrottler.flush()
        Defaults[.searchMode] = previousMode
      }
      let dev = history.add(historyItem("npm run dev"))
      let prod = history.add(historyItem("npm run start"))
      try history.move(dev, toGroupNamed: "Development")
      try history.move(prod, toGroupNamed: "Production")
      try history.rename(dev, to: "Start service")
      try history.rename(prod, to: "Start service")
      let nav = AppState.shared.navigator
      history.searchQuery = "Start service"
      history.searchThrottler.flush()
      #expect(dev.titleHint == "Development")
      #expect(prod.titleHint == "Production")
      nav.select(item: prod)
      history.searchQuery = "npm run start"
      history.searchQuery = "npm run dev"
      history.searchThrottler.flush()
      #expect(nav.leadHistoryItem == dev)
      #expect(dev.titleHint == nil)

      let empty = try history.createGroup(named: "Empty search fixture")
      history.searchQuery = empty.name
      history.searchThrottler.flush()
      #expect(history.matchingGroup == empty)
      #expect(history.hasNoSearchResults)
      #expect(nav.leadSelection == nil)
      try history.dissolveGroup(empty)
    }

    @Test("Unpinning in a group releases the letter when all numeric shortcuts are taken")
    func unpinGroupedShortcut() throws {
      let saved = history.add(historyItem("Saved for later"))
      try history.move(saved, toGroupNamed: "Letter shortcuts")
      defer { history.expand(nil) }
      history.updatePin(saved.item, to: "k")
      let key = try #require(saved.shortcuts.first?.key)
      for index in 1...9 {
        history.add(historyItem("Recent \(index)"))
      }
      history.togglePin(saved)
      #expect(saved.shortcuts.isEmpty)
      let replacement = history.add(historyItem("Replacement"))
      history.updatePin(replacement.item, to: "k")
      history.expand(saved.item.group)
      let matches = history.items.filter { $0.shortcuts.contains { $0.key == key } }
      #expect(matches == [replacement])
      #expect(KeyChord(.n, [.command, .shift]) == .ignored)
      #expect(KeyChord(.n, [.command, .control]) == .createGroup)
    }

    @Test("Clear all starts hidden and has a separate confirmation preference")
    func separateClearConfirmations() {
      let previousRecent = Defaults[.suppressClearAlert]
      let previousAll = Defaults[.suppressClearAllAlert]
      defer {
        Defaults[.suppressClearAlert] = previousRecent
        Defaults[.suppressClearAllAlert] = previousAll
      }
      let footer = Footer()
      Defaults[.suppressClearAlert] = true
      Defaults[.suppressClearAllAlert] = false
      #expect(footer.items[0].suppressConfirmation?.wrappedValue == true)
      #expect(footer.items[1].suppressConfirmation?.wrappedValue == false)
      #expect(footer.visibleItem(after: footer.items[0])?.title == "preferences")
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

    @Test("Clearing recent history keeps pinned and grouped entries")
    func clearingRecentKeepsGroupsAndPins() async throws {
      let pinned = history.add(historyItem("Pinned reference"))
      history.togglePin(pinned)
      let grouped = history.add(historyItem("Saved command"))
      try history.move(grouped, toGroupNamed: "Saved commands")
      try history.rename(grouped, to: "Command alias")
      let group = try #require(grouped.item.group)
      let pinnedMember = history.add(historyItem("Pinned command"))
      history.togglePin(pinnedMember)
      try history.move(pinnedMember, toGroupNamed: group.name)
      history.add(historyItem("Recent entry"))
      let orphan = HistoryItemContent(
        type: NSPasteboard.PasteboardType.string.rawValue,
        value: "orphan".data(using: .utf8)
      )
      Storage.shared.context.insert(orphan)
      try Storage.shared.context.save()

      history.clear()

      #expect(history.visiblePins == [pinned])
      #expect(history.scrollRows.compactMap(\.entry).isEmpty)
      #expect(Set(history.members(of: group)) == [grouped, pinnedMember])
      try assertStorageCounts(items: 3, contents: 3)

      let reloaded = History()
      try await reloaded.load()
      #expect(reloaded.visiblePins.map(\.title) == ["Pinned reference"])
      let saved = try #require(reloaded.unpinnedItems.first)
      #expect(saved.item.group?.name == "Saved commands")
      #expect(saved.title == "Command alias")
      #expect(saved.text == "Saved command")
      #expect(reloaded.pinnedItems.contains { $0.item.group?.name == "Saved commands" })
      try history.dissolveGroup(group)
    }

    @Test("Clearing all")
    func clearingAll() throws {
      let grouped = history.add(historyItem("Saved"))
      let pinned = history.add(historyItem("Pinned"))
      history.togglePin(pinned)
      try history.move(grouped, toGroupNamed: "Clear all fixture")
      let group = try #require(grouped.item.group)
      Storage.shared.context.insert(HistoryItemContent(
        type: NSPasteboard.PasteboardType.string.rawValue,
        value: "orphan".data(using: .utf8)
      ))
      try Storage.shared.context.save()

      history.clearAll()

      #expect(history.items.toArray() == [])
      try assertStorageCounts(items: 0, contents: 0)
      #expect(history.scrollRows.contains(.group(group, count: 0)))
      try history.dissolveGroup(group)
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
