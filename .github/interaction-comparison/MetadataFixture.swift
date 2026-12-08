#if DEBUG
import AppKit

extension AppDelegate {
  fileprivate func openMetadataFixture() {
    guard CommandLine.arguments.contains("metadata-fixture") else { return }
    let compact = CommandLine.arguments.contains("metadata-compact")
    let lightAudit = CommandLine.arguments.contains("audit-light")
    let narrowAudit = CommandLine.arguments.contains("audit-narrow")
    let smallestWidth = CommandLine.arguments.contains("audit-smallest")

    Task { @MainActor in
      do {
        let state = AppState.shared
        let width: CGFloat = smallestWidth ? 200 : (narrowAudit ? 330 : 450)
        let height: CGFloat = compact || narrowAudit ? 209 : 430
        let group = narrowAudit ? "常用命令 · 部署发布与回滚检查 · 跨项目维护手册 · 构建流程和线上巡检说明" : "元数据示例"
        NSApp.appearance = NSAppearance(named: lightAudit ? .aqua : .darkAqua)
        panel.appearance = NSApp.appearance
        Defaults[.ignoreEvents] = true
        Defaults[.pasteByDefault] = false
        Defaults[.pinTo] = narrowAudit ? .bottom : .top
        Defaults[.popupPosition] = .center
        Defaults[.showFooter] = true
        Defaults[.openPreviewAutomatically] = true
        Defaults[.previewDelay] = 300
        Defaults[.windowSize] = NSSize(width: width, height: height)
        state.preview.contentWidth = width
        state.preview.slideoutWidth = narrowAudit ? 200 : 400
        try await state.history.load()

        let dates = ISO8601DateFormatter()
        let withSource = MetadataStamp(
          first: dates.date(from: "2024-03-12T09:05:00Z")!,
          last: dates.date(from: "2026-04-17T14:20:00Z")!, count: 7, source: "com.apple.finder"
        )
        let withoutSource = MetadataStamp(
          first: dates.date(from: "2023-09-18T11:25:00Z")!,
          last: dates.date(from: "2025-10-21T16:35:00Z")!, count: 13, source: nil
        )
        let imageStamp = MetadataStamp(
          first: dates.date(from: "2022-05-02T08:15:00Z")!,
          last: dates.date(from: "2024-06-24T13:40:00Z")!, count: 4, source: "com.apple.finder"
        )

        @MainActor func add(
          _ title: String, type: NSPasteboard.PasteboardType = .string, data: Data? = nil,
          stamp: MetadataStamp? = nil, group: String? = nil, alias: String? = nil
        ) throws {
          let item = HistoryItem(contents: [HistoryItemContent(type: type.rawValue, value: data ?? Data(title.utf8))])
          item.title = title
          if let stamp {
            item.firstCopiedAt = stamp.first
            item.lastCopiedAt = stamp.last
            item.numberOfCopies = stamp.count
            item.application = stamp.source
          }
          let entry = state.history.add(item)
          if let group { try state.history.move(entry, toGroupNamed: group) }
          if let alias { try state.history.rename(entry, to: alias) }
        }

        try add("普通对照甲", stamp: withSource)
        try add("普通对照乙", stamp: withoutSource)
        try add("npm run dev", stamp: withSource, group: group)
        try add("git status --short --branch", stamp: withoutSource, group: group, alias: "检查发布分支")
        if lightAudit && !narrowAudit {
          let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Maccy QA Notes.txt")
          try Data("Maccy QA".utf8).write(to: file)
          try add("组内文件", type: .fileURL, data: Data(file.absoluteString.utf8),
                  stamp: withSource, group: group, alias: "团队说明文件")
          try add("第一行：先核对构建号\n第二行：再检查发布记录\n第三行：确认回退方案",
                  stamp: withSource, group: group, alias: "多行发布说明")
        }
        if compact || narrowAudit {
          let firstArchived = dates.date(from: "2020-04-02T12:00:00Z")!
          let lastArchived = dates.date(from: "2021-05-03T13:00:00Z")!
          for index in 1...18 {
            let number = String(format: "%02d", index)
            let archiveStamp = MetadataStamp(
              first: firstArchived, last: lastArchived.addingTimeInterval(TimeInterval(index * 60)),
              count: 3, source: nil
            )
            try add("归档记录 \(number)", stamp: archiveStamp, group: group)
          }
          for index in 1...12 { try add("普通复制 \(index)") }
        } else {
          let teal = Self.metadataFixtureImage(NSColor(srgbRed: 0.08, green: 0.72, blue: 0.68, alpha: 1))
          let purple = Self.metadataFixtureImage(NSColor(srgbRed: 0.53, green: 0.31, blue: 0.72, alpha: 1))
          try add("组内图片", type: .tiff, data: teal, stamp: imageStamp, group: group, alias: "组内图片样张")
          try add("普通图片", type: .tiff, data: purple, stamp: imageStamp, alias: "普通图片对照")
        }
        let recentStamp = MetadataStamp(first: withSource.first, last: .now, count: withSource.count, source: withSource.source)
        try add("最近复制样例", stamp: compact ? recentStamp : nil)
        if narrowAudit {
          try add("固定备忘")
          if let pinned = state.history.firstRecentItem { state.history.togglePin(pinned) }
        }
        panel.open(height: height, at: .center)
      } catch {
        NSApp.presentError(error)
      }
    }
  }

  private static func metadataFixtureImage(_ color: NSColor) -> Data {
    let image = NSImage(size: NSSize(width: 160, height: 96), flipped: false) { bounds in
      color.setFill()
      NSBezierPath(rect: bounds).fill()
      NSColor.white.setFill()
      let mountain = NSBezierPath()
      mountain.move(to: NSPoint(x: 25, y: 20))
      mountain.line(to: NSPoint(x: 76, y: 72))
      mountain.line(to: NSPoint(x: 123, y: 20))
      mountain.close()
      mountain.fill()
      return true
    }
    return image.tiffRepresentation(using: .none, factor: 1)!
  }
}

private struct MetadataStamp {
  let first: Date
  let last: Date
  let count: Int
  let source: String?
}
#endif
