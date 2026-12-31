// What the program's tips did, kept in a file from one start to the next.
import Foundation

final class Store: @unchecked Sendable {
  static let shared = Store()

  struct Testing { var all: Bool?, each: [ObjectIdentifier: Bool] = [:] }
  struct Donated: Codable { var date: Date, info: Data }
  struct Record: Codable { var displays = 0, seconds = 0.0, invalidated: Tips.InvalidationReason? }
  struct Kept: Codable {
    var tips: [String: Record] = [:], parameters: [String: Data] = [:], events: [String: [Donated]] = [:]
    var lastDisplay: Date?
  }
  struct Display { var since: Date, views: Int, tip: any Tip }

  private let lock = NSRecursiveLock()
  private var kept = Kept(), file: URL?, frequency: TimeInterval?  /* nil until configured */
  private var values: [String: any Sendable] = [:]
  private var displayed: [String: Display] = [:]
  private var testing = Testing()
  private var observers: [Int: () -> Void] = [:], nextObserver = 0
  private var wake: Date?

  private func locked<R>(_ body: () throws -> R) rethrows -> R {
    lock.lock()
    defer { lock.unlock() }
    return try body()
  }
  /// Changes what is known, saves it and tells whoever looks.
  private func change(_ body: () -> Void) {
    let told = locked {
      body()
      if let file, let data = try? JSONEncoder().encode(kept) { try? data.write(to: file, options: .atomic) }
      return Array(observers.values)
    }
    told.forEach { $0() }
  }

  func configure(_ options: [Tips.ConfigurationOption]) throws {
    try locked {
      guard frequency == nil else { throw TipKitError.tipsDatastoreAlreadyConfigured }
      var folder: URL?, seconds: TimeInterval = 0
      for option in options {
        switch option.kind {
        case .frequency(let f): seconds = f.seconds
        case .location(let l): folder = l.folder
        case .cloud: break
        }
      }
      if folder == nil {
        folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
          .appendingPathComponent(Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName)
      }
      let place = folder!.appendingPathComponent(".tipkit")
      try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
      file = place.appendingPathComponent("tips.json")
      let before = kept
      if let data = try? Data(contentsOf: file!), let read = try? JSONDecoder().decode(Kept.self, from: data) { kept = read }
      kept.parameters.merge(before.parameters) { $1 }  // what was set and donated before this call
      kept.events.merge(before.events) { $0 + $1 }
      kept.tips.merge(before.tips) { $1 }
      frequency = seconds
    }
    change {}
  }
  func resetAll() throws { change { (kept, values, displayed) = (Kept(), [:], [:]) } }
  func test(_ body: (inout Testing) -> Void) { change { body(&testing) } }

  // MARK: Looking
  func observe(_ body: @escaping () -> Void) -> Int {
    return locked {
      nextObserver += 1
      observers[nextObserver] = body
      return nextObserver
    }
  }
  func forget(_ observer: Int) { locked { observers[observer] = nil } }
  func updates<Value: Equatable & Sendable>(_ value: @escaping @Sendable () -> Value) -> AsyncStream<Value> {
    return AsyncStream { continuation in
      nonisolated(unsafe) var last: Value?
      let tell = { [self] in
        locked {
          let now = value()
          if last != now { continuation.yield(now) }
          last = now
        }
      }
      let observer = observe(tell)
      continuation.onTermination = { _ in self.forget(observer) }
      tell()
    }
  }
  /// Looks again at that time, when something becomes possible or is over.
  private func look(at date: Date) {
    if let wake, wake > Date(), wake <= date { return }
    wake = date
    DispatchQueue.global().asyncAfter(deadline: .now() + max(0, date.timeIntervalSinceNow) + 0.01) { self.change { self.expire() } }
  }

