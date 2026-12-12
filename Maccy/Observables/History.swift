// swiftlint:disable file_length
import AppKit.NSRunningApplication
import CoreData
import Defaults
import Foundation
import Logging
import Observation
import Sauce
import Settings
import SwiftData

@Observable
class History: ItemsContainer { // swiftlint:disable:this type_body_length
  static let shared = History()
  let logger = Logger(label: "org.p0deje.Maccy")

  var pasteStack: PasteStack?
  private(set) var groups: [HistoryGroup] = []
  private(set) var expandedGroup: HistoryGroup?
  private(set) var scrollRows: [HistoryRow] = []
  private var displayedQuery = ""
  private(set) var visiblePins: [HistoryItemDecorator] = []
  var isFiltered: Bool { !searchQuery.isEmpty }
  var matchingGroup: HistoryGroup? {
    guard isFiltered else { return nil }
    return groups.first { $0.name == searchQuery }
  }
  var hasNoSearchResults: Bool {
    isFiltered && displayedQuery == searchQuery && scrollRows.isEmpty && visiblePins.isEmpty
  }

  var navigationRows: [HistoryRow] {
    let pins = visiblePins.map(HistoryRow.item)
    return Defaults[.pinTo] == .top ? pins + scrollRows : scrollRows + pins
  }

  var items: ConcatenatedCollection<HistoryItemDecorator> {
    switch Defaults[.pinTo] {
    case .top:
      ConcatenatedCollection(pinnedItems, unpinnedItems)
    case .bottom:
      ConcatenatedCollection(unpinnedItems, pinnedItems)
    }
  }
  var pinnedItems: [HistoryItemDecorator] {
    isFiltered ? filteredPinnedItems : allPinnedItems
  }
  var unpinnedItems: [HistoryItemDecorator] {
    isFiltered ? filteredUnpinnedItems : allUnpinnedItems
  }
  var availablePins: [String] { pinManager.availablePins }

  var firstStoredUnpinnedItem: HistoryItemDecorator? { allUnpinnedItems.first }
  var firstRecentItem: HistoryItemDecorator? {
    isFiltered ? unpinnedItems.first : unpinnedItems.first { $0.item.group == nil }
  }

  var searchQuery: String = "" {
    didSet(previousSearchQuery) {
      guard searchQuery != previousSearchQuery else { return }
      searchThrottler.throttle { [self] in
        updateSearchResults()

        if searchQuery.isEmpty {
          AppState.shared.navigator.selectInitialRow()
        } else {
          AppState.shared.navigator.highlightFirst()
        }
      }
    }
  }

  var pressedShortcutItem: HistoryItemDecorator? {
    guard let event = NSApp.currentEvent else {
      return nil
    }

    let modifierFlags = event.modifierFlags
      .intersection(.deviceIndependentFlagsMask)
      .subtracting(.capsLock)

    guard HistoryItemAction(modifierFlags) != .unknown else {
      return nil
    }

    searchThrottler.flush()
    let key = Sauce.shared.key(for: Int(event.keyCode))
    let sidebarGroup = AppState.shared.preview.state.isOpen ? expandedGroup : nil
    return items.first { item in
      item.isVisible && (isFiltered || item.item.group == nil || item.item.group == sidebarGroup)
        && item.shortcuts.contains { $0.key == key }
    }
  }

  private let search = Search()
  private let sorter = Sorter()
  let searchThrottler = Throttler(minimumDelay: 0.2)
  private let pinManager = PinManager()
  private var allPinnedItems: [HistoryItemDecorator] { pinManager.pinnedItems }
  private var allUnpinnedItems: [HistoryItemDecorator] = []
  private var storedItems: ConcatenatedCollection<HistoryItemDecorator> {
    ConcatenatedCollection(allPinnedItems, allUnpinnedItems)
  }
  private var filteredPinnedItems: [HistoryItemDecorator] = []
  private var filteredUnpinnedItems: [HistoryItemDecorator] = []
  private var membersByGroup: [UUID: [HistoryItemDecorator]] = [:]
  private var numberedItems: [HistoryItemDecorator] = []

