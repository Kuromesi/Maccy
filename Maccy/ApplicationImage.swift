import Defaults
import SwiftUI

class ApplicationImage {
  fileprivate static let fallbackImage = NSImage(
    systemSymbolName: "questionmark.app.dashed",
    accessibilityDescription: nil
  )!
  private static let retryInterval: TimeInterval = 60 * 60

  let bundleIdentifier: String?
  // Share one lookup for names and icons, including a bounded retry for missing apps.
  private var resolvedApp: (url: URL, name: String)?
  private var application: (url: URL, name: String)? {
    guard let bundleIdentifier else { return nil }
    if let lastChecked, Date().timeIntervalSince(lastChecked) < Self.retryInterval { return resolvedApp }
    lastChecked = .now
    resolvedApp = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier).map {
      ($0, $0.deletingPathExtension().lastPathComponent)
    }
    return resolvedApp
  }
  var name: String? { application?.name }
  private var image: NSImage?
  private var lastChecked: Date?
  private var eventSource: (any DispatchSourceFileSystemObject)?

  init(bundleIdentifier: String?, image: NSImage? = nil) {
    self.bundleIdentifier = bundleIdentifier
    self.image = image
  }

  var nsImage: NSImage {
    if let image {
      return image
    }

    if let appURL = application?.url {
      let img = NSWorkspace.shared.icon(forFile: appURL.path)
      image = img

      let descriptor = open(appURL.path, O_EVTONLY)
      if descriptor == -1 {
        let errorCode = errno
        print("Error code: \(errorCode)")
        print("Error message: \(String(cString: strerror(errorCode)))")
      } else if descriptor > 0 {
        let source = DispatchSource.makeFileSystemObjectSource(
          fileDescriptor: descriptor,
          eventMask: [.write, .delete, .rename],
          queue: .main
        )
        eventSource = source
        source.setEventHandler {
          let event = source.data
          if event.contains(.delete) || event.contains(.rename) {
            source.cancel()
            self.image = nil
            self.resolvedApp = nil
            self.lastChecked = nil
          } else if event.contains(.write) {
            // File was modified. Fetch new icon
            print("Modified", appURL.path)
            self.image = NSWorkspace.shared.icon(forFile: appURL.path)
          }
        }
        source.setCancelHandler {
          close(descriptor)
        }
        source.resume()
      }

      return img
    }

    return Self.fallbackImage
  }
}
