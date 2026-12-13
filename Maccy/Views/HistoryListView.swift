import Defaults
import SwiftUI

struct HistoryListView: View {
  @Binding var searchQuery: String
  @FocusState.Binding var searchFocused: Bool

  @Environment(AppState.self) private var appState
  @Environment(ModifierFlags.self) private var modifierFlags
  @Environment(\.scenePhase) private var scenePhase

  @Default(.pinTo) private var pinTo
  @Default(.windowSize) private var windowSize
  @Default(.showFooter) private var showFooter
  @State private var hoveringSearchGroup = false

  private var pinnedItems: [HistoryItemDecorator] {
    appState.history.visiblePins
  }

  private var pinsVisible: Bool {
    return !pinnedItems.isEmpty
  }

  private var pasteStackVisible: Bool {
    if let stack = appState.history.pasteStack,
       !stack.items.isEmpty {
      return true
    }
    return false
  }

  private var topPadding: CGFloat {
    return Popup.verticalSeparatorPadding
  }

  private var bottomPadding: CGFloat {
    return showFooter
      ? Popup.verticalSeparatorPadding
      : (Popup.verticalSeparatorPadding - 1)
  }

  private func topSeparator() -> some View {
    Divider()
      .padding(.horizontal, Popup.horizontalSeparatorPadding)
      .padding(.top, Popup.verticalSeparatorPadding)
  }

  @ViewBuilder
  private func bottomSeparator() -> some View {
    Divider()
      .padding(.horizontal, Popup.horizontalSeparatorPadding)
      .padding(.bottom, Popup.verticalSeparatorPadding)
  }

  @ViewBuilder
  private func separator() -> some View {
    Divider()
      .padding(.horizontal, Popup.horizontalSeparatorPadding)
      .padding(.vertical, Popup.verticalSeparatorPadding)
  }

