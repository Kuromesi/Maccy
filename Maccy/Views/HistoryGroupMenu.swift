import SwiftUI

struct HistoryGroupRow: View {
  @Environment(AppState.self) private var appState
  @State private var hoverPending = false
  let group: HistoryGroup
  let count: Int

  var body: some View {
    let browsing = !appState.history.isFiltered && appState.preview.state.isOpen && appState.history.expandedGroup == group
    let selected = appState.navigator.selectedGroup == group
    Button {
      hoverPending = false
      showMembers()
    } label: {
      HStack(spacing: 6) {
        Image(systemName: browsing ? "folder.fill" : "folder")
        Text(verbatim: group.name).lineLimit(1)
        Spacer()
        Text(count.formatted())
          .font(.caption).monospacedDigit()
          .foregroundStyle(selected ? Color.white : .secondary)
          .fixedSize()
      }
      .padding(.horizontal, 9)
      .frame(maxWidth: .infinity, minHeight: Popup.itemHeight, alignment: .leading)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(selected ? Color.white : .primary)
    .background(selected ? Color.accentColor.opacity(0.8) : (browsing ? Color.secondary.opacity(0.15) : .white.opacity(0.001)),
                in: .rect(cornerRadius: Popup.cornerRadius))
    .accessibilityLabel(Text(verbatim: group.name))
    .accessibilityValue(count == 0 ? Text("group_empty") : (browsing ? Text("group_expanded") : Text("group_collapsed")))
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("history-group-row")
    .disabled(appState.editingText)
    .excludeFromWindowMovableByBackground()
    .onMouseMove { updateHover() }
    .onHover { hovering in
      if !hovering {
        hoverPending = false
      } else if NSApp.currentEvent?.type == .mouseMoved || NSApp.currentEvent?.type == .mouseEntered {
        updateHover()
      }
    }
    .onChange(of: appState.navigator.isKeyboardNavigating) {
      if appState.navigator.isKeyboardNavigating { hoverPending = false }
    }
    .task(id: hoverPending) {
      guard hoverPending else { return }
      // Keep the current folder while scrolling past other folders in the main list.
      let delay = appState.history.expandedGroup == nil ? 180 : 300
      try? await Task.sleep(for: .milliseconds(delay))
      guard !Task.isCancelled, !appState.editingText else { return }
      hoverPending = false
      guard NSApp.currentEvent?.type != .scrollWheel else { return }
      // Crossing a folder on the way to the preview toolbar should keep the item's actions in place.
      showMembers()
    }
  }

  private func updateHover() {
    guard NSApp.currentEvent?.type != .scrollWheel, !appState.editingText, !appState.navigator.isDragAndDropInProgress,
          !appState.navigator.isMultiSelectInProgress else { return }
    let navigator = appState.navigator
    navigator.isKeyboardNavigating = false
    if navigator.selectedGroup == group && appState.preview.state.isOpen {
      hoverPending = false
      navigator.lastMainRowPointer = NSEvent.mouseLocation
    } else if (appState.preview.state.isOpen && appState.history.expandedGroup != nil)
                || navigator.pointerIsHeadingToPreview {
      hoverPending = true
    } else {
      hoverPending = false
      showMembers()
    }
  }

  private func showMembers() {
    appState.navigator.selectGroup(group)
    appState.navigator.lastMainRowPointer = NSEvent.mouseLocation
    if !appState.preview.state.isOpen { appState.preview.togglePreview() }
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
    let existingGroup = appState.history.groups.contains { $0.name == groupName }
    let actionTitle: LocalizedStringKey = existingGroup ? "group_move_existing" : "group_create_and_move"
    VStack(alignment: .leading, spacing: 12) {
      Text("group_new_title").font(.headline)
      TextField("group_name", text: $name)
        .focused($isNameFocused)
        .accessibilityIdentifier("history-group-name")
      HStack {
        Spacer()
        Button("clear_alert_cancel", role: .cancel) { dismiss() }
          .keyboardShortcut(.cancelAction)
        Button(actionTitle) {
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
