import Defaults
import SwiftUI
import UniformTypeIdentifiers

private enum PinReorderDrag {
  static let contentType = UTType(exportedAs: "org.p0deje.Maccy.pin-reorder")
}

struct PinsView: View {
  @Environment(AppState.self) private var appState

  var items: [HistoryItemDecorator]
  @Default(.windowSize) private var windowSize
  @State private var contentHeight: CGFloat = 0
  @State private var draggedItems: [HistoryItemDecorator] = []

  private var isDragAndDropEnabled: Bool {
    !appState.history.isFiltered
  }

  var body: some View {
    let popup = appState.popup
    let available = windowSize.height - popup.headerHeight - popup.footerHeight - 2 * Popup.verticalSeparatorPadding - 1
    let limit = max(Popup.itemHeight, min(available / 2, available - 3 * Popup.itemHeight - 1))
    ScrollViewReader { proxy in
      ScrollView {
        rows(thumbnailLimit: limit - 2 * Popup.verticalPadding)
          .readHeight($contentHeight)
      }
      .scrollBounceBehavior(.basedOnSize)
      .frame(height: min(limit, max(contentHeight, CGFloat(items.count) * Popup.itemHeight)))
      .accessibilityIdentifier("history-pins-scroll-view")
      .onChange(of: appState.navigator.scrollTarget) { _, target in
        if let target, items.contains(where: { $0.id == target }) { proxy.scrollTo(target) }
      }
    }
  }

  private func rows(thumbnailLimit: CGFloat) -> some View {
    LazyVStack(spacing: 0) {
      if isDragAndDropEnabled {
        MultipleSelectionListView(items: items) { prev, item, next, index in
          HistoryItemView(
            item: item,
            previous: prev,
            next: next,
            index: index,
            maximumThumbnailHeight: thumbnailLimit
          )
          .draggableItem(item)
        }
        .draggableContainer(
          items: items,
          contentType: PinReorderDrag.contentType,
          dragPreview: { draggedItems in
            MultipleSelectionListView(items: draggedItems) { prev, item, next, index in
              HistoryItemView(
                item: item,
                previous: prev,
                next: next,
                index: index
              )
            }
            .background(.regularMaterial)
            .clipShape(SelectionAppearance.none.rect(cornerRadius: Popup.cornerRadius))
          },
          selection: Binding(
            get: { appState.navigator.selection },
            set: { appState.navigator.selection = $0 }
          ),
          draggedItems: $draggedItems,
          moveAction: { source, destination in
            withAnimation(.default.speed(2)) {
              move(from: source, to: destination)
            }
          }
        )
      } else {
        MultipleSelectionListView(items: items) { prev, item, next, index in
          HistoryItemView(
            item: item,
            previous: prev,
            next: next,
            index: index,
            maximumThumbnailHeight: thumbnailLimit
          )
        }
      }
    }
    .excludeFromWindowMovableByBackground()
  }

  func move(from source: IndexSet, to destination: Int) {
    appState.history.movePin(from: source, to: destination)
  }
}
