import Foundation
import SwiftData

struct GroupIcon: Equatable {
  // A single emoji, an SF Symbol name or nil for the standard folder.
  var glyph: String?
  var tint: Int?

  var isEmoji: Bool { glyph?.count == 1 }

  static func acceptsEmoji(_ text: String) -> Bool {
    guard text.count == 1, let first = text.unicodeScalars.first, first.properties.isEmoji else { return false }
    // ASCII digits, # and * only form emoji as part of a keycap.
    return !first.isASCII || text.unicodeScalars.last?.value == 0x20E3
  }
}

@Model
final class HistoryGroup {
  @Attribute(.unique) var name: String
  private var iconGlyph: String?
  private var iconTint: Int?
  @Transient var rowID = UUID()

  var icon: GroupIcon {
    get { GroupIcon(glyph: iconGlyph, tint: iconTint) }
    set {
      iconGlyph = newValue.glyph
      iconTint = newValue.tint
    }
  }

  init(name: String, icon: GroupIcon = .init()) {
    self.name = name
    self.iconGlyph = icon.glyph
    self.iconTint = icon.tint
  }
}

enum HistoryGroupNameError: LocalizedError {
  case duplicate

  var errorDescription: String? { String(localized: "group_name_exists") }
}

enum HistoryRow: Identifiable, Equatable {
  case item(HistoryItemDecorator)
  case group(HistoryGroup, count: Int)

  var id: UUID {
    switch self {
    case .item(let item): item.id
    case .group(let group, _): group.rowID
    }
  }

  var entry: HistoryItemDecorator? {
    if case .item(let item) = self { return item }
    return nil
  }
}
