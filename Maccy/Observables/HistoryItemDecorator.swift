import AppKit.NSWorkspace
import Defaults
import Foundation
import Observation
import Sauce

@Observable
class HistoryItemDecorator: Identifiable, Hashable, HasVisibility {
  private static let previewMaxParagraphSize = 10_000

  static func == (lhs: HistoryItemDecorator, rhs: HistoryItemDecorator) -> Bool {
    return lhs.id == rhs.id
  }

  static var previewImageSize: NSSize { NSScreen.forPopup?.visibleFrame.size ?? NSSize(width: 2048, height: 1536) }
  static var thumbnailImageSize: NSSize { NSSize(width: 340, height: Defaults[.imageMaxHeight]) }

  let id = UUID()

  var title: String = "" {
    didSet {
      // Only the row uses this bounded string. Keep the ends for middle truncation.
      if let end = title.index(title.startIndex, offsetBy: 256, limitedBy: title.endIndex), end < title.endIndex {
        rowTitle = "\(title.prefix(128))…\(title.suffix(128))"
      } else {
        rowTitle = title
      }
    }
  }
  private(set) var rowTitle = ""
  var attributedTitle: AttributedString?
  var titleHint: String?
  private(set) var searchContext: (text: AttributedString, isGroup: Bool)?

  var isVisible: Bool = true
  var selectionIndex: Int = -1
  var isSelected: Bool {
    return selectionIndex != -1
  }
  var shortcuts: [KeyShortcut] = []

  var application: String? {
    item.universalClipboard ? "iCloud" : applicationImage.name
  }

  var hasImage: Bool { item.image != nil }
  var hasFileURLs: Bool { !item.fileURLs.isEmpty }
  var hasPlainText: Bool { item.text != nil }
  var hasRichText: Bool { item.rtf != nil || item.html != nil }
  var canEditContent: Bool { hasPlainText || hasRichText || hasImage }
  var extractedImageText: String? {
    guard hasImage, !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    return item.title
  }

  var previewImageGenerationTask: Task<(), Error>?
  var thumbnailImageGenerationTask: Task<(), Error>?
  var previewImage: NSImage?
  private(set) var previewText = SizedString("")
  var thumbnailImage: NSImage?
  var applicationImage: ApplicationImage

  @ObservationIgnored
  private(set) lazy var imageSize: String? = item.imageData.map {
    ByteCountFormatter.string(fromByteCount: Int64($0.count), countStyle: .file)
  }

  // 10k characters seems to be more than enough on large displays
  var text: String { previewText.string.shortened(to: 10_000) }
  var searchableContent: String { item.hasImageRepresentation ? item.title : text }

  var isPinned: Bool { item.pin != nil }
  var isUnpinned: Bool { item.pin == nil }

  func hash(into hasher: inout Hasher) {
    // We need to hash title and attributedTitle, so SwiftUI knows it needs to update the view if they chage
    hasher.combine(id)
    hasher.combine(title)
    hasher.combine(attributedTitle)
  }

  private(set) var item: HistoryItem

  var multiSelectionIndex: Int? {
    guard selectionIndex >= 0, AppState.shared.navigator.isMultiSelectInProgress else {
      return nil
    }
    return selectionIndex
  }

  // Describe the complete item independently of its potentially truncated visual content.
  var accessibilityLabel: String {
    var parts: [String] = []
    if hasImage, item.alias == nil, let image = item.image {
      let size = image.pixelSize
      parts.append(
        String(
          format: NSLocalizedString("history_item_image_accessibility_label_no_app", comment: ""),
          Int(size.width),
          Int(size.height)
        )
      )
    } else {
      parts.append(title)
    }
    if let titleHint { parts.append(titleHint) }
    if let searchContext {
      let snippet = String(searchContext.text.characters)
      parts.append(searchContext.isGroup ? String(localized: "group_section") + " " + snippet : snippet)
    }
    if let application = application {
      parts.append(application)
    }
    if isPinned {
      parts.append(NSLocalizedString("history_item_pinned_accessibility_value", comment: ""))
    }
    if let index = multiSelectionIndex {
      parts.append(
        String(
          format: NSLocalizedString("history_item_selected_accessibility_value", comment: ""),
          index + 1,
          AppState.shared.navigator.selection.count
        )
      )
    }
    return parts.joined(separator: ", ")
  }

  init(_ item: HistoryItem, shortcuts: [KeyShortcut] = []) {
    self.item = item
    self.shortcuts = shortcuts
    self.applicationImage = ApplicationImageCache.shared.getImage(item: item)

    synchronizeItemPin()
    synchronizeItemTitle()
    synchronizeItemText()
  }

  @MainActor
  func ensureThumbnailImage() {
    guard item.image != nil else {
      return
    }
    guard thumbnailImage == nil else {
      return
    }
    guard thumbnailImageGenerationTask == nil else {
      return
    }
    thumbnailImageGenerationTask = Task { [weak self] in
      self?.generateThumbnailImage()
    }
  }

