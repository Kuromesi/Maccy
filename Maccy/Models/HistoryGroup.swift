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

struct HistoryGroupSummary {
  var textCount = 0
  var imageCount = 0
  var fileCount = 0
  var lastCopiedAt: Date?

  init(group: HistoryGroup, items: some Sequence<HistoryItemDecorator>) {
    for entry in items where entry.item.group == group {
      let item = entry.item
      if item.hasImageRepresentation {
        imageCount += 1
      } else if !item.fileURLs.isEmpty {
        fileCount += 1
      } else {
        textCount += 1
      }
      lastCopiedAt = max(lastCopiedAt ?? item.lastCopiedAt, item.lastCopiedAt)
    }
  }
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
