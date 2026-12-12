import Defaults
import SwiftUI

struct HeaderView: View {
  @State private var appState = AppState.shared

  let controller: SlideoutController
  @FocusState.Binding var searchFocused: Bool

  var previewPlacement: SlideoutPlacement {
    return controller.placement
  }

  var body: some View {
    let headerVisible = appState.searchVisible
    let width = controller.resizingMode == .content ? controller.contentResizeWidth : controller.contentWidth
    HStack(alignment: .top, spacing: 0) {
      HStack(alignment: .center, spacing: 0) {
        ListHeaderView(
          searchFocused: $searchFocused,
          searchQuery: $appState.history.searchQuery,
          fitsTitle: width >= 240
        )
        .padding(.horizontal, Popup.horizontalPadding)
        .opacity(appState.searchVisible ? 1 : 0)
        .accessibilityHidden(!appState.searchVisible)

        ToolbarButton {
          appState.editGroup(.create(moving: nil))
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "folder.badge.plus")
            if width >= 330 { Text("group_new_title").fixedSize() }
          }
          .padding(.horizontal, 5)
          .frame(height: 23)
          .contentShape(Rectangle())
        }
        .help(Text("group_new_help"))
        .accessibilityLabel(Text("group_new_title"))
        .accessibilityIdentifier("history-create-group")

        ToolbarButton {
          controller.togglePreview()
        } label: {
          Image(
            systemName: previewPlacement == .right
              ? "sidebar.left" : "sidebar.right"
          )
        }
        .shortcutKeyHelp(
          name: .togglePreview,
          key: controller.state.isOpen ? "ClosePreview" : "OpenPreview",
          tableName: "PreviewItemView",
          replacementKey: "previewKey"
        )
        .padding(.trailing, Popup.horizontalPadding)
        .opacity(appState.searchVisible ? 1 : 0)
        .accessibilityHidden(!appState.searchVisible)
      }
      .opacity(headerVisible ? 1 : 0)
      .accessibilityHidden(!headerVisible)
      .layoutPriority(1)
    }
    .padding(.top, Popup.verticalPadding)
    .padding(.horizontal, 10)
    .animation(.default.speed(3), value: appState.navigator.leadSelection)
    .background(.clear)
    .frame(maxHeight: headerVisible ? nil : 0, alignment: .top)
    .readHeight(appState, into: \.popup.headerHeight)
  }
}
