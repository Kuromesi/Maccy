import SwiftUI

struct HistoryGroupRow: View {
  @Environment(AppState.self) private var appState
  @State private var hoverPending = false
  @State private var hovered = false
  let group: HistoryGroup
  let count: Int

  var body: some View {
    let browsing = !appState.history.isFiltered && appState.preview.state.isOpen && appState.history.expandedGroup == group
    let selected = appState.navigator.selectedGroup == group
    let showsActions = selected || browsing || hovered
    HStack(spacing: 0) {
      Button {
        hoverPending = false
        showMembers()
      } label: {
        HStack(spacing: 6) {
          Image(systemName: browsing ? "folder.fill" : "folder")
          Text(verbatim: group.name).lineLimit(1).truncationMode(.middle)
          Spacer()
          Text(count.formatted())
            .font(.caption).monospacedDigit()
            .foregroundStyle(selected ? Color.white : .secondary)
            .fixedSize()
        }
        .padding(.leading, 9)
        .frame(maxWidth: .infinity, minHeight: Popup.itemHeight, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(verbatim: group.name))
      .accessibilityValue(count == 0 ? Text("group_empty") : (browsing ? Text("group_expanded") : Text("group_collapsed")))
      .accessibilityAddTraits(selected ? .isSelected : [])
      .accessibilityIdentifier("history-group-row")

      Menu {
        HistoryGroupActions(group: group)
      } label: {
        Image(systemName: "ellipsis")
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .frame(width: Popup.itemHeight, height: Popup.itemHeight)
      .opacity(showsActions ? 1 : 0)
      .allowsHitTesting(showsActions)
      .accessibilityHidden(!showsActions)
      .accessibilityLabel(Text("group_actions"))
      .accessibilityIdentifier("history-group-actions")
      .help(Text("group_actions"))
    }
    .foregroundStyle(selected ? Color.white : .primary)
    .background(selected ? Color.accentColor.opacity(0.8) : (browsing ? Color.secondary.opacity(0.15) : .white.opacity(0.001)),
                in: .rect(cornerRadius: Popup.cornerRadius))
    .contentShape(Rectangle())
    .contextMenu {
      HistoryGroupActions(group: group)
    }
    .disabled(appState.editingText)
    .excludeFromWindowMovableByBackground()
    .onMouseMove { updateHover() }
    .onHover { hovering in
      hovered = hovering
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
      // A vertical switch should settle quickly. Allow time to cross toward the open preview.
      try? await Task.sleep(for: .milliseconds(55))
      guard !Task.isCancelled else { return }
      if appState.navigator.pointerIsHeadingToPreview {
        try? await Task.sleep(for: .milliseconds(125))
      }
      guard !Task.isCancelled, hoverPending, !appState.editingText else { return }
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

private struct HistoryGroupActions: View {
  @Environment(AppState.self) private var appState
  let group: HistoryGroup

  var body: some View {
    Button("group_new_menu", systemImage: "folder.badge.plus") {
      appState.editGroup(.create(moving: nil))
    }
    Button("group_rename_folder", systemImage: "pencil") {
      appState.editGroup(.rename(group))
    }
    Divider()
    Button(role: .destructive) {
      appState.editGroup(.dissolve(group))
    } label: {
      Label("group_dissolve_menu", systemImage: "folder.badge.minus")
    }
  }
}

struct MoveToHistoryGroupMenu: View {
  @Environment(AppState.self) private var appState
  let item: HistoryItemDecorator
  var iconOnly = false

  var body: some View {
    if iconOnly {
      Menu {
        destinations
      } label: {
        Image(systemName: "folder")
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .frame(width: Popup.itemHeight, height: Popup.itemHeight)
      .accessibilityLabel(Text("group_move"))
      .accessibilityIdentifier("history-item-move-group")
      .help(Text("group_move"))
    } else {
      Menu("group_move") { destinations }
    }
  }

  @ViewBuilder private var destinations: some View {
    ForEach(appState.history.groups) { group in
      let current = item.item.group == group
      Button {
        move(to: group.name)
      } label: {
        Label(group.name, systemImage: current ? "checkmark" : "folder")
      }
      .disabled(current)
    }
    if !appState.history.groups.isEmpty { Divider() }
    Button("group_new_and_move", systemImage: "folder.badge.plus") {
      appState.editGroup(.create(moving: item))
    }
    if item.item.group != nil {
      Button("group_return_to_main", systemImage: "arrow.turn.up.left") {
        move(to: nil)
      }
    }
  }

  private func move(to name: String?) {
    do {
      try appState.history.move(item, toGroupNamed: name)
      if let group = item.item.group { appState.history.revealGroup(group, selecting: item) }
    } catch {
      NSApp.presentError(error)
    }
  }
}

struct HistoryGroupEdit: Identifiable {
  enum Action {
    case create(moving: HistoryItemDecorator?)
    case rename(HistoryGroup)
    case dissolve(HistoryGroup)

    var renameTarget: HistoryGroup? {
      if case .rename(let group) = self { return group }
      return nil
    }

    var saveLabel: LocalizedStringKey {
      switch self {
      case .create(let item): item == nil ? "group_create" : "group_create_and_move"
      case .rename: "group_save"
      case .dissolve: "group_dissolve_title"
      }
    }
  }

  let id = UUID()
  let action: Action
}

struct HistoryGroupEditView: View {
  @Environment(AppState.self) private var appState
  @Environment(\.dismiss) private var dismiss
  @State private var name: String
  @FocusState private var isNameFocused: Bool
  let action: HistoryGroupEdit.Action
  let onCreated: (HistoryGroup, HistoryItemDecorator?) -> Void

  init(action: HistoryGroupEdit.Action, onCreated: @escaping (HistoryGroup, HistoryItemDecorator?) -> Void) {
    self.action = action
    self.onCreated = onCreated
    _name = State(initialValue: action.renameTarget?.name ?? "")
  }

  private var groupName: String {
    name.removingScalarsUnsafeForTitleLayout().trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if case .dissolve(let group) = action {
        Text("group_dissolve_title").font(.headline)
        Text(verbatim: group.name).fixedSize(horizontal: false, vertical: true)
        Text("group_dissolve_hint")
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        HStack {
          Spacer()
          cancelButton
          Button(action.saveLabel, role: .destructive, action: save)
            .accessibilityIdentifier("history-group-dissolve")
        }
      } else {
        let duplicateName = appState.history.groups.contains {
          $0 != action.renameTarget && $0.name == groupName
        }
        let title: LocalizedStringKey = action.renameTarget == nil ? "group_new_title" : "group_rename_title"
        Text(title).font(.headline)
        TextField("group_name", text: $name)
          .focused($isNameFocused)
          .accessibilityIdentifier("history-group-name")
        if duplicateName {
          Text("group_name_exists").foregroundStyle(.red)
        }
        HStack {
          Spacer()
          cancelButton
          Button(action.saveLabel, action: save)
            .disabled(groupName.isEmpty || duplicateName)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("history-group-save")
        }
      }
    }
    .padding(16)
    .frame(width: 320)
    .onAppear { isNameFocused = true }
  }

  private var cancelButton: some View {
    Button("clear_alert_cancel", role: .cancel) { dismiss() }
      .keyboardShortcut(.cancelAction)
  }

  private func save() {
    do {
      switch action {
      case .create(let item):
        if let item {
          try appState.history.move(item, toGroupNamed: groupName)
          if let group = item.item.group { onCreated(group, item) }
        } else {
          onCreated(try appState.history.createGroup(named: groupName), nil)
        }
      case .rename(let group):
        try appState.history.renameGroup(group, to: groupName)
      case .dissolve(let group):
        try appState.history.dissolveGroup(group)
      }
      dismiss()
    } catch {
      NSApp.presentError(error)
    }
  }
}
