import Foundation

// Based on https://www.craftappco.com/blog/2018/5/30/simple-throttling-in-swift.
class Throttler {
  var minimumDelay: TimeInterval

  private var workItem: DispatchWorkItem?
  private var previousRun: Date = Date.distantPast
  private let queue: DispatchQueue

  init(minimumDelay: TimeInterval, queue: DispatchQueue = DispatchQueue.main) {
    self.minimumDelay = minimumDelay
    self.queue = queue
  }

  func throttle(_ block: @escaping () -> Void) {
    // Cancel any existing work item if it has not yet executed
    cancel()

    // Re-assign workItem with the new block task,
    // resetting the previousRun time when it executes
    let item = DispatchWorkItem { [weak self] in
      self?.workItem = nil
      self?.previousRun = Date()
      block()
    }
    workItem = item

    let delay = max(0, minimumDelay - Date().timeIntervalSince(previousRun))
    queue.asyncAfter(deadline: .now() + delay, execute: item)
  }

  func flush() {
    guard let workItem else { return }
    workItem.perform()
    workItem.cancel()
  }

  func cancel() {
    workItem?.cancel()
    workItem = nil
  }
}
