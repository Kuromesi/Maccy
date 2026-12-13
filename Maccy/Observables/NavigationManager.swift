import Foundation
import SwiftUI

// Keep the open sidebar only while the pointer is crossing rows to reach it.
struct PreviewPointerPath {
  private var samples: [(point: NSPoint, time: TimeInterval)] = []
  static let grace: TimeInterval = 0.065

  mutating func record(_ point: NSPoint, at time: TimeInterval) {
    samples.removeAll { time - $0.time > Self.grace }
    samples.append((point, time))
  }

  func isHeading(toward side: SlideoutPlacement, from origin: NSPoint, to point: NSPoint, at time: TimeInterval) -> Bool {
    guard let start = samples.first(where: { time - $0.time <= Self.grace })?.point else { return false }
    let sign: CGFloat = side == .left ? -1 : 1
    let distance = sign * (point.x - start.x)
    return distance >= 10 && distance > abs(point.y - start.y)
      && sign * (point.x - origin.x) > abs(point.y - origin.y)
  }
}

@Observable
class NavigationManager: ItemsContainer { // swiftlint:disable:this type_body_length
  private var history: History
  private var footer: Footer

  init(history: History, footer: Footer) {
    self.history = history
    self.footer = footer
  }

  var selection: Selection<HistoryItemDecorator> = Selection() {
    willSet {
      selection.forEach { _, item in item.selectionIndex = -1 }
      newValue.forEach { index, item in item.selectionIndex = index }
    }
  }

  var scrollTarget: UUID?
  var items: [HistoryItemDecorator] {
    if let group = selectedMemberGroup { return history.members(of: group) }
    return history.navigationRows.compactMap(\.entry)
  }
  var selectedMemberGroup: HistoryGroup? {
    guard !history.isFiltered,
          let group = leadHistoryItem?.item.group, group == history.expandedGroup else { return nil }
    return group
  }
  @ObservationIgnored var lastMainRowPointer: NSPoint? {
    didSet { returningFromIconPicker = false }
  }
  @ObservationIgnored var returningFromIconPicker = false
  @ObservationIgnored var previewPath = PreviewPointerPath()

  var pointerIsHeadingToPreview: Bool {
    let preview = AppState.shared.preview
    guard preview.state.isOpen, let origin = lastMainRowPointer else { return false }
    // The first move after dismissal can cross the footer before we have two motion samples.
    if returningFromIconPicker {
      let point = NSEvent.mouseLocation
      let toward = preview.placement == .left ? origin.x - point.x : point.x - origin.x
      return toward >= abs(point.y - origin.y)
    }
    return previewPath.isHeading(
      toward: preview.placement, from: origin, to: NSEvent.mouseLocation, at: ProcessInfo.processInfo.systemUptime
    )
  }

  private(set) var selectedGroup: HistoryGroup? {
    didSet {
      if oldValue != selectedGroup { lastMainRowPointer = nil }
    }
  }
  var hasPreview: Bool { selectedGroup != nil || leadHistoryItem != nil || pasteStackSelected }
  var leadSelection: UUID? {
    if let selectedGroup { return selectedGroup.rowID }
    if let item = leadHistoryItem {
      return item.id
    }
    if let footerItem = footer.selectedItem {
      return footerItem.id
    }
    return history.pasteStack?.id
  }
  private(set) var leadHistoryItem: HistoryItemDecorator? {
    didSet {
      guard oldValue?.id != leadHistoryItem?.id else { return }
      lastMainRowPointer = nil

      // Announce the visual selection change, keeping repeated navigation updates concise.
      if let item = leadHistoryItem {
        announceForAccessibility {
          var parts = [item.hasImage ?
                       NSLocalizedString("history_item_image_accessibility_generic", comment: "") :
                       item.title]
          if let application = item.application {
            parts.append(application)
          }
          if item.isPinned {
            parts.append(NSLocalizedString("history_item_pinned_accessibility_value", comment: ""))
          }
          return parts.joined(separator: ", ")
        }
      }

      let preview = AppState.shared.preview
      if leadHistoryItem != nil {
        preview.resetAutoOpenSuppression()
        preview.startAutoOpen()
      } else {
        preview.cancelAutoOpen()
      }
    }
  }

