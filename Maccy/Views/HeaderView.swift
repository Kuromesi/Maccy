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
    let headerVisible = appState.searchVisible || !appState.history.groups.isEmpty
    HStack(alignment: .top, spacing: 0) {
      HStack(alignment: .center, spacing: 0) {
        ListHeaderView(
          searchFocused: $searchFocused,
          searchQuery: $appState.history.searchQuery
        )
        .padding(.horizontal, Popup.horizontalPadding)
        .opacity(appState.searchVisible ? 1 : 0)
        .accessibilityHidden(!appState.searchVisible)

        HistoryGroupFilterMenu(history: appState.history)
          .padding(.trailing, Popup.horizontalPadding)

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
