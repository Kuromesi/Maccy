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

      let crossingRows: Bool
      if isGroupSidebarMember {
        guard NSApp.currentEvent?.type != .scrollWheel else { return }
        crossingRows = navigator.selectedMemberGroup != nil && navigator.leadSelection != id
          && navigator.lastMemberRowPointer != nil
      } else {
        crossingRows = !appState.history.groups.isEmpty && navigator.pointerIsHeadingToPreview
      }
      if crossingRows {
        if isGroupSidebarMember { navigator.pendingMemberHover = id }
        waitingToSelect = true
        return
      }
      if !navigator.isKeyboardNavigating && !navigator.isMultiSelectInProgress {
        navigator.selectWithoutScrolling(id: id)
        recordPointer()
      } else {
        navigator.hoverSelectionWhileKeyboardNavigating = id
      }
    }
    .onContinuousHover { phase in
      if case .active = phase { recordPointer() }
    }
    .task(id: waitingToSelect) {
      guard waitingToSelect else { return }
      let navigator = appState.navigator
      if isGroupSidebarMember {
        var pointerY = NSEvent.mouseLocation.y
        // Keep the target while crossing rows toward either the toolbar or the details.
        while navigator.pendingMemberHover == id && !Task.isCancelled {
          try? await Task.sleep(for: .milliseconds(50))
          let nextY = NSEvent.mouseLocation.y
          if abs(pointerY - nextY) <= 1 { break }
          pointerY = nextY
        }
      } else {
        try? await Task.sleep(for: .milliseconds(180))
      }
      guard !Task.isCancelled, waitingToSelect, !appState.editingText, !navigator.isKeyboardNavigating,
            !navigator.isMultiSelectInProgress, !navigator.isDragAndDropInProgress else { return }
      if isGroupSidebarMember, navigator.pendingMemberHover != id { return }
      waitingToSelect = false
      navigator.selectWithoutScrolling(id: id)
      recordPointer()
    }
  }

  private func recordPointer() {
    let navigator = appState.navigator
    guard navigator.leadSelection == id else { return }
    if isGroupSidebarMember {
      navigator.lastMemberRowPointer = NSEvent.mouseLocation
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
