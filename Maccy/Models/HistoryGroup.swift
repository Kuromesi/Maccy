import Foundation
import SwiftData

@Model
final class HistoryGroup {
  @Attribute(.unique) var name: String

  init(name: String) {
    self.name = name
  }
}

enum HistoryGroupFilter: Hashable {
  case all
  case ungrouped
  case named(String)

  var title: String {
    switch self {
    case .all: String(localized: "group_all")
    case .ungrouped: String(localized: "group_ungrouped")
    case .named(let name): name
    }
  }

  func apply(to items: [HistoryItemDecorator]) -> [HistoryItemDecorator] {
    switch self {
    case .all: items
    case .ungrouped: items.filter { $0.item.group == nil }
    case .named(let name): items.filter { $0.item.group?.name == name }
    }
  }
}
