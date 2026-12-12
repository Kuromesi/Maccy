#if DEBUG
import AppKit

@MainActor
enum HoverTimingProbe {
  private static let board = NSPasteboard(name: .init("org.maccy.GroupHoverTiming"))
  private static var titles: [UUID: String] = [:]
  private static var entries = ""
  private static var flushQueued = false

  static func install(items: [HistoryItemDecorator]) {
    titles = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.title) })
    board.clearContents()
    _ = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .mouseEntered]) { event in
      MainActor.assumeIsolated {
        let screenPoint = event.window?.convertPoint(toScreen: event.locationInWindow) ?? NSEvent.mouseLocation
        let point = event.cgEvent?.location ?? CGPoint(
          x: screenPoint.x, y: (NSScreen.main?.frame.maxY ?? 0) - screenPoint.y
        )
        record("receipt", "\(event.type.rawValue),\(point.x),\(point.y)")
      }
      return event
    }
  }

  static func enter(_ id: UUID) {
    if let title = titles[id] { record("enter", title) }
  }

  static func record(_ kind: String, _ label: String) {
    guard !titles.isEmpty else { return }
    entries += "\(DispatchTime.now().uptimeNanoseconds)\t\(kind)\t\(label)\n"
    if !flushQueued {
      flushQueued = true
      Task { @MainActor in
        flushQueued = false
        board.clearContents()
        board.setString(entries, forType: .string)
      }
    }
  }
}
#endif
