// Observation (libswiftObservation): the machinery behind @Observable.
// The macro expands each stored property into accessors that report reads
// (`access`) and writes (`withMutation`) to the object's registrar;
// `withObservationTracking` collects the reads made while it runs and calls
// `onChange` once, on the first write to any of them.

import _Concurrency

public protocol Observable {}

// The macros (expanded by the toolchain's ObservationMacros plugin): a class
// marked @Observable gets a registrar and tracked accessors calling it.
@attached(member, names: named(_$observationRegistrar), named(access), named(withMutation), named(shouldNotifyObservers))
@attached(memberAttribute)
@attached(extension, conformances: Observable)
public macro Observable() = #externalMacro(module: "ObservationMacros", type: "ObservableMacro")
@attached(accessor, names: named(init), named(get), named(set), named(_modify))
@attached(peer, names: prefixed(`_`))
public macro ObservationTracked() = #externalMacro(module: "ObservationMacros", type: "ObservationTrackedMacro")
@attached(accessor)
public macro ObservationIgnored() = #externalMacro(module: "ObservationMacros", type: "ObservationIgnoredMacro")

/// One `withObservationTracking` call in progress (or waiting for its
/// change): the properties it read and what to do when one changes.
final class _Tracking {
  var observed: Set<_Key> = []
  var onChange: (() -> Void)?
  /// Fired or cancelled: no longer waits on any property (lists drop it
  /// lazily).
  var done = false
  /// Made by SwiftUI (for the statistics). Set before the tracking is
  /// registered, never after, so readers under the lock see it settled.
  let fromSwiftUI: Bool
  /// Fires after the write rather than before it (Observations: the value
  /// read after waking is the new one).
  let firesOnDidSet: Bool
  /// What it read, the tracking around it reads too (withObservationTracking
  /// nests that way); SwiftUI's per-view tracking keeps each view's reads
  /// its own.
  let propagatesToParent: Bool
  /// The lists it joined (a registrar that goes drops its lists, and a
  /// new one at the same address makes new ones: only these are its).
  /// (Weakly: a list holds its trackings.)
  var joined: [_Joined] = []
  init(fromSwiftUI: Bool = false, firesOnDidSet: Bool = false, propagatesToParent: Bool = true) {
    self.fromSwiftUI = fromSwiftUI
    self.firesOnDidSet = firesOnDidSet
    self.propagatesToParent = propagatesToParent
  }
}
struct _Joined {
  let key: _Key
  weak var waiters: _Waiters?
}

/// The trackings waiting on one property, in the order they began. A
/// tracking that stops is counted out here and dropped from the list when
/// the dead outnumber the live, so cancelling the many trackings of a
/// rebuilt tree is not quadratic in how many watch the same property.
final class _Waiters {
  var list: [_Tracking] = []
  var dead = 0
  var live: Int { return list.count - dead }
}

struct _Key: Hashable {
  let object: ObjectIdentifier
  let keyPath: AnyKeyPath
}

@_silgen_name("os_unfair_lock_lock") internal func _bitten_lock(_ l: UnsafeMutablePointer<UInt32>)
@_silgen_name("os_unfair_lock_unlock") internal func _bitten_unlock(_ l: UnsafeMutablePointer<UInt32>)
@_silgen_name("pthread_self") internal func _bitten_thread() -> UInt

/// Shared by every thread: observable objects are read and written from
/// any of them (models mutated by background tasks while views track them
/// on the main thread), so the tables below are only touched under this
/// lock, and callbacks run outside it.
private let lock: UnsafeMutablePointer<UInt32> = {
  let l = UnsafeMutablePointer<UInt32>.allocate(capacity: 1)
  l.initialize(to: 0)
  return l
}()
@inline(__always) private func locked<R>(_ body: () -> R) -> R {
  _bitten_lock(lock)
  defer { _bitten_unlock(lock) }
  return body()
}