  var pasteStackSelected: Bool {
    return leadSelection != nil && leadSelection == history.pasteStack?.id
  }

  var isManualMultiSelect: Bool = false
  var isMultiSelectInProgress: Bool {
    return isManualMultiSelect || selection.count > 1
  }
  var isDragAndDropInProgress: Bool = false {
    didSet {
      updateSelectionState()
    }
  }

  var hoverSelectionWhileKeyboardNavigating: UUID?
  var isKeyboardNavigating: Bool = true {
    didSet {
      updateSelectionState()
    }
  }
  
  private func updateSelectionState() {
    if !isKeyboardNavigating && !isMultiSelectInProgress && !isDragAndDropInProgress,
       let hoverSelection = hoverSelectionWhileKeyboardNavigating {
      hoverSelectionWhileKeyboardNavigating = nil
      select(id: hoverSelection)
    }
  }

  var isFirstItemHighlighted: Bool {
    let first = selectedMemberGroup == nil ? history.navigationRows.first?.id : firstVisibleItem?.id
    return first == leadSelection
  }

  func select(id: UUID) {
    if let row = history.navigationRows.first(where: { $0.id == id }) {
      select(row: row)
    } else if !history.isFiltered, let group = history.expandedGroup,
              let member = history.members(of: group).first(where: { $0.id == id }) {
      select(item: member)
    } else if let item = footer.items.first(where: { $0.id == id }) {
      select(item: nil, footerItem: item)
    } else {
      select(item: nil, footerItem: nil)
    }
  }

  func select(item: HistoryItemDecorator? = nil, footerItem: FooterItem? = nil) {
    withTransaction(Transaction()) {
      selectWithoutScrolling(item: item, footerItem: footerItem)
      scrollTarget = selectedMemberGroup == nil ? item?.id : nil
    }
  }

  func addToSelection(item: HistoryItemDecorator) {
    var newSelectionState = selection
    var newLeadItem = leadHistoryItem

    if item.isSelected {
      if newSelectionState.count <= 1 {
        isManualMultiSelect = !isManualMultiSelect
      } else {
        newSelectionState.remove(item)
        if item == newLeadItem {
          newLeadItem = newSelectionState.items.last ?? leadHistoryItem
        }
      }
    } else {
      newSelectionState.add(item)
      newLeadItem = item
    }

    withTransaction(Transaction()) {
      selectedGroup = nil
      selection = newSelectionState
      leadHistoryItem = newLeadItem
      showGroup(newLeadItem?.item.group)
      scrollTarget = selectedMemberGroup == nil ? leadSelection : nil
    }
  }

  func extendSelection(
    from fromItem: HistoryItemDecorator,
    to toItem: HistoryItemDecorator,
    isRange: Bool
  ) {
    var newSelectionState = selection

    if isRange {
      if let itemRange = visibleBetween(
        from: fromItem,
        to: toItem,
        inOrder: false
      ) {
        newSelectionState = Selection(items: itemRange)
      }
    } else {
      if toItem.isSelected {
        newSelectionState.remove(fromItem)
      } else {
        newSelectionState.add(toItem)
      }
    }

    withTransaction(Transaction()) {
      selection = newSelectionState
      leadHistoryItem = toItem
      showGroup(toItem.item.group)
      scrollTarget = selectedMemberGroup == nil ? leadSelection : nil
    }
  }

  func selectWithoutScrolling(id: UUID) {
    if let stack = history.pasteStack,
       stack.id == id {
      selectWithoutScrolling(item: nil, footerItem: nil)
    } else if let group = history.groups.first(where: { $0.rowID == id }) {
      selectGroup(group)
    } else if let item = history.items.first(where: { $0.id == id }) {
      if !isMultiSelectInProgress {
        selectWithoutScrolling(item: item, footerItem: nil)
      }
    } else if let item = footer.items.first(where: { $0.id == id }) {
      selectWithoutScrolling(item: nil, footerItem: item)
    } else {
      selectWithoutScrolling(item: nil, footerItem: nil)
    }
  }

