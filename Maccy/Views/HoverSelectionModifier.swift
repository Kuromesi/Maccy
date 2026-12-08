import SwiftUI

private struct HoverSelectionModifier: ViewModifier {
  @Environment(AppState.self) private var appState
  @State private var waitingToLeaveGroup = false
  var id: UUID
  var isGroupSidebarMember: Bool

  private var movingTowardGroupSidebar: Bool {
    guard !isGroupSidebarMember, appState.preview.state.isOpen,
          appState.navigator.selectedGroup != nil, let origin = appState.navigator.lastGroupPointer else { return false }
    let point = NSEvent.mouseLocation
    let towardSidebar = appState.preview.placement == .left ? origin.x - point.x : point.x - origin.x
    return towardSidebar > abs(point.y - origin.y)
  }

  func body(content: Content) -> some View {
    content.onHover { hovering in
      waitingToLeaveGroup = false
      if hovering && !appState.editingText && !appState.navigator.isDragAndDropInProgress {
        if movingTowardGroupSidebar {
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
      try? await Task.sleep(for: .milliseconds(180))
      guard !Task.isCancelled, !appState.editingText, !appState.navigator.isKeyboardNavigating,
            !appState.navigator.isMultiSelectInProgress, !appState.navigator.isDragAndDropInProgress else { return }
      appState.navigator.selectWithoutScrolling(id: id)
    }
  }
}

extension View {
  func hoverSelectionId(_ id: UUID, isGroupSidebarMember: Bool = false) -> some View {
    modifier(HoverSelectionModifier(id: id, isGroupSidebarMember: isGroupSidebarMember))
  }
}
