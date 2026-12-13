import Defaults
import SwiftUI

struct HistoryItemView: View {
  @Bindable var item: HistoryItemDecorator
  var previous: HistoryItemDecorator?
  var next: HistoryItemDecorator?
  var index: Int
  var maximumThumbnailHeight: CGFloat?
  var isGroupSidebarMember = false

  private var selectionAppearance: SelectionAppearance {
    let previousSelected = previous?.isSelected ?? false
    let nextSelected = next?.isSelected ?? false
    switch (previousSelected, nextSelected) {
    case (true, false):
      return .topConnection
    case (false, true):
      return .bottomConnection
    case (true, true):
      return .topBottomConnection
    default:
      return .none
    }
  }

  @Default(.showHexColorSwatch) private var showHexColorSwatch
  @Environment(AppState.self) private var appState

  private var colorSwatchImage: NSImage? {
    guard showHexColorSwatch else { return nil }
    return ColorImage.from(item.title)
  }

  private func performSelect() {
    if NSEvent.modifierFlags.contains(.command) && appState.multiSelectionEnabled {
      appState.navigator.addToSelection(item: item)
    } else {
      let flags = NSEvent.ModifierFlags.currentModifierFlags
      Task {
        appState.history.select(item, flags: flags)
      }
    }
  }

  var body: some View {
    if appState.renamingItem == item {
      HistoryItemRenameView(item: item)
    } else if isGroupSidebarMember {
      GroupMemberRow(item: item) {
        copyButton
        if !item.isSelected { actionPlaceholder }
      }
    } else {
      ZStack(alignment: Alignment(horizontal: .groupActionColumn, vertical: .center)) {
        copyButton
        if item.isSelected {
          HStack(spacing: 0) {
            if item.item.group != nil {
              Button {
                appState.startRenaming(item)
              } label: {
                Image(systemName: "pencil")
                  .frame(width: Popup.itemHeight, height: Popup.itemHeight)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .help(Text("group_rename"))
              .accessibilityLabel(Text("group_rename"))
              .accessibilityIdentifier("history-item-rename")
            }
            MoveToHistoryGroupMenu(item: item, iconOnly: true)
              .environment(\.colorScheme, .dark)
          }
          .foregroundStyle(.white)
        } else {
          actionPlaceholder
        }
      }
      .disabled(appState.renamingItem != nil)
      .contextMenu {
        if item.item.group != nil {
          Button("group_rename") { appState.startRenaming(item) }
          Divider()
        }
        MoveToHistoryGroupMenu(item: item)
      }
    }
  }

  private var groupActionCount: Int { isGroupSidebarMember || item.item.group == nil ? 1 : 2 }

  private var actionPlaceholder: some View {
    // A click in the action column before hover settles must not copy the row.
    Color.clear
      .frame(width: Popup.itemHeight * CGFloat(groupActionCount), height: Popup.itemHeight)
      .contentShape(Rectangle())
      .onTapGesture {
        if NSEvent.modifierFlags.contains(.command) || appState.navigator.isMultiSelectInProgress {
          performSelect()
        } else {
          appState.navigator.selectWithoutScrolling(item: item)
        }
      }
      .accessibilityHidden(true)
  }

  private var copyButton: some View {
    let image = item.thumbnailImage
    return ListItemView(
      id: item.id,
      selectionId: item.id,
      appIcon: item.applicationImage,
      image: image,
      maximumThumbnailHeight: maximumThumbnailHeight,
      accessoryImage: image == nil ? colorSwatchImage : nil,
      attributedTitle: item.titleHint == nil ? item.attributedTitle : nil,
      shortcuts: item.shortcuts,
      isSelected: item.isSelected,
      selectionIndex: item.multiSelectionIndex,
      selectionAppearance: selectionAppearance,
      showTitleWithImage: item.item.alias != nil || item.searchContext != nil,
      groupActionCount: groupActionCount,
      sidebarMember: isGroupSidebarMember ? item : nil,
      accessibilityLabel: item.accessibilityLabel
    ) {
      HStack(spacing: 6) {
        if let title = item.attributedTitle, let hint = item.titleHint {
          Text(title).layoutPriority(1)
          Text(verbatim: hint)
            .font(.caption)
            .foregroundStyle(item.isSelected ? Color.white.opacity(0.85) : Color.secondary)
            .accessibilityIdentifier("history-search-context")
        } else if isGroupSidebarMember, item.isSelected {
          MeasuredSidebarTitle(id: item.id, title: item.title).layoutPriority(1)
        } else {
          Text(verbatim: isGroupSidebarMember ? item.title : item.rowTitle)
            .layoutPriority(isGroupSidebarMember || item.searchContext == nil ? 1 : 0)
        }
        if !isGroupSidebarMember, let context = item.searchContext {
          HStack(spacing: 3) {
            if context.isGroup, let group = item.item.group {
              GroupIconView(icon: group.icon, selected: item.isSelected)
            }
            Text(context.text)
              .truncationMode(.tail)
              .accessibilityIdentifier("history-search-context")
          }
          .font(.caption)
          .layoutPriority(1)
        } else if !isGroupSidebarMember, item.titleHint == nil, item.item.group != nil, item.item.alias != nil,
                  !item.hasImage, item.text != item.title {
          Text(verbatim: item.text.shortened(to: 100)).font(.caption).opacity(0.7)
        }
      }
    }
    .accessibilityIdentifier("copy-history-item")
    .buttonAction(performSelect)
    .onAppear {
      item.ensureThumbnailImage()
    }
    .accessibilityAction(named: Text(item.isPinned ? "history_item_unpin_action" : "history_item_pin_action")) {
      appState.history.togglePin(item)
    }
    .accessibilityAction(named: Text("history_item_delete_action")) {
      appState.history.delete(item)
    }
  }
}

private struct GroupMemberRow<Content: View>: View {
  @Environment(AppState.self) private var appState
  @State private var showingDetails = false
  @State private var editingContent = false
  let item: HistoryItemDecorator
  @ViewBuilder let content: () -> Content