  func selectWithoutScrolling(
    item: HistoryItemDecorator? = nil,
    footerItem: FooterItem? = nil,
    group: HistoryGroup? = nil
  ) {
    selectedGroup = group
    if let item = item {
      selectInHistory(item)
    } else if let footerItem = footerItem {
      selectInFooter(footerItem)
    } else {
      leadHistoryItem = nil
      selection = .init()
      footer.selectedItem = nil
    }
    showGroup(group ?? item?.item.group)
  }

  private func showGroup(_ group: HistoryGroup?) {
    history.expand(history.isFiltered ? nil : group)
  }

  func selectGroup(_ group: HistoryGroup) {
    hoverSelectionWhileKeyboardNavigating = nil
    guard selectedGroup != group else {
      showGroup(group)
      return
    }
    isManualMultiSelect = false
    selectWithoutScrolling(group: group)
    announceForAccessibility { group.name }
    AppState.shared.preview.resetAutoOpenSuppression()
    AppState.shared.preview.startAutoOpen()
  }

  func select(row: HistoryRow?) {
    switch row {
    case .group(let group, _):
      selectGroup(group)
      scrollTarget = group.rowID
    case .item(let item): select(item: item)
    case nil: select()
    }
  }

  func selectInitialRow() {
    if let item = history.firstRecentItem ?? history.visiblePins.first {
      selectWithoutScrolling(item: item)
      scrollTarget = history.scrollRows.first?.id
    } else {
      select(row: history.scrollRows.first)
    }
  }

  private func selectInHistory(_ item: HistoryItemDecorator) {
    leadHistoryItem = item
    selection = .init(items: [item])
    footer.selectedItem = nil
  }

  private func selectInFooter(_ item: FooterItem) {
    leadHistoryItem = nil
    if !isMultiSelectInProgress {
      selection = .init()
    }
    footer.selectedItem = item
  }

  private func selectFromKeyboardNavigation(
    item: HistoryItemDecorator? = nil,
    footerItem: FooterItem? = nil
  ) {
    isKeyboardNavigating = true
    isManualMultiSelect = false
    select(item: item, footerItem: footerItem)
  }

  private func extendHistorySelectionFromKeyboardNavigation(
    from fromItem: HistoryItemDecorator,
    to toItem: HistoryItemDecorator,
    isRange: Bool
  ) {
    isKeyboardNavigating = true
    extendSelection(from: fromItem, to: toItem, isRange: isRange)
  }

  func highlightFirst() {
    if selectedMemberGroup == nil {
      selectRowFromKeyboard(history.navigationRows.first)
    } else if let first = firstVisibleItem {
      selectFromKeyboardNavigation(item: first)
    }
  }

  private func selectRowFromKeyboard(_ row: HistoryRow?) {
    isKeyboardNavigating = true
    isManualMultiSelect = false
    select(row: row)
  }

  func highlightPrevious() {
    if selectedMemberGroup != nil, let item = leadHistoryItem {
      if let previous = visibleItem(before: item) { selectFromKeyboardNavigation(item: previous) }
      return
    }
    guard let lead = leadSelection else { return }

    let rows = history.navigationRows
    if let index = rows.firstIndex(where: { $0.id == lead }) {
      if index > 0 {
        selectRowFromKeyboard(rows[index - 1])
      } else if history.pasteStack != nil {
        selectWithoutScrolling(item: nil)
      } else {
        highlightFirst()
      }
    } else if let footerItem = footer.firstVisibleItem(where: { $0.id == lead }) {
      if let nextItem = footer.visibleItem(before: footerItem) {
        selectFromKeyboardNavigation(footerItem: nextItem)
      } else if let last = rows.last {
        selectRowFromKeyboard(last)
      }
    }
  }

