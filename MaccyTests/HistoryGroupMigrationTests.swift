import AppKit
import SwiftData
import Testing
@testable import Maccy

// Keep the persisted properties from 2.8.0 so this test creates an old store.
private enum Maccy280 {
  @Model final class HistoryItem {
    var application: String?
    var firstCopiedAt: Date = Date.now
    var lastCopiedAt: Date = Date.now
    var numberOfCopies = 1
    var pin: String?
    var title = ""
    @Relationship(deleteRule: .cascade, inverse: \HistoryItemContent.item)
    var contents: [HistoryItemContent] = []
    @Transient private var cachedDecodedImage: NSImage?

    init() {}
  }

  @Model final class HistoryItemContent {
    var type = ""
    var value: Data?
    @Relationship var item: HistoryItem?

    init(type: String, value: Data) {
      self.type = type
      self.value = value
    }
  }
}

@Test @MainActor
func groupAnExistingHistoryItemFrom280() throws {
  let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  let configuration = ModelConfiguration(url: directory.appending(path: "Storage.sqlite"))
  let data = Data("git status".utf8)
  do {
    let legacy = try ModelContainer(for: Maccy280.HistoryItem.self, configurations: configuration)
    let item = Maccy280.HistoryItem()
    legacy.mainContext.insert(item)
    item.title = "git status"
    item.pin = "s"
    item.contents = [Maccy280.HistoryItemContent(type: "public.utf8-plain-text", value: data)]
    try legacy.mainContext.save()
  }
  do {
    let migrated = try ModelContainer(for: HistoryItem.self, configurations: configuration)
    let item = try #require(migrated.mainContext.fetch(FetchDescriptor<HistoryItem>()).first)
    #expect(item.group == nil)
    let group = HistoryGroup(name: "Commands")
    #expect(group.icon == GroupIcon())
    try migrated.mainContext.transaction {
      migrated.mainContext.insert(group)
      item.group = group
      group.icon = GroupIcon(glyph: "terminal.fill", tint: 0x70D092)
      migrated.mainContext.insert(HistoryGroup(name: "Ideas", icon: GroupIcon(glyph: "👩🏽‍💻")))
    }
  }
  do {
    let reopened = try ModelContainer(for: HistoryItem.self, configurations: configuration)
    let item = try #require(reopened.mainContext.fetch(FetchDescriptor<HistoryItem>()).first)
    #expect(item.group?.name == "Commands")
    #expect(item.group?.icon == GroupIcon(glyph: "terminal.fill", tint: 0x70D092))
    let ideas = try reopened.mainContext.fetch(FetchDescriptor<HistoryGroup>()).first { $0.name == "Ideas" }
    #expect(ideas?.icon == GroupIcon(glyph: "👩🏽‍💻"))
    #expect(item.title == "git status")
    #expect(item.pin == "s")
    #expect(item.contents.first?.value == data)
  }
  try FileManager.default.removeItem(at: directory)
}
