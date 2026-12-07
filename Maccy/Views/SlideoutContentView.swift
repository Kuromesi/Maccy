import SwiftUI

struct SlideoutContentView: View {
  @Environment(AppState.self) var appState

  var body: some View {
    VStack {
      ToolbarView()
        .disabled(appState.renamingItem != nil)

      if let group = appState.navigator.selectedGroup {
        GroupPreviewView(group: group, summary: HistoryGroupSummary(group: group, items: appState.history.items))
      } else if let item = appState.navigator.leadHistoryItem {
        PreviewItemView(item: item)
      } else if let pasteStack = appState.history.pasteStack,
        appState.navigator.pasteStackSelected {
        PasteStackPreviewView(pasteStack: pasteStack)
      } else {
        EmptyView()
      }
    }
    .padding(.horizontal)
    .padding(.bottom)
    .padding(.top, Popup.verticalPadding)
  }

}

private struct GroupPreviewView: View {
  let group: HistoryGroup
  let summary: HistoryGroupSummary

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "folder")
              .foregroundStyle(.secondary)
              .accessibilityHidden(true)
            Text(verbatim: group.name)
              .font(.headline)
              .fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("group-preview-name")
          }

          if summary.lastCopiedAt != nil {
            if summary.textCount > 0 { count("group_type_text", summary.textCount) }
            if summary.imageCount > 0 { count("group_type_image", summary.imageCount) }
            if summary.fileCount > 0 { count("group_type_file", summary.fileCount) }
          } else {
            Text("group_empty_hint").foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
      .id(group.rowID)

      if let lastCopiedAt = summary.lastCopiedAt {
        Divider()
        Text("group_last_copy")
          .font(.caption).foregroundStyle(.secondary)
        Text(lastCopiedAt.formatted(date: .abbreviated, time: .shortened))
          .font(.caption)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func count(_ label: LocalizedStringKey, _ value: Int) -> some View {
    LabeledContent(label) { Text(value.formatted()).monospacedDigit() }
  }
}