  @MainActor
  func ensurePreviewImage() {
    guard item.image != nil else {
      return
    }
    guard previewImage == nil else {
      return
    }
    guard previewImageGenerationTask == nil else {
      return
    }
    previewImageGenerationTask = Task { [weak self] in
      self?.generatePreviewImage()
    }
  }

  @MainActor
  func asyncGetPreviewImage() async -> NSImage? {
    if let image = previewImage {
      return image
    }
    ensurePreviewImage()
    _ = await previewImageGenerationTask?.result
    return previewImage
  }

  @MainActor
  func cleanupImages() {
    thumbnailImageGenerationTask?.cancel()
    previewImageGenerationTask?.cancel()
    thumbnailImage?.recache()
    previewImage?.recache()
    thumbnailImage = nil
    previewImage = nil
    item.clearDecodedImageCache()
  }

  @MainActor
  private func generateThumbnailImage() {
    guard let image = item.image else {
      return
    }
    thumbnailImage = image.resized(to: HistoryItemDecorator.thumbnailImageSize)
  }

  @MainActor
  private func generatePreviewImage() {
    guard let image = item.image else {
      return
    }
    previewImage = image.resized(to: HistoryItemDecorator.previewImageSize)
  }

  @MainActor
  func sizeImages() {
    generatePreviewImage()
    generateThumbnailImage()
  }

  func highlight(_ query: String, _ ranges: [Range<String.Index>], in field: Search.MatchField = .title) {
    titleHint = nil
    searchContext = nil
    attributedTitle = nil
    guard !query.isEmpty else { return }
    if field == .title, let match = ranges.first, match.upperBound > title.prefix(500).endIndex {
      // Preserve the matched text instead of clipping it off the end of a long title.
      let start = title.index(match.lowerBound, offsetBy: -8, limitedBy: title.startIndex) ?? title.startIndex
      let end = title.index(match.upperBound, offsetBy: 8, limitedBy: title.endIndex) ?? title.endIndex
      var snippet = highlighted(title[start..<end], ranges: ranges)
      if start > title.startIndex { snippet = AttributedString("…") + snippet }
      if end < title.endIndex { snippet += AttributedString("…") }
      attributedTitle = snippet
    } else if field == .title {
      attributedTitle = highlighted(title.prefix(500), ranges: ranges)
    } else if let match = ranges.first {
      let isGroup = field == .group
      let source: String
      if isGroup {
        guard let group = item.group else { return }
        source = group.name
      } else {
        source = searchableContent
      }
      let before = source.index(match.lowerBound, offsetBy: -8, limitedBy: source.startIndex) ?? source.startIndex
      let start = source[before..<match.lowerBound].lastIndex(where: \.isNewline).map { source.index(after: $0) } ?? before
      let end = source.index(match.lowerBound, offsetBy: 80, limitedBy: source.endIndex) ?? source.endIndex
      var snippet = highlighted(source[start..<end], ranges: ranges)
      if start > source.startIndex { snippet = AttributedString("…") + snippet }
      if end < source.endIndex { snippet += AttributedString("…") }
      searchContext = (snippet, isGroup)
    }
  }

  private func highlighted(_ source: Substring, ranges: [Range<String.Index>]) -> AttributedString {
    var attributedString = AttributedString(source)
    for range in ranges {
      let clipped = range.clamped(to: source.startIndex..<source.endIndex)
      guard !clipped.isEmpty else { continue }
      let offset = source.distance(from: source.startIndex, to: clipped.lowerBound)
      let count = source.distance(from: clipped.lowerBound, to: clipped.upperBound)
      let characters = attributedString.characters
      let lowerBound = characters.index(characters.startIndex, offsetBy: offset)
      let upperBound = characters.index(lowerBound, offsetBy: count)
      switch Defaults[.highlightMatch] {
      case .bold:
        attributedString[lowerBound..<upperBound].font = .bold(.body)()
      case .italic:
        attributedString[lowerBound..<upperBound].font = .italic(.body)()
      case .underline:
        attributedString[lowerBound..<upperBound].underlineStyle = .single
      default:
        attributedString[lowerBound..<upperBound].backgroundColor = .findHighlightColor
        attributedString[lowerBound..<upperBound].foregroundColor = .black
      }
    }

    return attributedString
  }

  private func synchronizeItemPin() {
    _ = withObservationTracking {
      item.pin
    } onChange: { [weak self] in
      DispatchQueue.main.async {
        guard let self else { return }
        if let pin = self.item.pin {
          self.shortcuts = KeyShortcut.create(character: pin)
        }
        // History assigns numeric shortcuts when unpinning. Preserve them when
        // this observation callback runs after the history has been updated.
        self.synchronizeItemPin()
      }
    }
  }

  private func synchronizeItemTitle() {
    title = withObservationTracking {
      item.displayTitle
    } onChange: { [weak self] in
      DispatchQueue.main.async { [weak self] in
        self?.synchronizeItemTitle()
      }
    }
  }

  private func synchronizeItemText() {
    previewText = withObservationTracking {
      SizedString(item.previewableText, maxParagraphBytes: Self.previewMaxParagraphSize)
    } onChange: { [weak self] in
      DispatchQueue.main.async { [weak self] in
        self?.synchronizeItemText()
      }
    }
  }
}