@_silgen_name("getenv") internal func _bitten_getenv(_ name: UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
@_silgen_name("write") internal func _bitten_write(_ fd: Int32, _ p: UnsafePointer<UInt8>?, _ n: Int) -> Int
/// BITTEN_OBSERVATION_DEBUG: log each write that fires a tracked change.
private let _debugObservation = _bitten_getenv("BITTEN_OBSERVATION_DEBUG") != nil

/// What each thread is currently tracking (a stack, because tracking can
/// nest).
nonisolated(unsafe) private var trackingStacks: [UInt: [_Tracking]] = [:]

/// Registrations waiting for a change, by observed property (of a
/// registrar), and the properties waited on per registrar.
nonisolated(unsafe) private var waiting: [_Key: _Waiters] = [:]
nonisolated(unsafe) private var waitedOn: [ObjectIdentifier: Set<AnyKeyPath>] = [:]

/// A registrar's identity. Registrations belong to it, as in Observation:
/// when the object (and so its registrar) goes, what waited on its
/// properties is let go, and a new object at the same address doesn't
/// fire it.
final class _RegistrarBox: @unchecked Sendable {
  deinit {
    let me = ObjectIdentifier(self)
    let dropped: [_Waiters] = locked {
      guard let paths = waitedOn.removeValue(forKey: me) else { return [] }
      var out: [_Waiters] = []
      out.reserveCapacity(paths.count)
      for p in paths {
        if let w = waiting.removeValue(forKey: _Key(object: me, keyPath: p)) { out.append(w) }
      }
      return out
    }
    // Released outside the lock: a dropped onChange closure may drop another
    // @Observable or signal whose deinit takes `lock`.
    withExtendedLifetime(dropped) {}
  }
}

private func _wait(_ t: _Tracking, _ key: _Key) {
  let w: _Waiters
  if let have = waiting[key] {
    w = have
  } else {
    w = _Waiters()
    waiting[key] = w
    waitedOn[key.object, default: []].insert(key.keyPath)
  }
  w.list.append(t)
  t.joined.append(_Joined(key: key, waiters: w))
}
/// A tracking (already marked done) leaves the list `w` it joined for `key`.
/// Anything removed is collected in `dropped` so it is released after `lock`
/// is unlocked (re-entering `lock` from a deinit would deadlock).
private func _unwait(_ w: _Waiters, _ key: _Key, dropped: inout [Any]) {
  w.dead += 1
  guard waiting[key] === w else { return }   // dropped with its registrar
  if w.live <= 0 {
    if let old = waiting.removeValue(forKey: key) { dropped.append(old) }
    waitedOn[key.object]?.remove(key.keyPath)
    if waitedOn[key.object]?.isEmpty == true { waitedOn[key.object] = nil }
  } else if w.dead * 2 > w.list.count {
    let old = w.list
    w.list = old.filter { !$0.done }
    w.dead = 0
    dropped.append(old)
  }
}

/// For BITTEN_ALLOC_STATS reports: how many properties are watched, the
/// registrations waiting on them (and how many of those are cancelled but
/// not yet dropped), and the most watched.
@_silgen_name("bitten_obs_stats") public func _bitten_obs_stats() {
  let snapshot: (watched: Int, entries: Int, dead: Int, ui: Int, byPath: [(Int, AnyKeyPath)]) = locked {
    var entries = 0, dead = 0, ui = 0
    var byPath: [(Int, AnyKeyPath)] = []
    byPath.reserveCapacity(waiting.count)
    for (k, w) in waiting {
      entries += w.list.count
      dead += w.dead
      for t in w.list where !t.done && t.fromSwiftUI { ui += 1 }
      byPath.append((w.list.count - w.dead, k.keyPath))
    }
    return (waiting.count, entries, dead, ui, byPath)
  }
  var most = snapshot.byPath
  most.sort { $0.0 > $1.0 }
  var line = "bitten: observation: \(snapshot.watched) properties watched, \(snapshot.entries - snapshot.dead) registrations waiting (\(snapshot.dead) cancelled, not yet dropped; \(snapshot.ui) live from SwiftUI); most: "
  line += most.prefix(5).map { "\($0.1) \($0.0)" }.joined(separator: ", ") + "\n"
  line.withUTF8 { _ = _bitten_write(2, $0.baseAddress, $0.count) }
}

public struct ObservationRegistrar: Sendable {
  let box = _RegistrarBox()
  public init() {}

  public func access<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {
    let key = _Key(object: ObjectIdentifier(box), keyPath: keyPath)
    let thread = _bitten_thread()
    locked {
      guard let current = trackingStacks[thread]?.last else { return }
      current.observed.insert(key)
    }
  }

  public func willSet<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {
    _fire(_Key(object: ObjectIdentifier(box), keyPath: keyPath), didSet: false)
  }

  public func didSet<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {
    _fire(_Key(object: ObjectIdentifier(box), keyPath: keyPath), didSet: true)
  }

  public func withMutation<Subject: Observable, Member, T>(of subject: Subject, keyPath: KeyPath<Subject, Member>,
                                                           _ mutation: () throws -> T) rethrows -> T {
    willSet(subject, keyPath: keyPath)
    defer { didSet(subject, keyPath: keyPath) }
    return try mutation()
  }
}

/// A write to the property `key` names, before it is made (`didSet`
/// false) or after: the trackings waiting on it for that moment fire, once
/// each, and stop listening to the other properties they read.
private func _fire(_ key: _Key, didSet: Bool) {
  let (changes, dropped): ([() -> Void], [Any]) = locked {
    guard let w = waiting[key] else { return ([], []) }
    var out: [() -> Void] = []
    var drop: [Any] = []
    // Trackings waiting for the other moment of the same write stay.
    var others = false
    for t in w.list where !t.done {
      if t.firesOnDidSet != didSet {
        others = true
        continue
      }
      t.done = true
      for j in t.joined { if let o = j.waiters, o !== w { _unwait(o, j.key, dropped: &drop) } }
      drop.append(t.joined)
      t.joined = []
      if let change = t.onChange { out.append(change) }
      t.onChange = nil
    }
    if others {
      if !out.isEmpty {
        drop.append(w.list)
        w.list = w.list.filter { !$0.done }
        w.dead = 0
      }
    } else {
      if let old = waiting.removeValue(forKey: key) { drop.append(old) }
      waitedOn[key.object]?.remove(key.keyPath)
      if waitedOn[key.object]?.isEmpty == true { waitedOn[key.object] = nil }
    }
    return (out, drop)
  }
  withExtendedLifetime(dropped) {}
  if !changes.isEmpty && _debugObservation {
    var line = "bitten: observation: \(key.keyPath) changed\n"
    line.withUTF8 { _ = _bitten_write(2, $0.baseAddress, $0.count) }
  }
  for change in changes { change() }
}

extension ObservationRegistrar: Codable {
  public init(from decoder: any Decoder) throws { self.init() }
  public func encode(to encoder: any Encoder) throws {}
}

extension ObservationRegistrar: Hashable {
  public static func == (lhs: ObservationRegistrar, rhs: ObservationRegistrar) -> Bool { return true }
  public func hash(into hasher: inout Hasher) {}
}

public func withObservationTracking<T>(_ apply: () -> T, onChange: @autoclosure () -> @Sendable () -> Void) -> T {
  return _track(apply, onChange()).0
}

/// For SwiftUI here: tracks as withObservationTracking does, and returns a
/// token that stops the wait for a change (a view's tree rebuilt or gone
/// no longer needs to hear of the properties it read).
public func _bitten_withObservationTracking<T>(_ apply: () -> T,
                                               onChange: @escaping @Sendable () -> Void) -> (T, AnyObject?) {
  return _track(apply, onChange, fromSwiftUI: true)
}
/// The same, choosing whether the reads also count for the tracking around
/// this one. SwiftUI evaluates each view's body in a tracking of its own and
/// keeps its reads there, so a change re-evaluates only the views that read
/// it, not every view around them.
public func _bitten_withObservationTracking<T>(_ apply: () -> T, propagateToParent: Bool,
                                               onChange: @escaping @Sendable () -> Void) -> (T, AnyObject?) {
  return _track(apply, onChange, fromSwiftUI: true, propagateToParent: propagateToParent)
}
public func _bitten_cancelObservationTracking(_ token: AnyObject) {
  guard let t = token as? _Tracking else { return }
  let dropped: [Any] = locked {
    if t.done { return [] }
    t.done = true
    var drop: [Any] = []
    for j in t.joined { if let o = j.waiters { _unwait(o, j.key, dropped: &drop) } }
    drop.append(t.joined)
    t.joined = []
    if let c = t.onChange {
      drop.append(c)
      t.onChange = nil
    }
    return drop
  }
  withExtendedLifetime(dropped) {}
}

private func _track<T>(_ apply: () -> T, _ onChange: @autoclosure () -> @Sendable () -> Void,
                      fromSwiftUI: Bool = false, propagateToParent: Bool = true) -> (T, AnyObject?) {
  let t = _trackBegin(_Tracking(fromSwiftUI: fromSwiftUI, propagatesToParent: propagateToParent))
  let result = apply()
  return (result, _trackEnd(t, onChange()))
}

/// Tracking in two halves, for reads made by a call that has to be awaited
/// (on the thread the two halves run on, which the call does not leave).
private func _trackBegin(_ t: _Tracking) -> _Tracking {
  let thread = _bitten_thread()
  locked { trackingStacks[thread, default: []].append(t) }
  return t
}

private func _trackEnd(_ t: _Tracking, _ onChange: @autoclosure () -> @Sendable () -> Void) -> AnyObject? {
  let thread = _bitten_thread()
  let observed: Set<_Key> = locked {
    trackingStacks[thread]?.removeLast()
    if trackingStacks[thread]?.isEmpty == true { trackingStacks[thread] = nil }
    // What the inner tracking read, the enclosing one read too (as Swift's
    // Observation merges a nested access list into the one around it).
    if t.propagatesToParent { trackingStacks[thread]?.last?.observed.formUnion(t.observed) }
    return t.observed
  }
  if observed.isEmpty { return nil }
  let change = onChange()
  locked {
    t.onChange = change
    for key in observed { _wait(t, key) }
    // Filed under each key (and in `joined`): the set is not needed again,
    // and registrations can wait a long time (until a change) holding it.
    t.observed = []
  }
  return t
}

// Observations: an async sequence of a closure's values. The first is the
// closure's value when first asked for; each later one comes after a
// change to a property the previous call read (changes made before the
// value is asked for are coalesced into one). It ends when the closure
// returns .finish (untilFinished), throws, reads nothing observable, or
// the waiting task is cancelled.
public struct Observations<Element: Sendable, Failure: Error>: AsyncSequence, Sendable {
  public enum Iteration: Sendable {
    case next(Element)
    case finish
  }
  enum Source: Sendable {
    case value(@isolated(any) @Sendable () throws(Failure) -> Element)
    case iteration(@isolated(any) @Sendable () throws(Failure) -> Iteration)
  }
  let source: Source
  public init(@_inheritActorContext _ emit: @escaping @isolated(any) @Sendable () throws(Failure) -> Element) {
    source = .value(emit)
  }
  init(source: Source) { self.source = source }
  public static func untilFinished(@_inheritActorContext _ emit: @escaping @isolated(any) @Sendable () throws(Failure) -> Iteration)
    -> Observations<Element, Failure> {
    return Observations(source: .iteration(emit))
  }

  public struct Iterator: AsyncIteratorProtocol {
    let source: Source
    var signal: _ObservationsSignal? = nil
    var started = false
    var finished = false
    @_implements(AsyncIteratorProtocol, Failure) public typealias __AsyncIteratorProtocol_Failure = Failure

    public mutating func next() async throws(Failure) -> Element? {
      return try await next(isolation: nil)
    }

    public mutating func next(isolation iterationIsolation: isolated (any Actor)? = #isolation) async throws(Failure) -> Element? {
      if finished { return nil }
      if Task.isCancelled {
        finish()
        return nil
      }
      if started {
        guard let signal else { finished = true; return nil }
        let changed = await signal.wait()
        // Fired (it waits on nothing more) or cancelled: either way its
        // registrations are let go now, not when the iterator goes.
        signal.cancelTracking()
        self.signal = nil
        if !changed || Task.isCancelled { finished = true; return nil }
      }
      started = true
      let fresh = _ObservationsSignal()
      let isolation: (any Actor)?
      switch source {
      case .value(let f): isolation = f.isolation
      case .iteration(let f): isolation = f.isolation
      }
      let (outcome, token) = await _observationsEmit(isolation, source, fresh)
      if let token { fresh.hold(token) }
      signal = token == nil ? nil : fresh
      switch outcome {
      case .success(.next(let value)):
        return value
      case .success(.finish):
        finish()
        return nil
      case .failure(let error):
        finish()
        throw error
      }
    }
    /// No more values: what the last call read is no longer watched.
    private mutating func finish() {
      finished = true
      signal?.cancelTracking()
      signal = nil
    }
  }
  public func makeAsyncIterator() -> Iterator { return Iterator(source: source) }
  public typealias AsyncIterator = Iterator
  @_implements(AsyncSequence, Failure) public typealias __AsyncSequence_Failure = Failure
}

/// Runs the closure on its own isolation, tracking what it reads.
private func _observationsEmit<Element, Failure>(_ isolation: isolated (any Actor)?,
                                                 _ source: Observations<Element, Failure>.Source,
                                                 _ signal: _ObservationsSignal) async
  -> (Result<Observations<Element, Failure>.Iteration, Failure>, AnyObject?) {
  let t = _trackBegin(_Tracking(firesOnDidSet: true))
  var outcome: Result<Observations<Element, Failure>.Iteration, Failure>
  do throws(Failure) {
    switch source {
    case .value(let f): outcome = .success(.next(try await f()))
    case .iteration(let f): outcome = .success(try await f())
    }
  } catch {
    outcome = .failure(error)
  }
  // Weakly: an iterator that goes lets its signal go, which cancels the
  // registrations (they would otherwise wait for a change for as long as
  // the observed objects live). Skip registering when ending.
  let token: AnyObject?
  if case .success(.next) = outcome {
    token = _trackEnd(t, { [weak signal] in signal?.fire() })
  } else {
    _trackDiscard(t)
    token = nil
  }
  return (outcome, token)
}

/// Pops a tracking frame without registering its reads (used when the
/// tracked call is finishing and will never wait for a change).
private func _trackDiscard(_ t: _Tracking) {
  let thread = _bitten_thread()
  let observed: Set<_Key> = locked {
    trackingStacks[thread]?.removeLast()
    if trackingStacks[thread]?.isEmpty == true { trackingStacks[thread] = nil }
    if t.propagatesToParent { trackingStacks[thread]?.last?.observed.formUnion(t.observed) }
    defer { t.observed = [] }
    return t.observed
  }
  withExtendedLifetime(observed) {}
}

/// A change, or a wait for one; true once a change came, false when the
/// waiting task was cancelled.
public final class _ObservationsSignal: @unchecked Sendable {
  var fired = false
  var cancelled = false
  var waiter: CheckedContinuation<Bool, Never>? = nil
  /// The registration that fires this signal, until it is let go.
  var token: AnyObject? = nil
  func hold(_ t: AnyObject) { locked { token = t } }
  /// Stops waiting for a change (the registration is cancelled).
  func cancelTracking() {
    let t: AnyObject? = locked {
      defer { token = nil }
      return token
    }
    if let t { _bitten_cancelObservationTracking(t) }
  }
  deinit {
    if let t = token { _bitten_cancelObservationTracking(t) }
  }
  func fire() {
    let w: CheckedContinuation<Bool, Never>? = locked {
      fired = true
      defer { waiter = nil }
      return waiter
    }
    w?.resume(returning: true)
  }
  func wait() async -> Bool {
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
        let now: Bool? = locked {
          if cancelled { return false }
          if fired { return true }
          waiter = c
          return nil
        }
        if let now { c.resume(returning: now) }
      }
    } onCancel: {
      let w: CheckedContinuation<Bool, Never>? = locked {
        cancelled = true
        defer { waiter = nil }
        return waiter
      }
      w?.resume(returning: false)
    }
  }
}
