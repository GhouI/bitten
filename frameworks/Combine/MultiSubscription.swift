// A subscription over several others.

/// The downstream's one subscription over several upstream subscriptions
/// (merge, combineLatest, zip, flatMap): cancelling it cancels them all.
final class _MultiSubscription: Subscription {
  private let lock = _CombineLock()
  private var subscriptions: [Subscription] = []
  var onCancel: (() -> Void)? {
    get { return lock.withLock { _onCancel } }
    set { lock.withLock { _onCancel = newValue } }
  }
  private var _onCancel: (() -> Void)?
  var cancelled: Bool { return lock.withLock { _cancelled } }
  private var _cancelled = false
  /// What the operator keeps between values (its state object): owned by
  /// the subscription the downstream holds, let go once over.
  var owner: AnyObject? {
    get { return lock.withLock { _owner } }
    set { lock.withLock { _owner = newValue } }
  }
  private var _owner: AnyObject?
  func add(_ s: Subscription) {
    let ok: Bool = lock.withLock {
      if _cancelled { return false }
      subscriptions.append(s)
      return true
    }
    if !ok { s.cancel() }
  }
  func request(_ demand: Subscribers.Demand) {
    let all = lock.withLock { subscriptions }
    for s in all { s.request(demand) }
  }
  func cancel() {
    let (all, c): ([Subscription], (() -> Void)?) = lock.withLock {
      guard !_cancelled else { return ([], nil) }
      _cancelled = true
      let prev = subscriptions
      subscriptions = []
      let prevC = _onCancel
      _onCancel = nil
      _owner = nil
      return (prev, prevC)
    }
    for s in all { s.cancel() }
    c?()
  }
}
