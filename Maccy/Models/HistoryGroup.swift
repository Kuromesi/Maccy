import Foundation
import SwiftData

@Model
final class HistoryGroup {
  @Attribute(.unique) var name: String
  @Transient var rowID = UUID()

  init(name: String) {
    self.name = name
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
