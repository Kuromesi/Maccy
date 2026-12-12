import SwiftUI

private extension Int {
  var groupColor: NSColor {
    NSColor(srgbRed: CGFloat(self >> 16 & 255) / 255, green: CGFloat(self >> 8 & 255) / 255,
            blue: CGFloat(self & 255) / 255, alpha: 1)
  }

  var brightness: CGFloat {
    let color = groupColor
    return 0.299 * color.redComponent + 0.587 * color.greenComponent + 0.114 * color.blueComponent
  }
}

extension GroupIcon {
  var menuImage: Image {
    let name = glyph ?? (tint == nil ? "folder" : "folder.fill")
    guard let tint, let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(paletteColors: [tint.groupColor])) else { return Image(systemName: name) }
    image.isTemplate = false
    return Image(nsImage: image).renderingMode(.original)
  }
}

struct GroupIconView: View {
  let icon: GroupIcon
  @Environment(\.colorScheme) private var colorScheme
  var browsing = false
  var selected = false

  var body: some View {
    let tint = icon.tint.map { Color(nsColor: $0.groupColor) } ?? (selected ? .white : .primary)
    let pale = (icon.tint?.brightness ?? 0) > 0.73
    Group {
      if let glyph = icon.glyph, icon.isEmoji {
        Text(verbatim: glyph).font(.system(size: 14)).fixedSize()
      } else if icon.glyph == "circle.fill" {
        Circle().fill(tint)
          .overlay(Circle().strokeBorder(selected ? .white.opacity(0.85) : .black.opacity(0.15), lineWidth: 0.75))
          .frame(width: 10, height: 10)
      } else {
        Image(systemName: icon.glyph ?? (browsing || icon.tint != nil ? "folder.fill" : "folder"))
          .resizable().scaledToFit().frame(width: 15, height: 14)
          .foregroundStyle(tint)
          .shadow(color: selected && !pale ? .white.opacity(0.95) :
                    (pale && colorScheme == .light ? .black.opacity(0.6) : .clear), radius: 0.65)
      }
    }
    .frame(width: 17, height: 17)
    .accessibilityHidden(true)
  }
}

struct GroupIconPicker: View {
  private enum Tab: Int, CaseIterable {
    case folder, symbol, emoji

    var title: LocalizedStringKey {
      switch self {
      case .folder: "group_icon_folder"
      case .symbol: "group_icon_symbol"
      case .emoji: "Emoji"
      }
    }
  }
  private static let symbols = [
    "circle.fill", "terminal.fill", "link", "doc.text.fill", "externaldrive.fill", "lightbulb.fill",
    "star.fill", "heart.fill", "bookmark.fill", "tray.full.fill", "cloud.fill", "briefcase.fill",
    "hammer.fill", "paperplane.fill", "text.bubble.fill", "tag.fill"
  ]
  private static let emojis = Array("⚡️🔗📝📂💡⭐️❤️📌💻🛠️🚀🧪📦🗂️📸✏️🍃🍎☕️🍋🍉🍊🌸🌈🐱🐳🦊🐼🐧🐙🌱🌙").map(String.init)
  private static let palette: [(rgb: Int, name: LocalizedStringKey)] = [
    (0x4F9F69, "icon_green"), (0x70D092, "icon_mint"), (0x1189FA, "icon_blue"), (0xFFB214, "icon_amber"),
    (0xFF5054, "icon_red"), (0xF675B8, "icon_pink"), (0x9E92FF, "icon_purple"), (0xFFCE19, "icon_yellow"),
    (0xFF8527, "icon_orange"), (0x4DD4C1, "icon_teal"), (0x53B1FF, "icon_sky"), (0xB5B1BE, "icon_gray"),
    (0xCCD7E2, "icon_silver"), (0xCBB6FF, "icon_lilac"), (0x90CBAF, "icon_sage"), (0xF5F5F7, "icon_white")
  ]
  private let columns = Array(repeating: GridItem(.fixed(30), spacing: 6), count: 8)
  private let name: String
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @Binding private var icon: GroupIcon
  @State private var tab: Tab
  @State private var pendingTint: Int?
  private var symbolTint: Int? { pendingTint ?? icon.tint }
  @State private var customEmoji = ""
  @FocusState private var enteringEmoji: Bool