  @ObservationIgnored
  private var sessionLog: [Int: HistoryItem] = [:]

#if DEBUG
  static let isRunningUnitTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
#endif

  init() {
    #if DEBUG
    guard !Self.isRunningUnitTests else { return }
    #endif

    Task {
      for await _ in Defaults.updates(.pasteByDefault, initial: false) {
        updateShortcuts()
      }
    }

    Task {
      for await _ in Defaults.updates(.sortBy, initial: false) {
        try? await load()
      }
    }

    Task {
      for await _ in Defaults.updates(.pinTo, initial: false) {
        try? await load()
      }
    }

    Task {
      for await _ in Defaults.updates(.showSpecialSymbols, initial: false) {
        updateTitlesForSpecialSymbols()
      }
    }

    Task {
      for await _ in Defaults.updates(.imageMaxHeight, initial: false) {
        for item in storedItems {
          item.cleanupImages()
        }
      }
    }
  }

  @MainActor
  func load() async throws {
    #if DEBUG
    if AppDelegate.isTesting, CommandLine.arguments.contains("layout-fixture") {
      let context = Storage.shared.context
      let names = ["常用命令", "工作链接", "文本模板", "项目路径", "设计素材", "会议记录", "产品文案", "开发文档", "待办事项", "代码片段", "常用邮箱", "旅行计划"]
      let folders = (1...30).map { n in
        let glyph: String? = n == 1 ? "terminal.fill" : (n == 3 ? "📝" : nil)
        let color: Int? = [0x70D092, 0x53B1FF, 0xFF8527, 0x9E92FF][(n - 1) % 4]
        let folder = HistoryGroup(name: String(format: "%02d ", n) + (n <= names.count ? names[n - 1] : "个人归档"),
                                  icon: GroupIcon(glyph: glyph, tint: color))
        context.insert(folder)
        return folder
      }
      let titles = ["随手备忘","周五下午三点开产品评审会","npm install","https://github.com/Kuromesi/Maccy","~/Documents/Projects","把首页的留白再调小一点","#578FEA","设计走查清单.pdf","git pull --rebase","12 月产品迭代计划"]
      let commands = ["启动开发服务","检查工作区","查看最近提交","运行单元测试","构建项目"]
      let code = ["npm run dev","git status --short","git log -5 --oneline","npm test","npm run build"]
      let counts = [50, 7, 8, 4, 12]
      let date = Date.now
      var n = 0
      for category in 0...5 {
        let total = category == 0 ? 31 : counts[category - 1]
        for i in 0..<total {
          let item = HistoryItem()
          context.insert(item)
          if category == 0 {
            item.title = i < titles.count ? titles[i] : "复制记录 " + String(i)
            if i == 0 { item.pin = "s" }
          } else {
            item.group = folders[category - 1]
            if category == 1 && i < commands.count {
              item.title = code[i]
              item.alias = commands[i]
            } else {
              item.title = names[category - 1] + " · " + String(i + 1)
            }
          }
          item.contents = [HistoryItemContent(type: "public.utf8-plain-text", value: Data(item.title.utf8))]
          item.application = "com.apple.Terminal"
          item.firstCopiedAt = date.addingTimeInterval(-50000)
          item.lastCopiedAt = date.addingTimeInterval(-60 * Double(n))
          item.numberOfCopies = i + 1
          n += 1
        }
      }
      try context.save()
    }
    #endif

    let descriptor = FetchDescriptor<HistoryItem>()
    let results = try Storage.shared.context.fetch(descriptor)
    groups = try Storage.shared.context.fetch(FetchDescriptor<HistoryGroup>(sortBy: [SortDescriptor(\.name)]))
    let decorators = sorter.sort(results).map { HistoryItemDecorator($0) }
    pinManager.load(from: decorators)
    allUnpinnedItems = decorators.filter(\.isUnpinned)
    filteredPinnedItems = allPinnedItems
    filteredUnpinnedItems = allUnpinnedItems

    limitHistorySize(to: Defaults[.size])

    updateShortcuts()
  }

