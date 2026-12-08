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
        let navigator = appState.navigator
        let crossingRows = isGroupSidebarMember
          ? navigator.pointerIsHeadingToMemberDetails
          : !appState.history.groups.isEmpty && navigator.pointerIsHeadingToPreview
        if crossingRows {
          waitingToSelect = true
          return
        }
        if !appState.navigator.isKeyboardNavigating && !appState.navigator.isMultiSelectInProgress {
          navigator.selectWithoutScrolling(id: id)
          recordPointer()
        } else {
          appState.navigator.hoverSelectionWhileKeyboardNavigating = id
        }
      }
    }
    .onContinuousHover { phase in
      if case .active = phase { recordPointer() }
    }
    .task(id: waitingToSelect) {
      guard waitingToSelect else { return }
      // Allow the pointer to pass through another row on its way to the preview or member details.
      try? await Task.sleep(for: .milliseconds(isGroupSidebarMember ? 150 : 180))
      guard !Task.isCancelled, waitingToSelect, !appState.editingText, !appState.navigator.isKeyboardNavigating,
            !appState.navigator.isMultiSelectInProgress, !appState.navigator.isDragAndDropInProgress else { return }
      waitingToSelect = false
      appState.navigator.selectWithoutScrolling(id: id)
      recordPointer()
    }
  }

  private func recordPointer() {
    let navigator = appState.navigator
    guard navigator.leadSelection == id else { return }
    if isGroupSidebarMember {
      navigator.lastSidebarMemberPointer = NSEvent.mouseLocation
    } else {
      navigator.lastMainRowPointer = NSEvent.mouseLocation
    }
  }
}

extension View {
  func hoverSelectionId(_ id: UUID, isGroupSidebarMember: Bool = false) -> some View {
    modifier(HoverSelectionModifier(id: id, isGroupSidebarMember: isGroupSidebarMember))
  }
}
