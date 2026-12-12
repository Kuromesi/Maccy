import SwiftUI

struct SlideoutContentView: View {
  @Environment(AppState.self) private var appState

  private var selectedGroup: HistoryGroup? {
    guard !appState.history.isFiltered else { return nil }
    return appState.navigator.selectedGroup ?? appState.navigator.selectedMemberGroup
  }

  var body: some View {
    let group = selectedGroup
    let item = appState.navigator.leadHistoryItem
    Group {
      if let group {
        GroupPreviewView(group: group, members: appState.history.members(of: group), selectedMember: item)
          .id(group.rowID)
      } else {
        VStack {
          ToolbarView()
            .disabled(appState.renamingItem != nil)

          if let item {
            PreviewItemView(item: item)
          } else if let pasteStack = appState.history.pasteStack,
            appState.navigator.pasteStackSelected {
            PasteStackPreviewView(pasteStack: pasteStack)
          }
        }
      }
    }
    .padding(.horizontal)
    .padding(.bottom)
    .padding(.top, Popup.verticalPadding)
  }
}

private struct GroupPreviewView: View {
  @Environment(AppState.self) private var appState
  @State private var truncatedTitle: UUID?
  @State private var groupTitleHeight = Popup.itemHeight
  @State private var memberContentHeight: CGFloat?
  @State private var metadataItem: HistoryItemDecorator?

  let group: HistoryGroup
  let members: [HistoryItemDecorator]
  let selectedMember: HistoryItemDecorator?

  var body: some View {
    GeometryReader { geometry in
      let spacing: CGFloat = 6
      let rowHeight = Popup.itemHeight
      let available = geometry.size.height
      let stacksTools = !members.isEmpty && geometry.size.width < 240
      let toolsHeight = stacksTools ? rowHeight : 0
      let titleLimit = max(
        rowHeight,
        min(available * 0.4, available - 3 * rowHeight - toolsHeight - 2 * spacing)
      )
      let headerHeight = min(groupTitleHeight, titleLimit) + toolsHeight
      let remaining = available - headerHeight - 2 * spacing
      // Show three rows when possible, keeping two lines for compact details.
      let minimumDetails = min(max(available / 3, 4 * rowHeight), max(2 * rowHeight, remaining - 3 * rowHeight))
      let rows = ((remaining - minimumDetails) / rowHeight).rounded(.down)
      let listSpace = members.isEmpty ? max(rowHeight, remaining) : max(1, rows) * rowHeight
      let measureMembers = CGFloat(members.count) * rowHeight < listSpace
      let listHeight = measureMembers
        ? min(listSpace, max(rowHeight, memberContentHeight ?? listSpace))
        : listSpace
      // Short groups leave the rest of the sidebar available for the original and metadata.
      let detailHeight = max(0, available - headerHeight - listHeight - 2 * spacing)

      VStack(alignment: .leading, spacing: spacing) {
        header(titleHeight: titleLimit, stacksTools: stacksTools)
        memberList(measuresContent: measureMembers, showsInlineMove: !stacksTools)
          .frame(height: listHeight)
          .readHeight(appState, into: \.popup.memberListHeight)
        if !members.isEmpty {
          VStack(alignment: .leading, spacing: 0) {
            if let selectedMember {
              memberDetails(selectedMember, height: detailHeight, compact: stacksTools)
                .id(selectedMember.id)
            }
          }
          // Keep the member list in place as selection changes the details.
          .frame(height: detailHeight, alignment: .topLeading)
          .contentShape(Rectangle())
          .onHover { hovering in
            if hovering { appState.navigator.pendingMemberHover = nil }
          }
        }
      }
    }
    .onPreferenceChange(SidebarTitleTruncation.self) { truncatedTitle = $0 }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("history-group-sidebar")
  }