  @MainActor
  private func limitHistorySize(to maxSize: Int) {
    let recent = allUnpinnedItems.filter { $0.item.group == nil }
    recent.dropFirst(maxSize).forEach(delete)
  }

  @MainActor
  func insertIntoStorage(_ item: HistoryItem) throws {
    logger.info("Inserting item with id '\(item.title)'")
    Storage.shared.context.insert(item)
    Storage.shared.context.processPendingChanges()
    try? Storage.shared.context.save()
  }

  @discardableResult
  @MainActor
  func add(_ item: HistoryItem) -> HistoryItemDecorator {
    if #available(macOS 15.0, *) {
      try? History.shared.insertIntoStorage(item)
    } else {
      // On macOS 14 the history item needs to be inserted into storage directly after creating it.
      // It was already inserted after creation in Clipboard.swift
    }

    var replacedPinnedItem: HistoryItemDecorator?
    if let existingHistoryItem = findSimilarItem(item) {
      if isModified(item) == nil {
        transferContents(from: existingHistoryItem, to: item)
      }
      item.firstCopiedAt = existingHistoryItem.firstCopiedAt
      item.numberOfCopies += existingHistoryItem.numberOfCopies
      item.pin = existingHistoryItem.pin
      item.group = existingHistoryItem.group
      item.title = existingHistoryItem.title
      item.alias = existingHistoryItem.alias
      if !item.fromMaccy {
        item.application = existingHistoryItem.application
      }
      logger.info("Removing duplicate item '\(item.title)'")
      if let existingDecorator = firstStoredItem(where: { $0.item == existingHistoryItem }) {
        cleanup(existingDecorator)
        allUnpinnedItems.removeAll { $0 == existingDecorator }
        if existingDecorator.isPinned {
          replacedPinnedItem = existingDecorator
        }
      }
      deleteFromStorage(existingHistoryItem)
    } else {
      Task {
        Notifier.notify(body: item.title, sound: .write)
      }
    }

    // Reserve a slot only if this copy belongs in the ordinary history.
    let recentBudget = item.pin == nil && item.group == nil ? Defaults[.size] - 1 : Defaults[.size]
    limitHistorySize(to: recentBudget)

    sessionLog[Clipboard.shared.changeCount] = item

    let itemDecorator: HistoryItemDecorator
    if let pin = item.pin {
      itemDecorator = HistoryItemDecorator(item, shortcuts: KeyShortcut.create(character: pin))
      if let replacedPinnedItem {
        pinManager.replace(replacedPinnedItem, with: itemDecorator)
      } else {
        pinManager.add(itemDecorator)
      }
    } else {
      itemDecorator = HistoryItemDecorator(item)
      insertUnpinned(itemDecorator)
    }

