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

  let group: HistoryGroup
  let members: [HistoryItemDecorator]
  let selectedMember: HistoryItemDecorator?

  var body: some View {
    GeometryReader { geometry in
      let spacing: CGFloat = 6
      let rowHeight = Popup.itemHeight
      let available = geometry.size.height
      // Reserve room for clipboard metadata while keeping at least one member row in view.
      let detailHeight = min(max(available / 3, 4 * rowHeight), max(0, available - 2 * (rowHeight + spacing)))
      let headerLimit = max(rowHeight, min(available / 3, available - detailHeight - rowHeight - 2 * spacing))

      VStack(alignment: .leading, spacing: spacing) {
        header(maximumTitleHeight: headerLimit)
        memberList
        if !members.isEmpty {
          VStack(alignment: .leading, spacing: 0) {
            if let selectedMember {
              memberDetails(selectedMember, height: detailHeight)
                .id(selectedMember.id)
            }
          }
          // Keep the member list in place as selection changes the details.
          .frame(height: detailHeight, alignment: .topLeading)
        }
      }
    }
    .onPreferenceChange(SidebarTitleTruncation.self) { truncatedTitle = $0 }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("history-group-sidebar")
  }

  private var memberList: some View {
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          if members.isEmpty {
            Text("group_empty_hint").foregroundStyle(.secondary)
          }

          EnumeratedForEach(data: members) { member, index in
            HistoryItemView(
              item: member,
              previous: index > 0 ? members[index - 1] : nil,
              next: index + 1 < members.count ? members[index + 1] : nil,
              index: index,
              isGroupSidebarMember: true
            )
            .id(member.id)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .accessibilityIdentifier("history-group-members")
      .onMouseMove { appState.navigator.isKeyboardNavigating = false }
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

  private func header(maximumTitleHeight: CGFloat) -> some View {
    HStack(alignment: .top, spacing: 8) {
      ScrollView {
        groupTitle
          .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { groupTitleHeight = $0 }
      }
      .frame(height: min(groupTitleHeight, maximumTitleHeight))
      .scrollBounceBehavior(.basedOnSize)

      ToolbarView()
        .disabled(appState.renamingItem != nil)
        // Reserve room for all four tools so hover does not rewrap the group title.
        .frame(width: 96, height: Popup.itemHeight, alignment: .trailing)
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

  private func memberDetails(_ item: HistoryItemDecorator, height: CGFloat) -> some View {
    let showsOriginal = needsOriginal(item)
    let metadata = VStack(alignment: .leading, spacing: 0) {
      if !showsOriginal {
        Divider().padding(.bottom)
      }
      PreviewItemMetadataView(item: item)
    }
    .frame(maxWidth: .infinity, alignment: .leading)

    return VStack(alignment: .leading, spacing: 6) {
      if showsOriginal {
        Divider()
        memberPreview(item)
      }

      ViewThatFits(in: .vertical) {
        metadata.fixedSize(horizontal: false, vertical: true)
        ScrollView { metadata }
          .scrollBounceBehavior(.basedOnSize)
      }
      .frame(maxWidth: .infinity, maxHeight: showsOriginal ? height / 2 : .infinity, alignment: .bottomLeading)
    }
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
