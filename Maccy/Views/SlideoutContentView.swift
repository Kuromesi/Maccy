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

  let group: HistoryGroup
  let members: [HistoryItemDecorator]
  let selectedMember: HistoryItemDecorator?

  var body: some View {
    GeometryReader { geometry in
      VStack(alignment: .leading, spacing: 6) {
        memberList
        if !members.isEmpty {
          VStack(alignment: .leading, spacing: 6) {
            if let selectedMember {
              Divider()
              memberPreview(selectedMember)
            }
          }
          // Keep the member list in place when hovering a row opens its preview.
          .frame(height: geometry.size.height / 3, alignment: .topLeading)
        }
      }
    }
    .id(group.rowID)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("history-group-sidebar")
  }

  private var memberList: some View {
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          header.padding(.bottom, 6)

          if members.isEmpty {
            Text("group_empty_hint").foregroundStyle(.secondary)
          }

          EnumeratedForEach(data: members) { member, index in
            HistoryItemView(
              item: member,
              previous: index > 0 ? members[index - 1] : nil,
              next: index + 1 < members.count ? members[index + 1] : nil,
              index: index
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

  private var header: some View {
    HStack(alignment: .top, spacing: 8) {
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

      ToolbarView()
        .disabled(appState.renamingItem != nil)
        // Reserve room for all four tools so hover does not rewrap the group title.
        .frame(width: 96, height: Popup.itemHeight, alignment: .trailing)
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