  // MARK: Status
  private struct Limits {
    var ignoresFrequency = false, count: Int?, seconds: TimeInterval?
    init(_ tip: any Tip) {
      for option in tip.options {
        switch option {
        case let o as Tips.IgnoresDisplayFrequency: ignoresFrequency = o.value
        case let o as Tips.MaxDisplayCount: count = o.value
        case let o as Tips.MaxDisplayDuration: seconds = o.value
        default: break
        }
      }
    }
  }
  func status(of tip: any Tip) -> Tips.Status {
    return locked {
      let id = tip.id, type = type(of: (tip as? AnyTip)?.tip ?? tip)
      if let shown = testing.each[ObjectIdentifier(type)] ?? testing.all { return shown ? .available : .pending }
      let record = kept.tips[id] ?? Record()
      if let reason = record.invalidated { return .invalidated(reason) }
      guard let frequency else { return .pending }
      let limits = Limits(tip)
      if displayed[id] == nil {  // the last time, the program may have ended with it on the screen
        if let most = limits.count, record.displays >= most { return .invalidated(.displayCountExceeded) }
        if let most = limits.seconds, record.seconds >= most { return .invalidated(.displayDurationExceeded) }
      }
      guard tip.rules.allSatisfy({ $0.holds() }) else { return .pending }
      if displayed[id] == nil, !limits.ignoresFrequency, let last = kept.lastDisplay, -last.timeIntervalSinceNow < frequency {
        look(at: last + frequency)
        return .pending
      }
      return .available
    }
  }
  func invalidate(_ id: String, _ reason: Tips.InvalidationReason) {
    change { if kept.tips[id]?.invalidated == nil { kept.tips[id, default: Record()].invalidated = reason } }
  }
  func reset(_ id: String) { change { kept.tips[id] = nil } }

  // MARK: On the screen
  func appeared(_ tip: any Tip) {
    change {
      if displayed[tip.id] != nil {
        displayed[tip.id]!.views += 1
        return
      }
      displayed[tip.id] = Display(since: Date(), views: 1, tip: tip)
      kept.tips[tip.id, default: Record()].displays += 1
      kept.lastDisplay = Date()
      if let most = Limits(tip).seconds { look(at: Date() + max(0, most - kept.tips[tip.id]!.seconds)) }
    }
  }
  func disappeared(_ tip: any Tip) {
    change {
      guard var display = displayed[tip.id] else { return }
      display.views -= 1
      displayed[tip.id] = display.views > 0 ? display : nil
      if display.views > 0 { return }
      kept.tips[tip.id, default: Record()].seconds += -display.since.timeIntervalSinceNow
      if kept.tips[tip.id]!.invalidated == nil, case .invalidated(let reason) = status(of: tip) { kept.tips[tip.id]!.invalidated = reason }
    }
  }
  /// Ends what has been on the screen for as long as it may.
  private func expire() {
    for (id, display) in displayed {
      guard let most = Limits(display.tip).seconds, kept.tips[id]?.invalidated == nil else { continue }
      let left = most - (kept.tips[id]?.seconds ?? 0) + display.since.timeIntervalSinceNow
      if left <= 0 { kept.tips[id, default: Record()].invalidated = .displayDurationExceeded } else { look(at: Date() + left) }
    }
  }

  // MARK: Parameters and events
  // In arrays, because a single number or text is not a JSON document everywhere.
  func parameter<Value: Codable & Sendable>(_ id: String, kept isKept: Bool) -> Value? {
    return locked {
      if let value = values[id] as? Value { return value }
      return isKept ? kept.parameters[id].flatMap { try? JSONDecoder().decode([Value].self, from: $0) }?.first : nil
    }
  }
  func setParameter<Value: Codable & Sendable>(_ id: String, _ value: Value, kept isKept: Bool) {
    change {
      values[id] = value
      if isKept, let data = try? JSONEncoder().encode([value]) { kept.parameters[id] = data }
    }
  }
  private func within(_ list: [Donated], _ limit: Tips.DonationLimit?) -> [Donated] {
    guard let limit else { return list }
    let young = limit.maximumAge.map { age in list.filter { -$0.date.timeIntervalSinceNow < age.seconds } } ?? list
    return young.suffix(max(0, limit.maximumCount))
  }
  func donations(_ id: String, _ limit: Tips.DonationLimit?) -> [Donated] { return locked { within(kept.events[id] ?? [], limit) } }
  func donate<Info: Encodable>(_ id: String, _ info: Info, _ limit: Tips.DonationLimit?) {
    guard let data = try? JSONEncoder().encode([info]) else { return }
    change { kept.events[id] = within((kept.events[id] ?? []) + [Donated(date: Date(), info: data)], limit) }
  }
  func deleteDonations(_ id: String) { change { kept.events[id] = nil } }
}
