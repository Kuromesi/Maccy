import SwiftData
import SwiftUI

struct HistoryGroupRow: View {
  @Environment(AppState.self) private var appState
  @State private var hovered = false
  @State private var changingIcon = false
  let group: HistoryGroup
  let count: Int

  var body: some View {
    let browsing = !appState.history.isFiltered && appState.preview.state.isOpen && appState.history.expandedGroup == group
    let selected = appState.navigator.selectedGroup == group
    let showsActions = selected || browsing || hovered || changingIcon
    HStack(spacing: 0) {
      GroupIconButton(group: group, isPresented: $changingIcon, browsing: browsing, selected: selected)
        .padding(.leading, 5)
        .accessibilityIdentifier("history-group-icon-edit")

      Button {
        appState.navigator.selectGroup(group)
        appState.navigator.lastMainRowPointer = NSEvent.mouseLocation
        if !appState.preview.state.isOpen { appState.preview.togglePreview() }
      } label: {
        HStack(spacing: 6) {
          Text(verbatim: group.name).lineLimit(1).truncationMode(.middle)
          Spacer()
          Text(count.formatted())
            .font(.caption).monospacedDigit()
            .foregroundStyle(selected ? Color.white : .secondary)
            .fixedSize()
        }
        .padding(.leading, 2)
        .frame(maxWidth: .infinity, minHeight: Popup.itemHeight, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(appState.editingText)
      .accessibilityLabel(Text(verbatim: group.name))
      .accessibilityValue(count == 0 ? Text("group_empty") : (browsing ? Text("group_expanded") : Text("group_collapsed")))
      .accessibilityAddTraits(selected ? .isSelected : [])
      .accessibilityIdentifier("history-group-row")

      Menu {
        HistoryGroupActions(group: group, changingIcon: $changingIcon)
      } label: {
        Image(systemName: "ellipsis")
      }
      .menuStyle(.borderlessButton)
      .disabled(appState.editingText)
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
      HistoryGroupActions(group: group, changingIcon: $changingIcon)
    }
    .excludeFromWindowMovableByBackground()
    .onHover { hovered = $0 }
    .hoverSelectionId(group.rowID, folder: group)
  }
}

struct GroupIconButton: View {
  @Environment(AppState.self) private var appState
  @State private var hovered = false
  let group: HistoryGroup
  @Binding var isPresented: Bool
  var browsing = false
  var selected = false

  var body: some View {
    Button {
      appState.editGroupIcon($isPresented)
    } label: {
      GroupIconView(icon: group.icon, browsing: browsing, selected: selected)
        .frame(width: 25, height: Popup.itemHeight)
        .background(.primary.opacity(hovered ? 0.12 : 0), in: .rect(cornerRadius: 5))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(appState.editingText)
    .onHover { hovered = $0 }
    .help(Text("group_icon_change"))
    .accessibilityLabel(Text("group_icon_change"))
    .accessibilityValue(Text(verbatim: group.name))
    .popover(isPresented: $isPresented, arrowEdge: .leading) {
      GroupIconPicker(name: group.name, icon: Binding(get: { group.icon }, set: { value in
        do {
          try Storage.shared.context.transaction { group.icon = value }
        } catch {
          NSApp.presentError(error)
        }
      }))
      .onAppear { appState.popup.dismissGroupIconPicker = { isPresented = false } }
      .onDisappear {
        appState.popup.dismissGroupIconPicker = nil
        // Removing the popover exposes rows under a stationary pointer.
        let navigator = appState.navigator
        navigator.hoverSelectionWhileKeyboardNavigating = nil
        navigator.isKeyboardNavigating = true
        navigator.lastMainRowPointer = NSEvent.mouseLocation
        navigator.returningFromIconPicker = appState.preview.state.isOpen
        appState.isEditingItem = false
      }
    }
  }
}

private struct HistoryGroupActions: View {
  @Environment(AppState.self) private var appState
  let group: HistoryGroup
  @Binding var changingIcon: Bool

  var body: some View {
    Button("group_new_menu", systemImage: "folder.badge.plus") {
      appState.editGroup(.create(moving: nil))
    }
    Button("group_rename_folder", systemImage: "pencil") {
      appState.editGroup(.rename(group))
    }
    Button("group_icon_change", systemImage: "paintpalette") {
      appState.editGroupIcon($changingIcon)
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
      if item.item.group == group {
        Button(group.name, systemImage: "checkmark") { move(to: group.name) }
          .disabled(true)
      } else if let glyph = group.icon.glyph, group.icon.isEmoji {
        Button("\(glyph)  \(group.name)") { move(to: group.name) }
      } else {
        Button {
          move(to: group.name)
        } label: {
          Label { Text(verbatim: group.name) } icon: { group.icon.menuImage }
        }
        .labelStyle(.titleAndIcon)
      }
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
  @State private var icon: GroupIcon
  @State private var choosingIcon = false
  @FocusState private var isNameFocused: Bool
  let action: HistoryGroupEdit.Action
  let onSaved: (HistoryGroup, HistoryItemDecorator?) -> Void

  init(action: HistoryGroupEdit.Action, onSaved: @escaping (HistoryGroup, HistoryItemDecorator?) -> Void) {
    self.action = action
    self.onSaved = onSaved
    _name = State(initialValue: action.renameTarget?.name ?? "")
    _icon = State(initialValue: action.renameTarget?.icon ?? GroupIcon())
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
        HStack {
          Button { choosingIcon = true } label: {
            GroupIconView(icon: icon)
          }
          .help(Text("group_icon_change"))
          .accessibilityLabel(Text("group_icon"))
          .accessibilityIdentifier("history-group-icon")
          .popover(isPresented: $choosingIcon, arrowEdge: .bottom) {
            GroupIconPicker(name: groupName.isEmpty ? String(localized: "group_icon") : groupName, icon: $icon)
          }
          TextField("group_name", text: $name)
            .focused($isNameFocused)
            .accessibilityIdentifier("history-group-name")
        }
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
          try appState.history.move(item, toGroupNamed: groupName, newGroupIcon: icon)
          if let group = item.item.group { onSaved(group, item) }
        } else {
          onSaved(try appState.history.createGroup(named: groupName, icon: icon), nil)
        }
      case .rename(let group):
        try appState.history.renameGroup(group, to: groupName, icon: icon)
        onSaved(group, nil)
      case .dissolve(let group):
        try appState.history.dissolveGroup(group)
      }
      dismiss()
    } catch {
      NSApp.presentError(error)
    }
  }
}
