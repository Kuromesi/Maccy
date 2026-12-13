import SwiftUI

struct FooterItemView: View {
  @Bindable var item: FooterItem
  @Environment(AppState.self) private var appState

  var body: some View {
    ConfirmationView(item: item) {
      ListItemView(
        id: item.id,
        selectionId: item.id,
        shortcuts: item.shortcuts,
        isSelected: item.isSelected,
        accessibilityLabel: NSLocalizedString(item.title, comment: "")
      ) {
        Text(LocalizedStringKey(item.title))
      }
    }
    .onChange(of: item.isSelected) { _, selected in
      if selected && !appState.navigator.isKeyboardNavigating && !appState.editingText && appState.preview.state.isOpen {
        appState.preview.togglePreview()
      }
    }
  }
}
