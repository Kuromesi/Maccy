import SwiftUI

struct SlideoutContentView: View {
  @Environment(AppState.self) var appState

  var body: some View {
    VStack {
      ToolbarView()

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
      Label {
        Text(verbatim: group.name).font(.headline).lineLimit(2)
      } icon: {
        Image(systemName: "folder").foregroundStyle(.secondary)
      }
      .accessibilityIdentifier("group-preview-name")

      if let lastCopiedAt = summary.lastCopiedAt {
        if summary.textCount > 0 { count("group_type_text", summary.textCount) }
        if summary.imageCount > 0 { count("group_type_image", summary.imageCount) }
        if summary.fileCount > 0 { count("group_type_file", summary.fileCount) }
        Spacer(minLength: 0)
        Divider()
        Text("group_last_copy")
          .font(.caption).foregroundStyle(.secondary)
        Text(lastCopiedAt.formatted(date: .abbreviated, time: .shortened))
          .font(.caption)
      } else {
        Text("group_empty_hint").foregroundStyle(.secondary)
        Spacer(minLength: 0)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func count(_ label: LocalizedStringKey, _ value: Int) -> some View {
    LabeledContent(label) { Text(value.formatted()).monospacedDigit() }
  }
}
