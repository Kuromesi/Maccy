import SwiftData
import SwiftUI

struct ContentView: View {
  @State private var appState = AppState.shared
  @State private var modifierFlags = ModifierFlags()
  @State private var scenePhase: ScenePhase = .background
  @State private var groupToReveal: (HistoryGroup, HistoryItemDecorator?)?

  @FocusState private var searchFocused: Bool

  var body: some View {
    ZStack {
      if #available(macOS 26.0, *) {
        GlassEffectView()
      } else {
        VisualEffectView()
      }

      KeyHandlingView(searchQuery: $appState.history.searchQuery, searchFocused: $searchFocused) {
        VStack(spacing: 0) {
          SlideoutView(controller: appState.preview) {
            HeaderView(
              controller: appState.preview,
              searchFocused: $searchFocused
            )
            .disabled(appState.renamingItem != nil)

            VStack(alignment: .leading, spacing: 0) {
              HistoryListView(
                searchQuery: $appState.history.searchQuery,
                searchFocused: $searchFocused
              )

              FooterView(footer: appState.footer)
                .disabled(appState.renamingItem != nil)
            }
            .animation(.default.speed(3), value: appState.history.items)
            .animation(
              .default.speed(3),
              value: appState.history.pasteStack?.id
            )
            .padding(.horizontal, Popup.horizontalPadding)
            .onAppear {
              searchFocused = true
            }
            .onMouseMove {
              let navigator = appState.navigator
              if navigator.returningFromIconPicker && navigator.lastMainRowPointer == NSEvent.mouseLocation { return }
              if navigator.isKeyboardNavigating { navigator.isKeyboardNavigating = false }
              if appState.preview.state.isOpen && !appState.history.groups.isEmpty {
                navigator.previewPath.record(NSEvent.mouseLocation, at: ProcessInfo.processInfo.systemUptime)
              }
            }
          } slideout: {
            SlideoutContentView()
          }
          .frame(minHeight: 0)
          .layoutPriority(1)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .task {
        try? await appState.history.load()
      }
    }
    .animation(.easeInOut(duration: 0.2), value: appState.searchVisible)
    .sheet(item: $appState.renameSheetItem, onDismiss: { appState.isEditingItem = false }) { item in
      HistoryItemRenameView(item: item)
        .padding(8)
        .frame(width: 320)
    }
    .sheet(item: $appState.groupEdit, onDismiss: finishGroupEdit) { edit in
      HistoryGroupEditView(action: edit.action) { group, item in
        groupToReveal = (group, item)
      }
    }
    .environment(appState)
    .environment(modifierFlags)
    .environment(\.scenePhase, scenePhase)
    .onChange(of: appState.editingText) { _, editing in
      if !editing { searchFocused = true }
    }
    // FloatingPanel is not a scene, so let's implement custom scenePhase..
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) {
      guard !appState.isEditingItem else { return }

      if let window = $0.object as? NSWindow,
         let bundleIdentifier = Bundle.main.bundleIdentifier,
         window.identifier == NSUserInterfaceItemIdentifier(bundleIdentifier) {
        scenePhase = .active
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) {
      guard !appState.isEditingItem else { return }

      if let window = $0.object as? NSWindow,
         let bundleIdentifier = Bundle.main.bundleIdentifier,
         window.identifier == NSUserInterfaceItemIdentifier(bundleIdentifier) {
        scenePhase = .background
      }
    }
  }

  private func finishGroupEdit() {
    appState.isEditingItem = false
    if let (group, item) = groupToReveal {
      groupToReveal = nil
      appState.history.revealGroup(group, selecting: item)
    }
  }
}

#Preview {
  ContentView()
    .environment(\.locale, .init(identifier: "en"))
    .modelContainer(Storage.shared.container)
}