  func highlightNext(allowCycle: Bool = false) {
    if !allowCycle, selectedMemberGroup != nil, let item = leadHistoryItem {
      if let next = visibleItem(after: item) { selectFromKeyboardNavigation(item: next) }
      return
    }
    guard let lead = leadSelection else { return }

    let visibleRows = history.navigationRows
    let rows = allowCycle ? visibleRows.filter { $0.entry != nil } : visibleRows
    if allowCycle && (selectedGroup != nil || selectedMemberGroup != nil) {
      if let first = rows.first { selectRowFromKeyboard(first) }
      return
    }

    if leadSelection == history.pasteStack?.id {
      selectRowFromKeyboard(rows.first)
      return
    }

    if let index = rows.firstIndex(where: { $0.id == lead }) {
      if index + 1 < rows.count {
        selectRowFromKeyboard(rows[index + 1])
      } else if let nextItem = footer.firstVisibleItem {
        selectFromKeyboardNavigation(footerItem: nextItem)
      } else if allowCycle {
        selectRowFromKeyboard(rows.first)
      }
    } else if let footerItem = footer.firstVisibleItem(where: { $0.id == lead }) {
      if let nextItem = footer.visibleItem(after: footerItem) {
        selectFromKeyboardNavigation(footerItem: nextItem)
      } else if let nextItem = footer.firstVisibleItem {
        selectFromKeyboardNavigation(footerItem: nextItem)
      } else if allowCycle {
        // End of footer; cycle to the beginning
        selectRowFromKeyboard(rows.first)
      }
    }
  }

  func highlightLast() {
    if selectedMemberGroup != nil {
      if let last = lastVisibleItem { selectFromKeyboardNavigation(item: last) }
      return
    }
    guard let lead = leadSelection else { return }

    let rows = history.navigationRows
    if rows.contains(where: { $0.id == lead }) {
      if lead == rows.last?.id,
         let nextItem = footer.firstVisibleItem {
        selectFromKeyboardNavigation(footerItem: nextItem)
      } else {
        selectRowFromKeyboard(rows.last)
      }
    } else if footer.selectedItem != nil {
      selectFromKeyboardNavigation(footerItem: footer.lastVisibleItem)
    } else {
      selectFromKeyboardNavigation(footerItem: footer.firstVisibleItem)
    }
  }

  func moveHorizontally(toward direction: SlideoutPlacement) -> Bool {
    let preview = AppState.shared.preview
    if let group = selectedMemberGroup {
      guard direction != preview.placement else { return false }
      isKeyboardNavigating = true
      select(id: group.rowID)
      return true
    }
    guard !history.isFiltered, let group = selectedGroup else { return false }

    var placement = preview.placement
    if !preview.state.isOpen, let window = preview.nswindow {
      placement = preview.computePlacement(
        contentX: preview.closedOriginX(for: window.frame),
        expandedWidth: preview.contentWidth + preview.slideoutWidth,
        in: window.screen?.visibleFrame
      )
    }
    guard direction == placement else { return false }

    if !preview.state.isOpen { preview.togglePreview() }
    if let first = history.members(of: group).first(where: \.isVisible) {
      selectFromKeyboardNavigation(item: first)
    }
    return true
  }

  func extendHighlightToNext() {
    if let leadSelection,
       let leadItem = firstVisibleItem(where: {$0.id == leadSelection}) {
      guard let nextItem = visibleItem(after: leadItem) else { return }
      extendHistorySelectionFromKeyboardNavigation(from: leadItem, to: nextItem, isRange: false)
    } else {
      highlightNext()
    }
  }

  func extendHighlightToPrevious() {
    if let leadSelection,
       let leadItem = firstVisibleItem(where: {$0.id == leadSelection}) {
      guard let nextItem = visibleItem(before: leadItem) else { return }
      extendHistorySelectionFromKeyboardNavigation(from: leadItem, to: nextItem, isRange: false)
    } else {
      highlightPrevious()
    }
  }

  func extendHighlightToFirst() {
    if let leadSelection,
       let leadItem = firstVisibleItem(where: {$0.id == leadSelection}) {
      guard let nextItem = firstVisibleItem else { return }
      extendHistorySelectionFromKeyboardNavigation(from: leadItem, to: nextItem, isRange: true)
    } else {
      highlightFirst()
    }
  }

  func extendHighlightToLast() {
    if let leadSelection,
       let leadItem = firstVisibleItem(where: {$0.id == leadSelection}) {
      guard let nextItem = lastVisibleItem else { return }
      extendHistorySelectionFromKeyboardNavigation(from: leadItem, to: nextItem, isRange: true)
    } else {
      highlightFirst()
    }
  }

}
