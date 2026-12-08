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
      let navigator = appState.navigator
      if isGroupSidebarMember {
        var pointerY = NSEvent.mouseLocation.y
        // Keep the current details while the pointer is moving downward through the list.
        while navigator.pendingMemberHover == id && !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(55))
          let nextY = NSEvent.mouseLocation.y
          if pointerY - nextY <= 1 { break }
          pointerY = nextY
        }
      } else {
        // Allow the pointer to cross a history row on its way to the preview.
        try? await Task.sleep(for: .milliseconds(180))
      }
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
