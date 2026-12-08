import SwiftUI

private struct HoverSelectionModifier: ViewModifier {
  @Environment(AppState.self) private var appState
  @State private var waitingToSelect = false
  var id: UUID
  var isGroupSidebarMember: Bool

  func body(content: Content) -> some View {
    content.onHover { hovering in
      waitingToSelect = false
      if hovering && !appState.editingText && !appState.navigator.isDragAndDropInProgress {
        if !isGroupSidebarMember, !appState.history.groups.isEmpty, appState.navigator.pointerIsHeadingToPreview {
          waitingToSelect = true
          return
        }
        if !appState.navigator.isKeyboardNavigating && !appState.navigator.isMultiSelectInProgress {
          appState.navigator.selectWithoutScrolling(id: id)
        } else {
          appState.navigator.hoverSelectionWhileKeyboardNavigating = id
        }
      }
    }
    .onContinuousHover { phase in
      if case .active = phase, !isGroupSidebarMember, appState.navigator.leadSelection == id {
        appState.navigator.lastMainRowPointer = NSEvent.mouseLocation
      }
    }
    .task(id: waitingToSelect) {
      guard waitingToSelect else { return }
      // Keep the current preview when the pointer crosses a row on its way to the sidebar.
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