    refreshVisibleItems()
    return itemDecorator
  }

  @MainActor
  private func withLogging(_ msg: String, _ block: () throws -> Void) rethrows {
    func dataCounts() -> String {
      let historyItemCount = try? Storage.shared.context.fetchCount(FetchDescriptor<HistoryItem>())
      let historyContentCount = try? Storage.shared.context.fetchCount(FetchDescriptor<HistoryItemContent>())
      return "HistoryItem=\(historyItemCount ?? 0) HistoryItemContent=\(historyContentCount ?? 0)"
    }

    logger.info("\(msg) Before: \(dataCounts())")
    try block()
    logger.info("\(msg) After: \(dataCounts())")
  }

  @MainActor
  func clear() {
    let context = Storage.shared.context
    do {
      try withLogging("Clearing recent history") {
        let groupedItems = allUnpinnedItems.filter { $0.item.group != nil }
        let filteredGroupedItems = filteredUnpinnedItems.filter { $0.item.group != nil }
        let retainedSession = sessionLog.filter { _, item in item.pin != nil || item.group != nil }
        allUnpinnedItems.lazy.filter { $0.item.group == nil }.forEach(cleanup)

        try context.transaction {
          try context.delete(
            model: HistoryItemContent.self,
            where: #Predicate { $0.item == nil }
          )
          let recent = FetchDescriptor<HistoryItem>(predicate: #Predicate { $0.pin == nil && $0.group == nil })
          try context.fetch(recent).forEach(deleteFromStorage)
        }

        allUnpinnedItems = groupedItems
        filteredUnpinnedItems = filteredGroupedItems
        sessionLog = retainedSession
      }
    } catch {
      context.rollback()
      logger.error("Failed to clear recent history: \(String(reflecting: error))")
      return
    }

    Clipboard.shared.clear()
    refreshVisibleItems()
    AppState.shared.popup.close()
  }

  @MainActor
  func clearAll() {
    withLogging("Clearing all history") {
      allPinnedItems.forEach(cleanup)
      allUnpinnedItems.forEach(cleanup)
      allUnpinnedItems.removeAll()
      filteredPinnedItems.removeAll()
      filteredUnpinnedItems.removeAll()
      pinManager.removeAll()
      sessionLog.removeAll()

      do {
        let context = Storage.shared.context
        try context.transaction {
          // Bulk deletion cannot remove children with live inverse relationships.
          try context.delete(
            model: HistoryItemContent.self,
            where: #Predicate { $0.item == nil }
          )
          try context.delete(model: HistoryItem.self)
          try context.delete(model: HistoryItemContent.self)
        }
      } catch {
        logger.error("Failed to clear storage: \(String(reflecting: error))")
      }
      Storage.shared.context.processPendingChanges()
      try? Storage.shared.context.save()
    }

    Clipboard.shared.clear()
    refreshVisibleItems()
    AppState.shared.popup.close()
  }

  @MainActor
  func delete(_ item: HistoryItemDecorator?) {
    guard let item else { return }

    cleanup(item)
    withLogging("Removing history item") {
      deleteFromStorage(item.item)
      Storage.shared.context.processPendingChanges()
      try? Storage.shared.context.save()
    }

    pinManager.remove(item)
    allUnpinnedItems.removeAll { $0 == item }
    filteredPinnedItems.removeAll { $0 == item }
    filteredUnpinnedItems.removeAll { $0 == item }
    sessionLog.removeValues { $0 == item.item }

    updateUnpinnedShortcuts()
  }

  @MainActor
  private func transferContents(from existingItem: HistoryItem, to newItem: HistoryItem) {
    deleteContents(of: newItem)
    newItem.contents = existingItem.contents
    existingItem.contents = []
  }

  @MainActor
  private func deleteFromStorage(_ item: HistoryItem) {
    deleteContents(of: item)
    Storage.shared.context.delete(item)
  }

  @MainActor
  private func deleteContents(of item: HistoryItem) {
    item.contents.forEach(Storage.shared.context.delete)
  }

  @MainActor
  private func cleanup(_ item: HistoryItemDecorator) {
    if AppState.shared.renamingItem == item || AppState.shared.renameSheetItem == item {
      AppState.shared.finishRenaming()
    }
    item.cleanupImages()
  }

  @MainActor
  func select(_ item: HistoryItemDecorator?, flags modifierFlags: NSEvent.ModifierFlags) {
    guard let item else {
      return
    }

    if modifierFlags.isEmpty {
      AppState.shared.popup.close()
      Clipboard.shared.copy(item.item, removeFormatting: Defaults[.removeFormattingByDefault])
      if Defaults[.pasteByDefault] {
        Clipboard.shared.paste()
      }
    } else {
      switch HistoryItemAction(modifierFlags) {
      case .copy:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item)
      case .paste:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item)
        Clipboard.shared.paste()
      case .pasteWithoutFormatting:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item, removeFormatting: true)
        Clipboard.shared.paste()
      case .unknown:
        return
      }
    }

    Task {
      searchQuery = ""
    }
  }

  @MainActor
  func startPasteStack(selection: inout Selection<HistoryItemDecorator>, flags modifierFlags: NSEvent.ModifierFlags) {
    guard AppState.shared.multiSelectionEnabled else { return }
    guard let item = selection.first else { return }
    PasteStack.initializeIfNeeded()

    let stack = PasteStack(items: selection.items, modifierFlags: modifierFlags)
    pasteStack = stack

    logger.info("Initialising PasteStack with \(stack.items.count) items")
    logger.info("Copying \(item.item.title) from PasteStack")

    if modifierFlags.isEmpty {
      AppState.shared.popup.close()
      Clipboard.shared.copy(item.item, removeFormatting: Defaults[.removeFormattingByDefault])
    } else {
      switch HistoryItemAction(modifierFlags) {
      case .copy:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item)
      case .paste:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item)
      case .pasteWithoutFormatting:
        AppState.shared.popup.close()
        Clipboard.shared.copy(item.item, removeFormatting: true)
        Clipboard.shared.paste()
      case .unknown:
        return
      }
    }

    Task {
      searchQuery = ""
    }
  }

  func handlePasteStack() {
    guard let stack = pasteStack else {
      return
    }

    guard let pasted = stack.items.first else {
      pasteStack = nil
      logger.info("PasteStack is empty")
      return
    }

    logger.info("PasteStack pasted \(pasted.item.title)")

    stack.items.removeFirst()

    guard let item = stack.items.first else {
      pasteStack = nil
      logger.info("PasteStack is empty")
      return
    }

    logger.info("Copying \(item.item.title) from PasteStack. \(stack.items.count) items remaining in stack.")

    Task {
      if stack.modifierFlags.isEmpty {
        Clipboard.shared.copy(item.item, removeFormatting: Defaults[.removeFormattingByDefault])
      } else {
        switch HistoryItemAction(stack.modifierFlags) {
        case .copy:
          Clipboard.shared.copy(item.item)
        case .paste:
          Clipboard.shared.copy(item.item)
        case .pasteWithoutFormatting:
          Clipboard.shared.copy(item.item, removeFormatting: true)
        case .unknown:
          return
        }
      }
    }
  }

  func interruptPasteStack() {
    guard pasteStack != nil else {
      return
    }
    logger.info("Interrupting PasteStack")
    pasteStack = nil
  }

  @MainActor
  func createGroup(named name: String, icon: GroupIcon = .init()) throws -> HistoryGroup {
    guard !groups.contains(where: { $0.name == name }) else { throw HistoryGroupNameError.duplicate }

    let context = Storage.shared.context
    let group = HistoryGroup(name: name, icon: icon)
    try context.transaction { context.insert(group) }
    registerGroup(group)
    refreshVisibleItems()
    return group
  }

  @MainActor
  func renameGroup(_ group: HistoryGroup, to name: String, icon: GroupIcon? = nil) throws {
    guard !groups.contains(where: { $0 != group && $0.name == name }) else {
      throw HistoryGroupNameError.duplicate
    }
    try Storage.shared.context.transaction {
      group.name = name
      if let icon { group.icon = icon }
    }
    groups.sort { $0.name < $1.name }
    refreshVisibleItems()
  }

  @MainActor
  func dissolveGroup(_ group: HistoryGroup) throws {
    let navigator = AppState.shared.navigator
    let wasSelected = navigator.selectedGroup == group
    let wasExpanded = expandedGroup == group
    let remainingGroups = groups.filter { $0 != group }
    let movedItems = storedItems.filter { $0.item.group == group }
    let context = Storage.shared.context
    try context.transaction {
      for item in movedItems { item.item.group = nil }
      context.delete(group)
    }
    groups = remainingGroups
    if wasExpanded { expandedGroup = nil }
    refreshVisibleItems()
    if wasSelected { navigator.selectInitialRow() }
  }

  @MainActor
  func revealGroup(_ group: HistoryGroup, selecting item: HistoryItemDecorator?) {
    if isFiltered {
      searchQuery = ""
      searchThrottler.cancel()
      updateSearchResults()
    }
    let state = AppState.shared
    let navigator = state.navigator
    // Keep the destination selected while rows move under the pointer.
    navigator.hoverSelectionWhileKeyboardNavigating = nil
    navigator.isKeyboardNavigating = true
    if let item {
      navigator.select(item: item)
    } else {
      navigator.selectGroup(group)
    }
    navigator.scrollTarget = group.rowID
    navigator.lastMainRowPointer = NSEvent.mouseLocation
    if !state.preview.state.isOpen { state.preview.togglePreview() }
  }

  private func registerGroup(_ group: HistoryGroup) {
    groups.append(group)
    groups.sort { $0.name < $1.name }
  }

  @MainActor
  func move(_ item: HistoryItemDecorator, toGroupNamed name: String?, newGroupIcon: GroupIcon = .init()) throws {
    guard firstStoredItem(where: { $0.item == item.item }) != nil else {
      throw CocoaError(.managedObjectReferentialIntegrity, userInfo: [
        NSLocalizedDescriptionKey: String(localized: "group_item_missing")
      ])
    }
    let context = Storage.shared.context
    let existing = groups.first { $0.name == name }
    let destination = name.map { existing ?? HistoryGroup(name: $0, icon: newGroupIcon) }
    try context.transaction {
      if let destination, existing == nil {
        context.insert(destination)
      }
      item.item.group = destination
    }
    if let destination, existing == nil { registerGroup(destination) }
    if let destination {
      expandedGroup = destination
    }
    refreshVisibleItems()
    if items.contains(item) {
      AppState.shared.navigator.select(item: item)
    } else {
      AppState.shared.navigator.highlightFirst()
    }
  }

  func members(of group: HistoryGroup) -> [HistoryItemDecorator] {
    if isFiltered || !displayedQuery.isEmpty { return items.filter { $0.item.group == group } }
    return membersByGroup[group.rowID] ?? []
  }

  func expand(_ group: HistoryGroup?) {
    guard expandedGroup != group else { return }
    expandedGroup = group
    if displayedQuery != searchQuery {
      // A hover can arrive before the pending search refresh.
      updateSearchResults()
    } else {
      updateNumberedShortcuts(keepingCommonPrefix: true)
    }
  }

  func rename(_ item: HistoryItemDecorator, to name: String) throws {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines).removingScalarsUnsafeForTitleLayout()
    try Storage.shared.context.transaction {
      if trimmed.isEmpty && !item.hasImage {
        item.item.title = item.item.generateTitle()
      }
      item.item.alias = trimmed.isEmpty || trimmed == item.item.title ? nil : trimmed
    }
    item.title = item.item.displayTitle
    refreshVisibleItems()
    if !items.contains(item) {
      AppState.shared.navigator.highlightFirst()
    }
  }

  @MainActor
  func togglePin(_ item: HistoryItemDecorator?) {
    guard let item else { return }

    let wasPinned = item.isPinned
    pinManager.toggle(item)
    guard item.isPinned != wasPinned else { return }

    if wasPinned {
      item.shortcuts = []
      insertUnpinned(item)
    } else {
      allUnpinnedItems.removeAll { $0 == item }
    }

    searchQuery = ""
    refreshVisibleItems()
    if item.isUnpinned {
      AppState.shared.navigator.scrollTarget = item.id
    }
  }

  @MainActor
  func movePin(from source: IndexSet, to destination: Int) {
    guard !isFiltered else { return }
    let indexes = allPinnedItems.indices.filter { allPinnedItems[$0].item.group == nil }
    let insertion = destination < indexes.count ? indexes[destination] : allPinnedItems.count
    pinManager.move(from: IndexSet(source.map { indexes[$0] }), to: insertion)
    updateUnpinnedShortcuts()
  }

  @MainActor
  func updatePin(_ item: HistoryItem, to pin: String) {
    guard let itemDecorator = firstStoredItem(where: { $0.item.id == item.id }) else { return }

    let wasPinned = itemDecorator.isPinned
    pinManager.updatePin(of: itemDecorator, to: pin)
    if !wasPinned && itemDecorator.isPinned {
      allUnpinnedItems.removeAll { $0 == itemDecorator }
    }
    updateShortcuts()
  }

  @MainActor
  private func findSimilarItem(_ item: HistoryItem) -> HistoryItem? {
    if let duplicate = firstStoredItem(where: { $0.item != item && $0.item.supersedes(item) }) {
      return duplicate.item
    }

    return isModified(item)
  }

  private func isModified(_ item: HistoryItem) -> HistoryItem? {
    if let modified = item.modified, sessionLog.keys.contains(modified) {
      return sessionLog[modified]
    }

    return nil
  }

  private func updateSearchResults() {
    filteredPinnedItems = filteredItems(
      from: search.search(string: searchQuery, within: allPinnedItems)
    )
    filteredUnpinnedItems = filteredItems(
      from: search.search(string: searchQuery, within: allUnpinnedItems)
    )

    if isFiltered {
      let matches = Dictionary(grouping: filteredPinnedItems + filteredUnpinnedItems, by: \.title)
      for duplicates in matches.values where duplicates.count > 1 {
        let groups = Dictionary(grouping: duplicates, by: { $0.item.group?.name })
        for (name, entries) in groups {
          for entry in entries where entry.attributedTitle != nil {
            if entries.count == 1, let name {
              entry.titleHint = name
            } else if entry.text != entry.title {
              entry.titleHint = entry.text.shortened(to: 100)
            }
          }
        }
      }
    }

    updateUnpinnedShortcuts()
  }

  private func filteredItems(from results: [Search.SearchResult]) -> [HistoryItemDecorator] {
    results.map { result in
      let item = result.object
      item.highlight(searchQuery, result.ranges, in: result.field)

      return item
    }
  }

  private func firstStoredItem(
    where predicate: (HistoryItemDecorator) -> Bool
  ) -> HistoryItemDecorator? {
    allPinnedItems.first(where: predicate) ?? allUnpinnedItems.first(where: predicate)
  }

  private func insertUnpinned(_ item: HistoryItemDecorator) {
    let sortedItems = sorter.sort(allUnpinnedItems.map(\.item) + [item.item])
    guard let index = sortedItems.firstIndex(of: item.item) else { return }
    allUnpinnedItems.insert(item, at: index)
  }

  private func updateShortcuts() {
    for item in pinManager.pinnedItems {
      if let pin = item.item.pin {
        item.shortcuts = KeyShortcut.create(character: pin)
      }
    }

    refreshVisibleItems()
  }

  private func refreshVisibleItems() {
    if isFiltered {
      updateSearchResults()
    } else {
      updateUnpinnedShortcuts()
    }
  }

  @MainActor
  private func updateTitlesForSpecialSymbols() {
    for item in storedItems where item.item.imageData == nil {
      item.item.title = item.item.generateTitle()
      item.title = item.item.displayTitle
    }
    refreshVisibleItems()
  }

  private func updateUnpinnedShortcuts() {
    let showGroups = !isFiltered && !groups.isEmpty
    visiblePins = showGroups ? pinnedItems.filter { $0.item.group == nil } : pinnedItems
    let recent = showGroups ? unpinnedItems.filter { $0.item.group == nil } : unpinnedItems
    // Reuse the folder counts' member lists for hover, keyboard navigation and shortcuts.
    var sections: [UUID: [HistoryItemDecorator]] = [:]
    if showGroups {
      for item in items {
        if let group = item.item.group {
          sections[group.rowID, default: []].append(item)
        }
      }
    }
    membersByGroup = sections
    let folders = showGroups ? groups.map { HistoryRow.group($0, count: sections[$0.rowID]?.count ?? 0) } : []
    scrollRows = folders + recent.map(HistoryRow.item)
    displayedQuery = searchQuery

    updateNumberedShortcuts(keepingCommonPrefix: false)
  }

  private func updateNumberedShortcuts(keepingCommonPrefix: Bool) {
    var next = Array(scrollRows.lazy.compactMap(\.entry).filter { $0.isVisible && $0.isUnpinned }.prefix(9))
    if next.count < 9, !isFiltered, let group = expandedGroup {
      let members = self.members(of: group).lazy.filter { $0.isVisible && $0.isUnpinned }
      next.append(contentsOf: members.prefix(9 - next.count))
    }

    let kept = keepingCommonPrefix ? zip(numberedItems, next).prefix(while: { $0.0 == $0.1 }).count : 0
    for item in numberedItems.dropFirst(kept) where item.isUnpinned { item.shortcuts = [] }
    numberedItems = next
    for (index, item) in next.enumerated().dropFirst(kept) {
      item.shortcuts = KeyShortcut.create(character: String(index + 1))
    }
  }
}
