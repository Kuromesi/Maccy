import SwiftUI

private struct HoverSelectionModifier: ViewModifier {
  @Environment(AppState.self) private var appState
  @State private var waitingToSelect = false
  var id: UUID
  var isGroupSidebarMember: Bool

  func body(content: Content) -> some View {
    content.onHover { hovering in
      waitingToSelect = false
      let navigator = appState.navigator
      if !hovering, isGroupSidebarMember, navigator.pendingMemberHover == id {
        navigator.pendingMemberHover = nil
      }
      guard hovering, !appState.editingText, !navigator.isDragAndDropInProgress else { return }
      if !isGroupSidebarMember, navigator.isKeyboardNavigating,
         navigator.lastMainRowPointer == NSEvent.mouseLocation { return }

      let crossingRows = isGroupSidebarMember
        ? navigator.selectedMemberGroup != nil && navigator.leadSelection != id
        : !appState.history.groups.isEmpty && navigator.pointerIsHeadingToPreview
      if crossingRows {
        if isGroupSidebarMember { navigator.pendingMemberHover = id }
        waitingToSelect = true
        return
      }
      if !navigator.isKeyboardNavigating && !navigator.isMultiSelectInProgress {
        navigator.selectWithoutScrolling(id: id)
        recordMainPointer()
      } else {
        navigator.hoverSelectionWhileKeyboardNavigating = id
      }
    }
    .onContinuousHover { phase in
      if case .active = phase { recordMainPointer() }
    }
    .task(id: waitingToSelect) {
      guard waitingToSelect else { return }
      // Allow the pointer to pass through another row on its way to the preview or member details.
      try? await Task.sleep(for: .milliseconds(isGroupSidebarMember ? 150 : 180))
      let navigator = appState.navigator
      guard !Task.isCancelled, waitingToSelect, !appState.editingText, !navigator.isKeyboardNavigating,
            !navigator.isMultiSelectInProgress, !navigator.isDragAndDropInProgress else { return }
      if isGroupSidebarMember, navigator.pendingMemberHover != id { return }
      waitingToSelect = false
      navigator.selectWithoutScrolling(id: id)
      recordMainPointer()
    }
  }

  private func recordMainPointer() {
    let navigator = appState.navigator
    if !isGroupSidebarMember, navigator.leadSelection == id {
      navigator.lastMainRowPointer = NSEvent.mouseLocation
    }
  }
}

extension View {
  func hoverSelectionId(_ id: UUID, isGroupSidebarMember: Bool = false) -> some View {
    modifier(HoverSelectionModifier(id: id, isGroupSidebarMember: isGroupSidebarMember))
  }
}
