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
  @State private var recentFooterHeight: CGFloat = 0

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
    let hasGroups = !appState.history.isFiltered && !appState.history.groups.isEmpty
    let recentIndex = hasGroups ? appState.history.firstRecentItem.flatMap { recent in
      rows.firstIndex { $0.id == recent.id }
    } : nil
    let topSeparatorVisible = !historyEmpty && (topPinsVisible || pasteStackVisible)
    let bottomSeparatorVisible = !historyEmpty && bottomPinsVisible
    let scrollTopPadding = topSeparatorVisible ? Popup.verticalSeparatorPadding : topPadding
    let scrollBottomPadding = bottomSeparatorVisible ? Popup.verticalSeparatorPadding : bottomPadding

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

      if hasGroups {
        Button(action: appState.history.toggleGroupSection) {
          HStack(spacing: 5) {
            Image(systemName: appState.history.groupSectionCollapsed ? "chevron.right" : "chevron.down")
              .font(.caption2)
            Text("group_section")
          }
          .font(.caption.weight(.medium))
          .foregroundStyle(.secondary)
          .padding(.horizontal, 10)
          .padding(.vertical, 3)
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("group_section"))
        .accessibilityValue(appState.history.groupSectionCollapsed ? Text("group_collapsed") : Text("group_expanded"))
        .accessibilityIdentifier("history-group-section")
        .disabled(appState.editingText)
        .excludeFromWindowMovableByBackground()
      }
    }
    .padding(.top, topSeparatorVisible ? topPadding : 0)
    .readHeight(appState, into: \.popup.extraTopHeight)

    ScrollView {
      ScrollViewReader { proxy in
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionFooters) {
          if let recentIndex, recentIndex > 0 {
            Section {
              historyRows(rows, in: 0..<recentIndex, hasGroups: hasGroups, footerHeight: recentFooterHeight)
            } footer: {
              // Leave room for one folder, the divider and the thumbnail's native vertical insets.
              let available = windowSize.height - appState.popup.fixedHeight - scrollTopPadding - scrollBottomPadding
                - Popup.itemHeight - 2 * Popup.verticalSeparatorPadding - 1 - 2 * Popup.verticalPadding
              VStack(alignment: .leading, spacing: 0) {
                separator()
                historyRow(rows, at: recentIndex, hasGroups: hasGroups, maximumThumbnailHeight: max(Popup.itemHeight, available))
              }
              .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { recentFooterHeight = $0 }
              .zIndex(1)
            }
            historyRows(rows, in: (recentIndex + 1)..<rows.count, hasGroups: hasGroups)
          } else {
            historyRows(rows, in: rows.indices, hasGroups: hasGroups)
          }
        }
        .padding(.top, scrollTopPadding)
        .padding(.bottom, scrollBottomPadding)
        .task(id: appState.navigator.scrollTarget) {
          guard appState.navigator.scrollTarget != nil else { return }

          try? await Task.sleep(for: .milliseconds(10))
          guard !Task.isCancelled else { return }

          if let selection = appState.navigator.scrollTarget {
            let beforeRecent = rows.prefix(recentIndex ?? 0).contains { $0.id == selection }
            proxy.scrollTo(selection, anchor: beforeRecent ? .center : nil)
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
        // Calculate the total height inside a scroll view.
        .background {
          GeometryReader { geo in
            Color.clear
              .task(id: appState.popup.needsResize) {
                try? await Task.sleep(for: .milliseconds(10))
                guard !Task.isCancelled else { return }

                if appState.popup.needsResize {
                  appState.popup.resize(height: geo.size.height)
                }
              }
          }
        }
      }
      .contentMargins(.leading, 10, for: .scrollIndicators)
      .contentMargins(.top, scrollTopPadding, for: .scrollIndicators)
      .contentMargins(.bottom, scrollBottomPadding, for: .scrollIndicators)
    }
    .accessibilityIdentifier("history-scroll-view")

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

  private func historyRows(
    _ rows: [HistoryRow], in range: Range<Int>, hasGroups: Bool, footerHeight: CGFloat? = nil
  ) -> some View {
    EnumeratedForEach(data: rows[range]) { _, offset in
      let row = historyRow(rows, at: range.lowerBound + offset, hasGroups: hasGroups)
      if let footerHeight {
        // Mask only the pixels that would scroll behind the pinned recent item; keep the window's glass visible.
        row.mask {
          GeometryReader { geometry in
            let bottom = (geometry.bounds(of: .scrollView)?.maxY ?? .infinity) - footerHeight
            Rectangle().frame(height: max(0, min(geometry.size.height, bottom)))
          }
        }
      } else {
        row
      }
    }
  }

  @ViewBuilder
  private func historyRow(
    _ rows: [HistoryRow], at index: Int, hasGroups: Bool, maximumThumbnailHeight: CGFloat? = nil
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
        .padding(.leading, hasGroups && item.item.group != nil ? 18 : 0)
      case .group(let group, let count):
        HistoryGroupRow(group: group, count: count)
      }
    }
    .id(row.id)
  }
}