  var body: some View {
    ZStack(alignment: Alignment(horizontal: .groupActionColumn, vertical: .center)) {
      content()
      if item.isSelected {
        Menu {
          actions
        } label: {
          Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: Popup.itemHeight, height: Popup.itemHeight)
        .environment(\.colorScheme, .dark)
        .accessibilityLabel(Text("group_member_actions"))
        .accessibilityIdentifier("history-member-actions")
        .help(Text("group_member_actions"))
      }
    }
    .disabled(appState.renamingItem != nil)
    .contextMenu { actions }
    .popover(isPresented: $showingDetails) {
      PreviewItemView(item: item)
        .padding()
        .frame(width: 360, height: 280)
        .onDisappear { appState.isEditingItem = false }
    }
    .sheet(isPresented: $editingContent, onDismiss: { appState.isEditingItem = false }) {
      ItemEditorView(for: item)
    }
  }

  // Capture this row. The pointer may be over a different item when the menu closes.
  @ViewBuilder private var actions: some View {
    Button("group_details", systemImage: "info.circle") {
      appState.isEditingItem = true
      showingDetails = true
    }
    Button {
      appState.history.togglePin(item)
    } label: {
      if item.isPinned {
        Label("history_item_unpin_action", systemImage: "pin.slash")
      } else {
        Label("history_item_pin_action", systemImage: "pin")
      }
    }
    Button("group_rename", systemImage: "pencil") { appState.startRenaming(item) }
    Button {
      appState.isEditingItem = true
      editingContent = true
    } label: {
      Label { Text("EditItem", tableName: "PreviewItemView") } icon: {
        Image(systemName: "pencil.and.list.clipboard")
      }
    }
    .disabled(!item.canEditContent)
    if let text = item.extractedImageText {
      Button {
        Clipboard.shared.copyInMaccy(text)
      } label: {
        Label { Text("CopyExtractedText", tableName: "PreviewItemView") } icon: {
          Image(systemName: "text.viewfinder")
        }
      }
    }
    MoveToHistoryGroupMenu(item: item)
    Divider()
    Button(role: .destructive) {
      appState.navigator.select(item: item)
      appState.deleteSelection()
    } label: {
      Label("history_item_delete_action", systemImage: "trash")
    }
  }
}

enum SidebarTitleTruncation: PreferenceKey {
  static let defaultValue: UUID? = nil

  static func reduce(value: inout UUID?, nextValue: () -> UUID?) {
    value = nextValue() ?? value
  }
}

private struct MeasuredSidebarTitle: View {
  let id: UUID
  let title: String

  var body: some View {
    let label = Text(verbatim: title)
    label.background {
      ViewThatFits(in: .horizontal) {
        label
          .fixedSize(horizontal: true, vertical: false)
          .hidden()
        GeometryReader { _ in
          Color.clear.preference(key: SidebarTitleTruncation.self, value: id)
        }
      }
      .allowsHitTesting(false)
      .accessibilityHidden(true)
    }
  }
}

struct HistoryItemRenameView: View {
  @Environment(AppState.self) private var appState
  @FocusState private var focused: Bool
  @State private var name: String
  let item: HistoryItemDecorator

  init(item: HistoryItemDecorator) {
    self.item = item
    _name = State(initialValue: item.title)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      LabeledContent {
        TextField("", text: $name)
          .focused($focused)
          .onAppear {
            DispatchQueue.main.async { focused = true }
          }
          .accessibilityLabel(Text("Alias", tableName: "PinsSettings"))
          .accessibilityIdentifier("history-item-title")
          .onSubmit(save)
      } label: {
        Text("Alias", tableName: "PinsSettings")
      }
      HStack(alignment: .top) {
        Text("group_original").foregroundStyle(.secondary)
        if let image = item.thumbnailImage {
          Image(nsImage: image).resizable().scaledToFit().frame(maxWidth: 60, maxHeight: 32)
        } else {
          Text(verbatim: item.text.shortened(to: 200)).lineLimit(2).truncationMode(.tail)
            .accessibilityIdentifier("history-item-original")
        }
      }
      HStack {
        Spacer()
        Button("clear_alert_cancel", action: appState.finishRenaming)
        Button("group_done", action: save)
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier("history-item-save")
      }
    }
    .controlSize(.small)
    .padding(8)
    .background(.regularMaterial, in: .rect(cornerRadius: Popup.cornerRadius))
    .onExitCommand(perform: appState.finishRenaming)
    .excludeFromWindowMovableByBackground()
  }

  private func save() {
    do {
      try appState.history.rename(item, to: name)
      appState.finishRenaming()
    } catch {
      NSApp.presentError(error)
    }
  }
}
