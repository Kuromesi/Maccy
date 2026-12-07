import SwiftUI

struct HistoryGroupFilterMenu: View {
  @Bindable var history: History

  var body: some View {
    Menu {
      Picker("group_filter", selection: $history.groupFilter) {
        Text("group_all").tag(HistoryGroupFilter.all)
        Text("group_ungrouped").tag(HistoryGroupFilter.ungrouped)
        Divider()
        ForEach(history.groups) { group in
          Text(verbatim: group.name).tag(HistoryGroupFilter.named(group.name))
        }
      }
      .pickerStyle(.inline)
      .labelsHidden()
    } label: {
      Label {
        Text(verbatim: history.groupFilter.title).lineLimit(1)
      } icon: {
        Image(systemName: "folder")
      }
    }
    .menuStyle(.borderlessButton)
    .frame(maxWidth: 110)
    .help(Text("group_filter"))
    .accessibilityIdentifier("history-group-filter")
    .excludeFromWindowMovableByBackground()
  }
}

struct MoveToHistoryGroupMenu: View {
  @Environment(AppState.self) private var appState
  let item: HistoryItemDecorator

  var body: some View {
    Menu("group_move") {
      groupButton(nil)
      ForEach(appState.history.groups) { group in
        groupButton(group.name)
      }
      Divider()
      Button("group_new_menu") {
        appState.isEditingItem = true
        appState.newGroupItem = item
      }
    }
  }

  private func groupButton(_ name: String?) -> some View {
    Button {
      do {
        try appState.history.move(item, toGroupNamed: name)
      } catch {
        NSApp.presentError(error)
      }
    } label: {
      Label {
        Text(verbatim: name ?? String(localized: "group_ungrouped"))
      } icon: {
        if item.item.group?.name == name { Image(systemName: "checkmark") }
      }
    }
  }
}

struct NewHistoryGroupView: View {
  @Environment(AppState.self) private var appState
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @FocusState private var isNameFocused: Bool
  let item: HistoryItemDecorator

  private var groupName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("group_new_title").font(.headline)
      TextField("group_name", text: $name)
        .focused($isNameFocused)
        .accessibilityIdentifier("history-group-name")
      HStack {
        Spacer()
        Button("clear_alert_cancel", role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
        Button("group_create_and_move") {
          do {
            try appState.history.move(item, toGroupNamed: groupName)
            dismiss()
          } catch {
            NSApp.presentError(error)
          }
        }
        .disabled(groupName.isEmpty)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("history-group-save")
      }
    }
    .padding(16)
    .frame(width: 300)
    .onAppear { isNameFocused = true }
  }
}