  var body: some View {
    let topPinsVisible = pinTo == .top && pinsVisible
    let bottomPinsVisible = pinTo == .bottom && pinsVisible
    let rows = appState.history.scrollRows
    let historyEmpty = rows.isEmpty
    // With only folders, only recent items, or search results, use the full scroll view.
    let split = rows.firstIndex { $0.entry != nil } ?? 0
    let topSeparatorVisible = !historyEmpty && (topPinsVisible || pasteStackVisible)
    let bottomSeparatorVisible = !historyEmpty && bottomPinsVisible
    let scrollBottomPadding = bottomSeparatorVisible ? Popup.verticalSeparatorPadding : bottomPadding
    let panelHeight = appState.popup.preferredHeight(for: appState.popup.height)

    VStack(spacing: 0) {
      if let stack = appState.history.pasteStack,
         !stack.items.isEmpty {
        PasteStackView(stack: stack)

        if topPinsVisible {
          separator()
        }
      }

      if topPinsVisible {
        PinsView(items: pinnedItems)
      }

      if topSeparatorVisible {
        topSeparator()
      } else if showFooter && historyEmpty {
        Spacer()
          .frame(height: Popup.verticalSeparatorPadding)
      }
    }
    .padding(.top, topSeparatorVisible ? topPadding : 0)
    .readHeight(appState, into: \.popup.extraTopHeight)

    ScrollViewReader { proxy in
      GeometryReader { geometry in
        // Use the saved ceiling for auto-sizing, and the live frame during a manual resize.
        let budget = appState.preview.resizingMode == .none
          ? windowSize.height - appState.popup.fixedHeight : geometry.size.height
        let separatorHeight = split > 0 ? 2 * Popup.verticalSeparatorPadding + 1 : 0
        let available = budget - topPadding - scrollBottomPadding - separatorHeight
        let recentHeight = max(CGFloat(rows.count - split) * Popup.itemHeight,
                               appState.popup.listHeight - scrollBottomPadding)
        let folderHeight = Popup.groupViewportHeight(count: split, availableHeight: available, recentHeight: recentHeight)
        let thumbnailLimit = max(Popup.itemHeight, available - folderHeight) - 2 * Popup.verticalPadding
        VStack(spacing: 0) {
          VStack(spacing: 0) {
            if split > 0 {
              ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                  historyRows(rows, in: 0..<split)
                }
              }
              .scrollBounceBehavior(.basedOnSize)
              .frame(height: folderHeight)
              .padding(.top, topPadding)
              .accessibilityIdentifier("history-groups-scroll-view")
              separator()
            }
          }
          .readHeight(appState, into: \.popup.groupListHeight)

          ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
              searchFeedback
              historyRows(rows, in: split..<rows.count, thumbnailLimit: thumbnailLimit)
            }
            .padding(.top, split > 0 ? 0 : topPadding)
            .padding(.bottom, scrollBottomPadding)
            .readHeight(appState, into: \.popup.listHeight)
            .scrollContent(in: appState.popup.recentRegion, popup: appState.popup)
          }
          .contentMargins(.leading, 10, for: .scrollIndicators)
          .contentMargins(.top, split > 0 ? 0 : topPadding, for: .scrollIndicators)
          .contentMargins(.bottom, scrollBottomPadding, for: .scrollIndicators)
          .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
            appState.popup.recentRegion.viewport = $0
          }
          .accessibilityIdentifier("history-scroll-view")
        }
      }
      .task(id: appState.navigator.scrollTarget) {
        guard let target = appState.navigator.scrollTarget else { return }
        try? await Task.sleep(for: .milliseconds(10))
        guard !Task.isCancelled else { return }
        proxy.scrollTo(target)
        // Initial selection highlights the latest copy while revealing the first folder.
        if split > 0, target == rows.first?.id, appState.navigator.leadSelection == rows[split].id {
          proxy.scrollTo(rows[split].id, anchor: .top)
        }
        appState.navigator.scrollTarget = nil
      }
    }
    .onChange(of: scenePhase) {
      if scenePhase == .active {
        searchFocused = true
        appState.navigator.isKeyboardNavigating = true
        appState.navigator.selectInitialRow()
        appState.preview.enableAutoOpen()
        appState.preview.resetAutoOpenSuppression()
        appState.preview.startAutoOpen()
      } else {
        modifierFlags.flags = []
        appState.navigator.isKeyboardNavigating = true
        appState.preview.cancelAutoOpen()
      }
    }
    .task(id: panelHeight) {
      appState.appDelegate?.panel.verticallyResize(to: panelHeight)
    }

    VStack(spacing: 0) {
      if bottomSeparatorVisible {
        bottomSeparator()
      }

      if bottomPinsVisible {
        PinsView(items: pinnedItems)
      }
    }
    .padding(.bottom, bottomPinsVisible ? bottomPadding : 0)
    .readHeight(appState, into: \.popup.extraBottomHeight)
  }

  @ViewBuilder
  private var searchFeedback: some View {
    // Opening the folder is separate from Return, which still copies the first result.
    if let group = appState.history.matchingGroup {
      Button {
        appState.history.revealGroup(group, selecting: nil)
      } label: {
        HStack(spacing: 6) {
          Image(systemName: "folder")
          Text(verbatim: group.name).lineLimit(1).truncationMode(.middle)
          Spacer()
          Text("group_open").font(.caption).foregroundStyle(.secondary).fixedSize()
        }
        .padding(.horizontal, 10)
        .frame(minHeight: Popup.itemHeight)
        .contentShape(Rectangle())
        .background(Color.secondary.opacity(hoveringSearchGroup ? 0.15 : 0), in: .rect(cornerRadius: Popup.cornerRadius))
      }
      .buttonStyle(.plain)
      .disabled(appState.renamingItem != nil)
      .onHover { hoveringSearchGroup = $0 }
      .accessibilityIdentifier("history-open-matched-group")
    }
    if appState.history.hasNoSearchResults {
      Text("search_empty_hint")
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .frame(minHeight: Popup.itemHeight)
    }
  }

  private func historyRows(
    _ rows: [HistoryRow], in range: Range<Int>, thumbnailLimit: CGFloat? = nil
  ) -> some View {
    EnumeratedForEach(data: rows[range]) { _, offset in
      historyRow(rows, at: range.lowerBound + offset, maximumThumbnailHeight: thumbnailLimit)
    }
  }

  @ViewBuilder
  private func historyRow(
    _ rows: [HistoryRow], at index: Int, maximumThumbnailHeight: CGFloat? = nil
  ) -> some View {
    let row = rows[index]
    Group {
      switch row {
      case .item(let item):
        HistoryItemView(
          item: item,
          previous: index > 0 ? rows[index - 1].entry : nil,
          next: index + 1 < rows.count ? rows[index + 1].entry : nil,
          index: index,
          maximumThumbnailHeight: maximumThumbnailHeight
        )
        .scrollRow(item, in: appState.popup.recentRegion)
      case .group(let group, let count):
        HistoryGroupRow(group: group, count: count)
      }
    }
    .id(row.id)
  }
}

extension View {
  func scrollContent(in region: ScrollRegion, popup: Popup) -> some View {
    coordinateSpace(name: ObjectIdentifier(region))
      .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin in
        region.contentOrigin = origin
        popup.contentMoved(in: region)
      }
  }

  func scrollRow(_ item: HistoryItemDecorator, in region: ScrollRegion) -> some View {
    // Resolve actual row bounds only when scrolling stops. Images have variable heights.
    background {
      GeometryReader { row in
        Color.clear.onReceive(region.locateRow) { point in
          guard row.frame(in: .named(ObjectIdentifier(region))).contains(point) else { return }
          region.hit = item
        }
      }
      .allowsHitTesting(false)
    }
  }
}
