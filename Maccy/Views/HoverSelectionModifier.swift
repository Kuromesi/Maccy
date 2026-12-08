import SwiftUI

private struct HoverSelectionModifier: ViewModifier {
  @Environment(AppState.self) private var appState
  @State private var waitingToLeaveGroup = false
  var id: UUID

  func body(content: Content) -> some View {
    content.onHover { hovering in
      waitingToLeaveGroup = false
      if hovering && !appState.editingText && !appState.navigator.isDragAndDropInProgress {
        if !appState.history.isFiltered, appState.preview.state.isOpen,
           let group = appState.history.expandedGroup,
           !appState.history.members(of: group).contains(where: { $0.id == id }) {
          waitingToLeaveGroup = true
          return
        }
        if !appState.navigator.isKeyboardNavigating && !appState.navigator.isMultiSelectInProgress {
          appState.navigator.selectWithoutScrolling(id: id)
        } else {
          appState.navigator.hoverSelectionWhileKeyboardNavigating = id
        }
      }
    }
    .task(id: waitingToLeaveGroup) {
      guard waitingToLeaveGroup else { return }
      // Allow the pointer to cross other rows diagonally on its way into the sidebar.
      try? await Task.sleep(for: .milliseconds(300))
      guard !Task.isCancelled, !appState.editingText, !appState.navigator.isKeyboardNavigating,
            !appState.navigator.isMultiSelectInProgress, !appState.navigator.isDragAndDropInProgress else { return }
      appState.navigator.selectWithoutScrolling(id: id)
    }
  }
}

extension View {
  func hoverSelectionId(_ id: UUID) -> some View {
    modifier(HoverSelectionModifier(id: id))
  }
}