  private func memberList(measuresContent: Bool, showsInlineMove: Bool) -> some View {
    ScrollViewReader { scroll in
      ScrollView {
        if measuresContent {
          VStack(alignment: .leading, spacing: 0) { memberRows(showsInlineMove: showsInlineMove) }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { memberContentHeight = $0.rounded(.up) }
        } else {
          LazyVStack(alignment: .leading, spacing: 0) { memberRows(showsInlineMove: showsInlineMove) }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .accessibilityIdentifier("history-group-members")
      .onHover { hovering in
        if !hovering {
          appState.navigator.lastMemberRowPointer = nil
          appState.navigator.pendingMemberHover = nil
        }
      }
      .onMouseMove {
        let navigator = appState.navigator
        if let pending = navigator.hoverSelectionWhileKeyboardNavigating,
           !members.contains(where: { $0.id == pending }) {
          navigator.hoverSelectionWhileKeyboardNavigating = nil
        }
        navigator.isKeyboardNavigating = false
      }
      .onChange(of: appState.navigator.leadHistoryItem?.id, initial: true) { _, id in
        if let id, appState.navigator.isKeyboardNavigating {
          scroll.scrollTo(id)
        }
      }
      .onChange(of: appState.renamingItem?.id) { _, id in
        if let id { scroll.scrollTo(id, anchor: .top) }
      }
    }
  }

  @ViewBuilder
  private func memberRows(showsInlineMove: Bool) -> some View {
    if members.isEmpty {
      Text("group_empty_hint").font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    EnumeratedForEach(data: members) { member, index in
      HistoryItemView(
        item: member,
        previous: index > 0 ? members[index - 1] : nil,
        next: index + 1 < members.count ? members[index + 1] : nil,
        index: index,
        isGroupSidebarMember: true,
        showsInlineMove: showsInlineMove
      )
      .id(member.id)
    }
  }

  @ViewBuilder
  private func header(titleHeight: CGFloat, stacksTools: Bool) -> some View {
    let title = ScrollView {
      groupTitle
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { groupTitleHeight = $0 }
    }
    .frame(height: min(groupTitleHeight, titleHeight))
    .scrollBounceBehavior(.basedOnSize)

    let tools = ToolbarView(showsGroupMove: stacksTools)
      .disabled(appState.renamingItem != nil)
      .frame(height: Popup.itemHeight)

    if members.isEmpty {
      title
    } else if stacksTools {
      VStack(spacing: 0) {
        title
        tools.frame(maxWidth: .infinity, alignment: .trailing)
      }
    } else {
      HStack(alignment: .top, spacing: 8) {
        title
        tools.frame(width: 96, alignment: .trailing)
      }
    }
  }

  private var groupTitle: some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      Image(systemName: "folder")
        .foregroundStyle(.secondary)
        .accessibilityHidden(true)
      Text(verbatim: group.name)
        .font(.headline)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("group-preview-name")
    }
    .frame(maxWidth: .infinity, minHeight: Popup.itemHeight, alignment: .leading)
  }

  private func needsOriginal(_ item: HistoryItemDecorator) -> Bool {
    let original = item.previewText.string
    return item.item.alias != nil || item.hasImage || item.hasFileURLs || truncatedTitle == item.id
      || original != item.title || original.contains(where: \.isNewline)
  }

  @ViewBuilder
  private func memberDetails(_ item: HistoryItemDecorator, height: CGFloat, compact: Bool) -> some View {
    let showsOriginal = needsOriginal(item)
    if height < 4 * Popup.itemHeight {
      VStack(alignment: .leading, spacing: 3) {
        Divider()
        if showsOriginal {
          HStack(alignment: .top, spacing: 4) {
            Text("group_original").foregroundStyle(.secondary).fixedSize()
            PreviewItemContentView(item: item)
              .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          }
          .accessibilityIdentifier("history-group-member-preview")
        }
        compactMetadata(item, singleLine: showsOriginal)
      }
      .frame(maxHeight: .infinity, alignment: .bottomLeading)
    } else {
      let metadataLimit = min(height - 2 * Popup.itemHeight, max(3 * Popup.itemHeight, height * 0.4))
      VStack(alignment: .leading, spacing: 6) {
        if showsOriginal {
          Divider()
          memberPreview(item)
        }
        ViewThatFits(in: .vertical) {
          VStack(alignment: .leading, spacing: 0) {
            if !showsOriginal {
              Divider().padding(.bottom, compact ? 6 : nil)
            }
            PreviewItemMetadataView(item: item)
          }
          .fixedSize(horizontal: false, vertical: true)
          compactMetadata(item, singleLine: false)
        }
        .frame(maxWidth: .infinity, maxHeight: showsOriginal ? metadataLimit : .infinity, alignment: .bottomLeading)
      }
    }
  }

  private func compactMetadata(_ item: HistoryItemDecorator, singleLine: Bool) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 3) {
        if let application = item.application {
          AppImageView(appImage: item.applicationImage, size: NSSize(width: 12, height: 12))
          Text(application)
        }
        Spacer(minLength: 2)
        if singleLine {
          Text(item.item.lastCopiedAt, style: .time)
        } else {
          Text("group_copy_count \(item.item.numberOfCopies)")
        }
        Button {
          appState.isEditingItem = true
          metadataItem = item
        } label: {
          Image(systemName: "info.circle").frame(width: 20, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text("group_details"))
        .accessibilityLabel(Text("group_details"))
        .accessibilityIdentifier("history-group-show-details")
        .popover(item: $metadataItem) { selected in
          PreviewItemMetadataView(item: selected)
            .padding()
            .frame(width: 280)
            .onDisappear { appState.isEditingItem = false }
        }
      }
      if !singleLine {
        Text(item.item.lastCopiedAt, format: .dateTime.month().day().hour().minute())
      }
    }
    .font(.caption)
    .lineLimit(1)
    .foregroundStyle(.secondary)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("history-item-metadata")
  }

  private func memberPreview(_ item: HistoryItemDecorator) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("group_original").font(.caption).foregroundStyle(.secondary)
      PreviewItemContentView(item: item)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("history-group-member-preview")
  }
}
