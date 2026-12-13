import SwiftUI

private struct HoverSelectionModifier: ViewModifier {
  @Environment(AppState.self) private var appState
  @State private var crossingAt: NSPoint?
  let id: UUID
  let folder: HistoryGroup?
  let sidebarMember: HistoryItemDecorator?

  private var canSelect: Bool {
    !appState.popup.isScrolling && !appState.editingText && !appState.navigator.isDragAndDropInProgress
      && !appState.navigator.isMultiSelectInProgress
  }

  @ViewBuilder
  func body(content: Content) -> some View {
    if let sidebarMember {
      content.onHover { hovering in
        guard hovering, canSelect, NSApp.currentEvent?.type != .scrollWheel else { return }
        let navigator = appState.navigator
        if navigator.isKeyboardNavigating {
          navigator.hoverSelectionWhileKeyboardNavigating = id
        } else {
          navigator.selectWithoutScrolling(item: sidebarMember)
        }
      }
    } else {
      content
        .onHover { hovering in
          crossingAt = nil
          guard hovering, canSelect else { return }
          let navigator = appState.navigator
          if navigator.isKeyboardNavigating, navigator.lastMainRowPointer == NSEvent.mouseLocation { return }
          if folder != nil {
            guard NSApp.currentEvent?.type == .mouseMoved || NSApp.currentEvent?.type == .mouseEntered else { return }
            navigator.isKeyboardNavigating = false
          }
          if navigator.isKeyboardNavigating && !navigator.returningFromIconPicker {
            navigator.hoverSelectionWhileKeyboardNavigating = id
          } else {
            updateHover()
          }
        }
        .onContinuousHover { phase in
          guard case .active = phase, canSelect else { return }
          let navigator = appState.navigator
          if navigator.leadSelection == id {
            crossingAt = nil
            navigator.lastMainRowPointer = NSEvent.mouseLocation
          } else if crossingAt != nil || (NSApp.currentEvent?.type == .mouseMoved && !navigator.isKeyboardNavigating) {
            updateHover()
          }
        }
        .task(id: crossingAt) {
          guard crossingAt != nil else { return }
          try? await Task.sleep(for: .seconds(PreviewPointerPath.grace))
          guard !Task.isCancelled, canSelect, !appState.navigator.isKeyboardNavigating,
                NSApp.currentEvent?.type != .scrollWheel else { return }
          select()
        }
    }
  }

  private func updateHover() {
    if !appState.history.groups.isEmpty && appState.navigator.pointerIsHeadingToPreview {
      crossingAt = NSEvent.mouseLocation
    } else {
      select()
    }
  }

  private func select() {
    crossingAt = nil
    let navigator = appState.navigator
    if let folder {
      navigator.selectGroup(folder)
      if !appState.preview.state.isOpen { appState.preview.togglePreview() }
    } else {
      navigator.selectWithoutScrolling(id: id)
    }
    navigator.lastMainRowPointer = NSEvent.mouseLocation
  }
}

extension View {
  func hoverSelectionId(_ id: UUID, folder: HistoryGroup? = nil, sidebarMember: HistoryItemDecorator? = nil) -> some View {
    modifier(HoverSelectionModifier(id: id, folder: folder, sidebarMember: sidebarMember))
  }
}
