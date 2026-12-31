// Events from outside the app - links and files it is asked to open, and
// user activities - and the views and scenes that handle them.

import AppKit
import Foundation

enum _ExternalEvent {
  case url(URL)
  case activity(NSUserActivity)
  /// What the conditions of views and scenes are compared with.
  var identifier: String {
    switch self {
    case .url(let u): return u.absoluteString
    case .activity(let a): return a.targetContentIdentifier ?? a.webpageURL?.absoluteString ?? ""
    }
  }
  /// Whether it has one of the conditions in it, whatever the case and
  /// accents; "*" is in everything, and an empty condition in nothing.
  func matches(_ conditions: Set<String>) -> Bool {
    let identifier = self.identifier
    return conditions.contains { condition in
      if condition == "*" { return true }
      return !condition.isEmpty && identifier.range(of: condition, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
  }
}

/// A view's part in outside events.
struct _ExternalEventModifier: ViewModifier {
  var preferring: Set<String> = [], allowing: Set<String> = []
  var handler: ((_ExternalEvent) -> Void)?
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _ViewOutputs(_ExternalEventNode(modifier.value, content: body(_Graph(), inputs).node, environment: inputs.environment))
  }
}
final class _ExternalEventNode: _ViewNode {
  let modifier: _ExternalEventModifier
  init(_ modifier: _ExternalEventModifier, content: _ViewNode, environment: EnvironmentValues) {
    self.modifier = modifier
    super.init(environment: environment, children: [content])
  }
}

extension View {
  public func onOpenURL(perform action: @escaping (URL) -> Void) -> some View {
    return modifier(_ExternalEventModifier(handler: { if case .url(let u) = $0 { action(u) } }))
  }
  public func onContinueUserActivity(_ activityType: String, perform action: @escaping (NSUserActivity) -> Void) -> some View {
    return modifier(_ExternalEventModifier(handler: { if case .activity(let a) = $0, a.activityType == activityType { action(a) } }))
  }
  public func handlesExternalEvents(preferring: Set<String>, allowing: Set<String>) -> some View {
    return modifier(_ExternalEventModifier(preferring: preferring, allowing: allowing))
  }
  /// Advertises an activity while the view is shown and `isActive`.
  public func userActivity(_ activityType: String, isActive: Bool = true, _ update: @escaping (NSUserActivity) -> Void) -> some View {
    return modifier(_UserActivityModifier(type: activityType, isActive: isActive, update: update))
  }
  public func userActivity<P>(_ activityType: String, element: P?, _ update: @escaping (P, NSUserActivity) -> Void) -> some View {
    return modifier(_UserActivityModifier(type: activityType, isActive: element != nil, update: { if let e = element { update(e, $0) } }))
  }
}

private final class _AdvertisedActivity {
  var shown = false
  private var activity: NSUserActivity?
  func update(_ m: _UserActivityModifier) {
    guard shown, m.isActive else {
      activity?.invalidate()
      activity = nil
      return
    }
    if activity?.activityType != m.type {
      activity?.invalidate()
      activity = NSUserActivity(activityType: m.type)
    }
    guard let a = activity else { return }
    m.update(a)
    a.becomeCurrent()
  }
}
struct _UserActivityModifier: ViewModifier {
  let type: String
  let isActive: Bool
  let update: (NSUserActivity) -> Void
  @State private var advertised = _AdvertisedActivity()
  func body(content: Content) -> some View {
    let advertised = self.advertised
    advertised.update(self)
    return content.onAppear {
      advertised.shown = true
      advertised.update(self)
    }.onDisappear {
      advertised.shown = false
      advertised.update(self)
    }
  }
}

extension _HostingViewBase {
  func _externalEventModifiers() -> [_ExternalEventModifier] {
    var found: [_ExternalEventModifier] = []
    func find(_ n: _ViewNode) {
      if let e = n as? _ExternalEventNode { found.append(e.modifier) }
      for c in n.children { find(c) }
    }
    find(_layout())
    return found
  }
  func _receive(_ event: _ExternalEvent) {
    for m in _externalEventModifiers() { m.handler?(event) }
  }
}

extension _AppHost {
  func receiveExternalEvents() {
    _bn_set_url_receiver { urls in
      MainActor.assumeIsolated {
        for case let u as URL in urls { _AppHost.shared.receive(.url(u)) }
      }
    }
    var token: NSObjectProtocol?
    token = NotificationCenter.default.addObserver(forName: NSNotification.Name("NSApplicationDidFinishLaunchingNotification"), object: nil,
                                                   queue: nil) { _ in
      MainActor.assumeIsolated {
        _AppHost.shared.launchWindow = nil
        if let t = token { NotificationCenter.default.removeObserver(t) }
        token = nil
      }
    }
  }

  /// Sends an event where Apple's rules say: an open scene that prefers it,
  /// or else one that allows it; or else a new window of the first scene
  /// that names it, or of the first that names nothing.
  func receive(_ event: _ExternalEvent) {
    let conditions = windows.filter { $0 !== launchWindow }.map { ($0, $0.host?._externalEventModifiers() ?? []) }
    for named in [\_ExternalEventModifier.preferring, \_ExternalEventModifier.allowing] {
      for (w, modifiers) in conditions where event.matches(Set(modifiers.flatMap { $0[keyPath: named] })) {
        if w.window.isMiniaturized { w.window.deminiaturize(nil) }
        w.window.makeKeyAndOrderFront(nil)
        w.host?._receive(event)
        return
      }
    }
    let candidates = scenes.filter { $0.isWindow }
    guard let entry = candidates.first(where: { event.matches($0.config.opensFor ?? []) })
      ?? candidates.first(where: { $0.config.opensFor == nil }) else {
      // An app of menu bar extras alone has only those.
      if candidates.isEmpty { for e in extras.values { e.receive(event) } }
      return
    }
    // The app was launched for this: the window it opened meanwhile is the
    // new one, or was not to open.
    let unasked = launchWindow
    launchWindow = nil
    let target: _SceneWindow
    if let w = unasked, w.entry.key == entry.key {
      target = w
    } else {
      target = open(entry, value: nil)
      unasked?.window.close()
    }
    // Once the window has appeared.
    DispatchQueue.main.async { MainActor.assumeIsolated { target.host?._receive(event) } }
  }
}
extension _MenuBarExtraItem {
  func receive(_ event: _ExternalEvent) {
    for case let host as _HostingViewBase in item.button?.subviews ?? [] { host._receive(event) }
    openContent?._receive(event)
  }
}

@_silgen_name("bn_set_url_receiver")
internal func _bn_set_url_receiver(_ receiver: @escaping @convention(block) (NSArray) -> Void)
