import SwiftUI

private extension Color {
  init(groupTint rgb: Int, onLightBackground: Bool = false) {
    // Keep the original swatch, but give light glyphs enough contrast on white.
    let scale = (onLightBackground ? 0.66 : 1.0) / 255
    self.init(.sRGB, red: Double(rgb >> 16 & 255) * scale,
              green: Double(rgb >> 8 & 255) * scale, blue: Double(rgb & 255) * scale)
  }
}

struct GroupIconView: View {
  let icon: GroupIcon
  @Environment(\.colorScheme) private var colorScheme
  var browsing = false
  var selected = false

  var body: some View {
    let tint = icon.tint.map { Color(groupTint: $0, onLightBackground: colorScheme == .light) } ?? .primary
    Group {
      if let glyph = icon.glyph, icon.isEmoji {
        Text(verbatim: glyph).font(.system(size: 14)).fixedSize()
      } else if icon.glyph == "circle.fill" {
        Circle().fill(tint)
          .overlay(Circle().strokeBorder(.white.opacity(selected ? 0.85 : 0.25), lineWidth: 0.75))
          .frame(width: 10, height: 10)
      } else {
        Image(systemName: icon.glyph ?? (browsing || icon.tint != nil ? "folder.fill" : "folder"))
          .resizable().scaledToFit().frame(width: 15, height: 14)
          .foregroundStyle(selected ? .white : tint)
      }
    }
    .frame(width: 17, height: 17)
    .accessibilityHidden(true)
  }
}

struct GroupIconPicker: View {
  private enum Tab { case folder, symbol, emoji }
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
  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.dismiss) private var dismiss
  @Binding private var icon: GroupIcon
  @State private var tab: Tab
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
          tab = .folder
          customEmoji = ""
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
      Picker("group_icon", selection: $tab) {
        Text("group_icon_folder").tag(Tab.folder)
        Text("group_icon_symbol").tag(Tab.symbol)
        Text(verbatim: "Emoji").tag(Tab.emoji)
      }
      .labelsHidden().pickerStyle(.segmented)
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

  private func page<Content: View>(_ page: Tab, @ViewBuilder content: () -> Content) -> some View {
    content()
      .opacity(tab == page ? 1 : 0)
      .allowsHitTesting(tab == page)
      .accessibilityHidden(tab != page)
  }

  private var folders: some View {
    LazyVGrid(columns: Array(repeating: GridItem(.fixed(66), spacing: 6), count: 4), spacing: 6) {
      ForEach(Self.palette, id: \.rgb) { entry in
        let tint = Color(groupTint: entry.rgb, onLightBackground: colorScheme == .light)
        tile(selected: icon.glyph == nil && icon.tint == entry.rgb, tint: tint, width: 66, height: 40) {
          icon = GroupIcon(tint: entry.rgb)
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "folder.fill").foregroundStyle(Color(groupTint: entry.rgb))
              .shadow(color: .black.opacity(0.2), radius: 0.5, y: 0.5)
            Text(entry.name).font(.caption).lineLimit(1)
          }
        }
        .accessibilityLabel(Text(entry.name))
        .accessibilityIdentifier("group-tint-\(String(entry.rgb, radix: 16))")
      }
    }
  }

  private var symbolChoices: some View {
    let tint = icon.tint.map { Color(groupTint: $0, onLightBackground: colorScheme == .light) } ?? .primary
    return VStack(spacing: 12) {
      LazyVGrid(columns: columns, spacing: 6) {
        ForEach(Self.symbols, id: \.self) { symbol in
          tile(selected: icon.glyph == symbol, tint: tint, height: 35) {
            icon = GroupIcon(glyph: symbol, tint: icon.tint)
          } label: {
            Image(systemName: symbol)
              .font(.system(size: symbol == "circle.fill" ? 11 : 15))
              .foregroundStyle(tint)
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
        let color = Color(groupTint: entry.rgb)
        let selected = icon.tint == entry.rgb
        tile(selected: selected, tint: Color(groupTint: entry.rgb, onLightBackground: colorScheme == .light), height: 35) {
          icon = GroupIcon(glyph: icon.isEmoji ? "circle.fill" : icon.glyph ?? "circle.fill", tint: entry.rgb)
        } label: {
          Circle().fill(color).frame(width: 16, height: 16)
            .overlay(Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
            .overlay {
              if selected {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.black.opacity(0.78))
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
    VStack(spacing: 8) {
      LazyVGrid(columns: columns, spacing: 6) {
        ForEach(Self.emojis, id: \.self) { emoji in
          tile(selected: icon.glyph == emoji, tint: .accentColor) {
            customEmoji = ""
            icon = GroupIcon(glyph: emoji)
          } label: {
            Text(verbatim: emoji).font(.system(size: 17))
          }
          .accessibilityIdentifier("group-emoji-\(emoji)")
        }
      }
      Divider()
      HStack {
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
      .overlay(alignment: .bottomLeading) {
        if !customEmoji.isEmpty && !GroupIcon.acceptsEmoji(customEmoji) {
          Text("group_icon_input").font(.caption2).foregroundStyle(.red).offset(y: 13)
        }
      }
    }
  }

  private func tile<Label: View>(
    selected: Bool, tint: Color, width: CGFloat = 30, height: CGFloat = 30,
    action: @escaping () -> Void, @ViewBuilder label: () -> Label
  ) -> some View {
    Button(action: action) {
      label().frame(width: width, height: height)
        .background(selected ? tint.opacity(0.14) : Color.secondary.opacity(0.08), in: .rect(cornerRadius: 6))
        .overlay {
          if selected { RoundedRectangle(cornerRadius: 6).strokeBorder(tint, lineWidth: 1.25) }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