  init(name: String, icon: Binding<GroupIcon>) {
    self.name = name
    _icon = icon
    let current = icon.wrappedValue
    _tab = State(initialValue: current.isEmoji ? .emoji : (current.glyph == nil ? .folder : .symbol))
  }

  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 7) {
        GroupIconView(icon: icon)
        Text(verbatim: name).font(.headline).lineLimit(1).truncationMode(.middle)
        Spacer()
        Button("group_icon_reset") {
          icon = GroupIcon()
          switchTab(.folder)
        }
        .buttonStyle(.link)
        .fixedSize()
        .disabled(icon == GroupIcon())
        .accessibilityIdentifier("group-icon-reset")
        Button { dismiss() } label: {
          Image(systemName: "xmark.circle.fill")
            .symbolRenderingMode(.hierarchical)
            .font(.system(size: 15)).foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel(Text("group_done"))
        .accessibilityIdentifier("group-icon-close")
      }
      HStack(spacing: 0) {
        ForEach(Tab.allCases, id: \.self) { target in
          Button { switchTab(target) } label: { tabTitle(target) }
            .accessibilityAddTraits(tab == target ? .isSelected : [])
        }
      }
      .buttonStyle(TabStyle())
      .overlay {
        // The mask keeps the white text exactly inside the moving selection.
        HStack(spacing: 0) {
          ForEach(Tab.allCases, id: \.self) { tabTitle($0) }
        }
        .foregroundStyle(.white)
        .background(Color.accentColor)
        .mask(alignment: .leading) {
          RoundedRectangle(cornerRadius: 6).frame(width: 70)
            .offset(x: CGFloat(tab.rawValue) * 70)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
      .padding(2)
      .background(.primary.opacity(0.07), in: .rect(cornerRadius: 8))
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Text("group_icon"))
      .accessibilityIdentifier("group-icon-tabs")

      // Keep the popover anchored and the grids alive when switching tabs.
      ZStack {
        page(.folder) { folders }
        page(.symbol) { symbolChoices }
        page(.emoji) { emojiChoices }
      }
      .transaction { $0.animation = nil }
    }
    .frame(width: 282)
    .padding(14)
    .onExitCommand { dismiss() }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("group-icon-picker")
  }

  private func switchTab(_ target: Tab) {
    enteringEmoji = false
    customEmoji = ""
    if target != .symbol { pendingTint = nil }
    let slide = !reduceMotion && abs(target.rawValue - tab.rawValue) == 1
    withAnimation(slide ? .easeInOut(duration: 0.12) : nil) { tab = target }
  }

  private struct TabStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      configuration.label.opacity(configuration.isPressed ? 0.75 : 1)
    }
  }

  private func tabTitle(_ target: Tab) -> some View {
    Text(target.title).fontWeight(.medium)
      .frame(width: 70, height: 24)
      .contentShape(Rectangle())
  }

  private func page<Content: View>(_ page: Tab, @ViewBuilder content: () -> Content) -> some View {
    content()
      .opacity(tab == page ? 1 : 0)
      .allowsHitTesting(tab == page)
      .accessibilityHidden(tab != page)
  }

  private var folders: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.fixed(52), spacing: 16), count: 4), spacing: 6) {
      ForEach(Self.palette, id: \.rgb) { entry in
        tile(selected: icon.glyph == nil && icon.tint == entry.rgb, width: 52, height: 40) {
          icon = GroupIcon(tint: entry.rgb)
        } label: {
          Image(systemName: "folder.fill")
            .font(.system(size: 22))
            .foregroundStyle(Color(nsColor: entry.rgb.groupColor))
            .shadow(color: .black.opacity(entry.rgb.brightness > 0.73 ? 0.55 : 0.2), radius: 0.7, y: 0.3)
        }
        .accessibilityLabel(Text(entry.name))
        .help(Text(entry.name))
        .accessibilityIdentifier("group-tint-\(String(entry.rgb, radix: 16))")
      }
    }
  }

  private var symbolChoices: some View {
    let tint = symbolTint.map { Color(nsColor: $0.groupColor) } ?? .primary
    let outline = colorScheme == .light && (symbolTint?.brightness ?? 0) > 0.73
    return VStack(spacing: 12) {
      LazyVGrid(columns: columns, spacing: 6) {
        ForEach(Self.symbols, id: \.self) { symbol in
          tile(selected: icon.glyph == symbol, height: 35) {
            icon = GroupIcon(glyph: symbol, tint: symbolTint)
            pendingTint = nil
          } label: {
            Image(systemName: symbol)
              .font(.system(size: symbol == "circle.fill" ? 11 : 15))
              .foregroundStyle(tint)
              .shadow(color: outline ? .black.opacity(0.6) : .clear, radius: 0.65)
          }
          .accessibilityIdentifier("group-icon-\(symbol)")
        }
      }
      Divider()
      swatches
    }
  }

  private var swatches: some View {
    LazyVGrid(columns: columns, spacing: 6) {
      ForEach(Self.palette, id: \.rgb) { entry in
        let selected = symbolTint == entry.rgb
        tile(selected: selected, outline: false, height: 35) {
          if icon.glyph != nil && !icon.isEmoji {
            icon.tint = entry.rgb
          } else {
            pendingTint = entry.rgb
          }
        } label: {
          Circle().fill(Color(nsColor: entry.rgb.groupColor)).frame(width: 16, height: 16)
            .overlay(Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
            .overlay {
              if selected {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                  .foregroundStyle(entry.rgb.brightness < 0.56 ? .white : .black.opacity(0.8))
              }
            }
        }
        .accessibilityLabel(Text(entry.name))
        .help(Text(entry.name))
        .accessibilityIdentifier("group-tint-\(String(entry.rgb, radix: 16))")
      }
    }
  }

  private var emojiChoices: some View {
    let invalid = !customEmoji.isEmpty && !GroupIcon.acceptsEmoji(customEmoji)
    return VStack(spacing: 8) {
      LazyVGrid(columns: columns, spacing: 6) {
        ForEach(Self.emojis, id: \.self) { emoji in
          tile(selected: icon.glyph == emoji) {
            customEmoji = ""
            icon = GroupIcon(glyph: emoji)
          } label: {
            Text(verbatim: emoji).font(.system(size: 17))
          }
          .accessibilityIdentifier("group-emoji-\(emoji)")
        }
      }
      Divider()
        .opacity(invalid ? 0 : 1)
        .overlay {
          if invalid {
            Text("group_icon_invalid").font(.caption).foregroundStyle(.red).fixedSize()
          }
        }
      HStack {
        if let glyph = icon.glyph, icon.isEmoji, !Self.emojis.contains(glyph) {
          Text(verbatim: glyph)
        }
        TextField("group_icon_input", text: $customEmoji)
          .focused($enteringEmoji)
          .accessibilityIdentifier("group-emoji-input")
          .onChange(of: customEmoji) { _, value in
            if GroupIcon.acceptsEmoji(value) {
              icon = GroupIcon(glyph: value)
              customEmoji = ""
            }
          }
        Button("group_icon_other") {
          enteringEmoji = true
          NSApp.orderFrontCharacterPalette(nil)
        }
        .keyboardShortcut(.space, modifiers: [.control, .command])
      }
      .disabled(tab != .emoji)
    }
  }

  private func tile<Label: View>(
    selected: Bool, outline: Bool = true, width: CGFloat = 30, height: CGFloat = 30,
    action: @escaping () -> Void, @ViewBuilder label: () -> Label
  ) -> some View {
    Button(action: action) { label().frame(width: width, height: height) }
      .buttonStyle(TileStyle(selected: selected && outline))
      .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private struct TileStyle: ButtonStyle {
    let selected: Bool
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
      configuration.label
        .background(.primary.opacity(hovered ? 0.08 : 0), in: .rect(cornerRadius: 6))
        .overlay {
          if selected || configuration.isPressed {
            RoundedRectangle(cornerRadius: 6)
              .strokeBorder(Color.accentColor.opacity(selected ? 1 : 0.55), lineWidth: 1.25)
          }
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
    }
  }
}
