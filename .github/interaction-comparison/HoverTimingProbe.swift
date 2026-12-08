#if DEBUG
import AppKit

@MainActor
enum HoverTimingProbe {
  private static let board = NSPasteboard(name: .init("org.maccy.GroupHoverTiming"))
  private static var enabled = false
  private static var entries = ""
  private static var flushQueued = false

  static func install() {
    enabled = true
    board.clearContents()
    _ = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
      if let quartz = event.cgEvent {
        let marker = quartz.getIntegerValueField(.eventSourceUserData)
        let point = quartz.location
        MainActor.assumeIsolated {
          record("receipt", "\(marker),\(point.x),\(point.y)")
        }
      }
      return event
    }
  }

  static func record(_ kind: String, _ label: String) {
    guard enabled else { return }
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
