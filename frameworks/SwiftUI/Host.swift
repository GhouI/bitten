// The application host: runs the App, opens its windows, keeps the graph
// up to date, and hosts views in AppKit (NSHostingView/Controller).

@MainActor
final class _AppHost {
  static let shared = _AppHost()

  var delegate: NSObject?
  /// The windows open now, with the scenes they come from.
  var windows: [_SceneWindow] = []
  let undoManager = UndoManager()
  /// The scenes the app declares, in order, as last evaluated.
  var scenes: [_SceneEntry] = []
  var extras: [String: _MenuBarExtraItem] = [:]

  var appName: String {
    return ProcessInfo.processInfo.processName
  }

  /// The delegate type an adaptor names; the delegate itself is made when
  /// the app launches (or first asked for), not while the App value is
  /// being initialized.
  var delegateType: (NSObject & NSApplicationDelegate).Type?
  func installDelegate(_ type: (NSObject & NSApplicationDelegate).Type) {
    if delegateType == nil { delegateType = type }
  }
  /// Set for a delegate that is observable.
  var watchDelegate: ((NSObject, _ViewInputs) -> Void)?
  func makeDelegate() -> NSObject? {
    if delegate == nil, let type = delegateType {
      let d = type.init()
      delegate = d
      NSApplication.shared.delegate = d
    }
    return delegate
  }

  /// State in the App value (`@State`, `@StateObject`, ...) lives here,
  /// for as long as the app runs.
  let appContext = _RenderContext()
  var app: Any?

  func start<A: App>(_ app: A) {
    let nsapp = NSApplication.shared
    _ = makeDelegate()
    self.app = app
    appContext.scheduleRebuild = { [weak self] in
      Task { @MainActor in self?.scheduleRefresh() }
    }
    evaluate = { [unowned self] in
      var a = app
      let inputs = self.sceneInputs("app")
      self.appContext.beginBuild()
      _withObservation(inputs) {
        if let d = self.makeDelegate() { self.watchDelegate?(d, inputs) }
        _installDynamicProperties(&a, inputs: self.sceneInputs("app"))
        self.visit(a.body, path: "app")
      }
      self.appContext.endBuild()
    }
    evaluateScenes()
    let center = NotificationCenter.default
    for name in ["NSApplicationDidBecomeActiveNotification", "NSApplicationDidResignActiveNotification",
                 "NSApplicationDidHideNotification", "NSApplicationDidUnhideNotification",
                 "NSWindowDidMiniaturizeNotification", "NSWindowDidDeminiaturizeNotification"] {
      center.addObserver(forName: NSNotification.Name(name), object: nil, queue: nil) { _ in
        MainActor.assumeIsolated { _AppHost.shared.updatePhases() }
      }
    }
    launch()
    receiveExternalEvents()
    nsapp.run()
  }

  /// Evaluates the App's body: its scenes, their commands and extras.
  private var evaluate: () -> Void = {}
  private var refreshScheduled = false

  private func evaluateScenes() {
    scenes = []
    commands = _ResolvedCommands()
    evaluate()
    _installMainMenu(commands)
    let wanted = scenes.filter { $0.extra != nil && $0.extra!.isInserted?.wrappedValue != false }
    for (key, item) in extras where !wanted.contains(where: { $0.key == key }) {
      item.remove()
      extras[key] = nil
    }
    for e in wanted {
      if let item = extras[e.key] { item.update(e) } else { extras[e.key] = _MenuBarExtraItem(e) }
    }
  }

  /// State the App or a scene reads changed: they are evaluated again,
  /// and the open windows given their new content.
  func scheduleRefresh() {
    if refreshScheduled { return }
    refreshScheduled = true
    Task { @MainActor in
      await Task.yield()
      self.refreshScheduled = false
      self.evaluateScenes()
      for w in self.windows {
        guard let e = self.scenes.first(where: { $0.key == w.entry.key }) else { continue }
        w.entry = e
        if let host = w.host {
          e.configure(host, phase: w.phase, value: w.value)
          e.update(host)
        }
      }
    }
  }

  /// What opens by itself: the scenes set to be presented, or else the
  /// first scene the app declares.
  private func launch() {
    let presented = scenes.filter { $0.isWindow && $0.config.launchBehavior == .presented }
    for e in presented { open(e, value: nil) }
    if presented.isEmpty, let first = scenes.first, first.isWindow, first.config.launchBehavior == .automatic {
      launchWindow = open(first, value: nil)
    }
  }

  func sceneInputs(_ path: String) -> _ViewInputs {
    var environment = EnvironmentValues()
    environment.scenePhase = appPhase
    for change in config.environment { change(&environment) }
    return _ViewInputs(_GraphInputs(environment: environment, context: appContext, path: path))
  }

  /// Walks a scene tree down to its primitive scenes.
  func visit(_ scene: any Scene, path: String) {
    if let primitive = scene as? any _PrimitiveScene {
      primitive._visit(self, path: path)
      return
    }
    _visitBody(scene, path: path)
  }
  private func _visitBody<S: Scene>(_ scene: S, path: String) {
    if S.Body.self == Never.self { return }
    var s = scene
    let path = path + "/\(S.self)"
    _installDynamicProperties(&s, inputs: sceneInputs(path))
    visit(s.body, path: path)
  }

  /// The settings scene modifiers have applied to the scenes being visited.
  var config = _SceneConfig()
  /// Commands from every scene, applied to the main menu once all are in.
  var commands = _ResolvedCommands()

  /// Visits `scene` with the configuration changed by `modify`.
  func withConfig(_ modify: (inout _SceneConfig) -> Void, _ body: () -> Void) {
    let saved = config
    modify(&config)
    body()
    config = saved
  }

  /// The most active phase of any window.
  var appPhase = ScenePhase.background
  func phase(of w: NSWindow) -> ScenePhase {
    if w.isMiniaturized || !w.isVisible || NSApplication.shared.isHidden { return .background }
    return NSApplication.shared.isActive ? .active : .inactive
  }
  func updatePhases() {
    for w in windows {
      let now = phase(of: w.window)
      if now == w.phase { continue }
      w.phase = now
      if let host = w.host {
        w.entry.configure(host, phase: now, value: w.value)
        host._bn_invalidate("scene phase")
      }
    }
    let now = windows.map { $0.phase }.max() ?? .background
    if now != appPhase {
      appPhase = now
      scheduleRefresh()
    }
  }

  func makeWindow(title: String, view: NSView, config: _SceneConfig) -> NSWindow {
    let screen = NSScreen.main?.visibleFrame ?? NSMakeRect(0, 0, 1440, 875)
    var size = config.defaultSize ?? CGSize(width: 900, height: 600)
    let fitting = (view as? _HostingViewBase)?.fittingContentSize
    if config.defaultSize == nil, let f = fitting, f.width > 0, f.height > 0 {
      size = CGSize(width: max(f.width, 300), height: max(f.height, 200))
    }
    // As SwiftUI: a window sized by its content stays between the
    // content's smallest and largest sizes, opening at its default size
    // (or else its ideal one) within them.
    var limits: (CGSize, CGSize)?
    if config.resizability == .contentSize, let host = view as? _HostingViewBase,
       let f = fitting, f.width > 0, f.height > 0 {
      let lo = host._contentSize(ProposedViewSize(width: 0, height: 0))
      let big = host._contentSize(ProposedViewSize(width: 1e6, height: 1e6))
      let hi = CGSize(width: big.width < 1e5 ? max(big.width, lo.width) : .greatestFiniteMagnitude,
                      height: big.height < 1e5 ? max(big.height, lo.height) : .greatestFiniteMagnitude)
      let want = config.defaultSize ?? f
      size = CGSize(width: min(max(want.width, lo.width), hi.width),
                    height: min(max(want.height, lo.height), hi.height))
      limits = (lo, hi)
    }
    if getenv("BITTEN_WINDOW_DEBUG") != nil {
      _dbg("bitten: swiftui window '\(title)' default \(String(describing: config.defaultSize)) resizability \(config.resizability) fitting \(String(describing: fitting)) limits \(String(describing: limits)) -> \(size)")
    }
    var style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable]
    if let (lo, hi) = limits {
      if hi.width > lo.width || hi.height > lo.height { style.insert(.resizable) }
    } else {
      style.insert(.resizable)
    }
    if config.hiddenTitleBar { style.insert(.fullSizeContentView) }
    let w = NSWindow(contentRect: NSMakeRect(0, 0, min(size.width, screen.size.width), min(size.height, screen.size.height)),
                     styleMask: style, backing: .buffered, defer: false)
    w.title = title
    if config.hiddenTitleBar {
      w.titleVisibility = .hidden
      w.titlebarAppearsTransparent = true
    }
    w.contentView = view
    if let f = fitting, config.resizability == .contentMinSize { w.contentMinSize = f }
    if let (lo, hi) = limits {
      w.contentMinSize = lo
      w.contentMaxSize = hi
    }
    w.center()
    return w
  }

  /// Opens a window of `entry`: a window group's a new one, unless one
  /// shows `value` already; a single window's or the settings' only one.
  @discardableResult
  func open(_ entry: _SceneEntry, value: AnyHashable?) -> _SceneWindow {
    if let have = windows.first(where: { $0.entry.key == entry.key && (entry.kind != .group || (value != nil && $0.value.value == value)) }) {
      if have.window.isMiniaturized { have.window.deminiaturize(nil) }
      have.window.makeKeyAndOrderFront(nil)
      return have
    }
    let shown = _WindowValue(value)
    let view = entry.make()
    if let host = view as? _HostingViewBase { entry.configure(host, phase: .active, value: shown) }
    let w = makeWindow(title: entry.title ?? appName, view: view, config: entry.config)
    if let id = entry.id { w.identifier = NSUserInterfaceItemIdentifier(id) }
    let open = _SceneWindow(w, entry: entry, value: shown)
    shown.host = open.host
    windows.append(open)
    w.makeKeyAndOrderFront(nil)
    // A window that closes is let go, as SwiftUI releases the windows it
    // closes (Settings opened again gets a new one).
    let closing = ObjectIdentifier(w)
    var token: NSObjectProtocol?
    token = NotificationCenter.default.addObserver(forName: NSNotification.Name("NSWindowWillCloseNotification"), object: w, queue: nil) { _ in
      MainActor.assumeIsolated {
        let host = _AppHost.shared
        host.windows.removeAll { ObjectIdentifier($0.window) == closing }
        if let t = token { NotificationCenter.default.removeObserver(t) }
        token = nil
        host.updatePhases()
        host.closed(entry)
      }
    }
    DispatchQueue.main.async { MainActor.assumeIsolated { _AppHost.shared.updatePhases() } }
    return open
  }

  /// The window that opened by itself, until the app has launched: an
  /// event the app was launched for goes there, as no other is open.
  var launchWindow: _SceneWindow?

  /// An app whose main scene is a single window quits when that closes,
  /// unless its delegate decides about the last window itself.
  private func closed(_ entry: _SceneEntry) {
    guard entry.kind == .window, scenes.first?.key == entry.key, windows.isEmpty else { return }
    let asks = NSSelectorFromString("applicationShouldTerminateAfterLastWindowClosed:")
    if (NSApplication.shared.delegate as? NSObject)?.responds(to: asks) == true { return }
    DispatchQueue.main.async { NSApplication.shared.terminate(nil) }
  }

  /// `openWindow(id:)`.
  func open(id: String, value: AnyHashable? = nil) {
    guard let e = scenes.first(where: { $0.isWindow && $0.id == id }) else { return }
    open(e, value: value)
  }
  /// `openWindow(value:)`.
  func open<D: Hashable>(value: D) {
    guard let e = scenes.first(where: { $0.valueType == ObjectIdentifier(D.self) }) else { return }
    open(e, value: AnyHashable(value))
  }
  func openSettings() {
    if let e = scenes.first(where: { $0.kind == .settings }) { open(e, value: nil) }
  }
}

/// One of the app's scenes, with the settings its modifiers gave it.
@MainActor
final class _SceneEntry {
  enum Kind { case group, window, settings, extra }
  let kind: Kind
  /// Where the app declares it: the same scene when evaluated again.
  let key: String
  let id: String?
  let title: String?
  let config: _SceneConfig
  /// The type a window group presents.
  let valueType: ObjectIdentifier?
  let make: () -> NSView
  /// Gives a view `make` made the scene's present content.
  let update: (NSView) -> Void
  var extra: _MenuBarExtraContent?

  init<V: View>(_ kind: Kind, key: String, id: String? = nil, title: String?, presents: Any.Type? = nil, config: _SceneConfig,
                content: @escaping () -> V) {
    self.kind = kind
    self.key = key
    self.id = id
    self.title = title
    self.config = config
    valueType = presents.map { ObjectIdentifier($0) }
    make = {
      let view = NSHostingView(rootView: content())
      view._bridging = .all
      return view
    }
    update = { ($0 as? NSHostingView<V>)?.rootView = content() }
  }
  var isWindow: Bool { return kind == .group || kind == .window }

  func configure(_ host: _HostingViewBase, phase: ScenePhase, value: _WindowValue) {
    var environment = EnvironmentValues()
    for change in config.environment { change(&environment) }
    environment.scenePhase = phase
    environment._windowValue = value
    host._environment = environment
  }
}
@MainActor
final class _SceneWindow {
  let window: NSWindow
  var entry: _SceneEntry
  let value: _WindowValue
  var phase = ScenePhase.active
  var host: _HostingViewBase? { return window.contentView as? _HostingViewBase }
  init(_ window: NSWindow, entry: _SceneEntry, value: _WindowValue) {
    self.window = window
    self.entry = entry
    self.value = value
  }
}
/// The value a window of a group presents.
@MainActor
final class _WindowValue {
  weak var host: _HostingViewBase?
  var value: AnyHashable? {
    didSet { if value != oldValue { host?._bn_invalidate("presented value") } }
  }
  init(_ value: AnyHashable?) { self.value = value }
}

/// Re-renders after state changes, once per main-queue turn.
@MainActor
enum _GraphHost {
  static var scheduled = false
  static var hosts: [_WeakHost] = []
  nonisolated static func invalidate() {
    Task { @MainActor in
      if scheduled {
        if _debugTree { _dbg("bitten: invalidate: already scheduled") }
        return
      }
      scheduled = true
      if _debugTree { _dbg("bitten: invalidate: scheduled") }
      await Task.yield()
      if _debugTree { _dbg("bitten: invalidate: running") }
      scheduled = false
      hosts.removeAll { $0.view == nil }
      // Who read what changed is not known: every view is evaluated again.
      for h in hosts {
        h.view?._context.needsFullRebuild = true
        h.view?._bn_invalidate("all hosts")
      }
    }
  }
  /// Observed changes made on the main thread that have not reached their
  /// hosts yet. Each rebuild in a layout pass applies them first, so all of
  /// a turn's changes are in before any tree is built.
  static var pending: [(host: _WeakHost, builds: Int)] = []

  /// Applies the pending observed changes now.
  static func flushPending() {
    guard !pending.isEmpty else { return }
    let list = pending
    pending.removeAll()
    for p in list {
      guard let v = p.host.view, v._root != nil, v._context.treeBuilds == p.builds else { continue }
      v._bn_invalidate("observed change (before a rebuild)")
    }
  }

  /// Actions a placement started (geometry and preference changes): run
  /// once the placement is over, by the host that laid out (before it
  /// draws), or on the next main-queue turn if no host does.
  static var placementActions: [() -> Void] = []
  nonisolated static func afterPlacement(_ action: @escaping () -> Void) {
    guard Thread.isMainThread else {
      DispatchQueue.main.async { action() }
      return
    }
    MainActor.assumeIsolated {
      placementActions.append(action)
      if placementActions.count == 1 { DispatchQueue.main.async { runPlacementActions() } }
    }
  }
  static func runPlacementActions() {
    while !placementActions.isEmpty {
      let list = placementActions
      placementActions.removeAll()
      for a in list { a() }
    }
  }

  /// Takes the pending changes made to `view`'s current tree; whether
  /// there were any.
  static func takePending(_ view: _HostingViewBase) -> Bool {
    let builds = view._context.treeBuilds
    var found = false
    pending.removeAll { p in
      guard p.host.view === view else { return false }
      if p.builds == builds { found = true }
      return true
    }
    return found
  }

  /// One host's rebuild, once per main-queue turn, for a change made while
  /// its kept-tree build count was `builds`; none if a build has begun since.
  nonisolated static func invalidate(_ host: _WeakHost, since builds: Int) {
    if Thread.isMainThread { MainActor.assumeIsolated { pending.append((host, builds)) } }
    Task { @MainActor in
      guard let v = host.view, !v._invalidateScheduled else { return }
      if v._context.treeBuilds != builds {
        if _debugRebuild { _dbg("bitten: invalidate skipped: rebuilt since the change") }
        return
      }
      v._invalidateScheduled = true
      await Task.yield()
      v._invalidateScheduled = false
      if v._context.treeBuilds != builds { return }
      v._bn_invalidate("observed change")
    }
  }
}
/// A context held weakly by a sendable closure.
final class _WeakContext: @unchecked Sendable {
  weak var context: _RenderContext?
  init(_ c: _RenderContext) { context = c }
}
final class _WeakHost {
  weak var view: _HostingViewBase?
  init(_ v: _HostingViewBase) { view = v }
}

/// `area` grown to take in `r` (itself grown by `margin`).
func _bn_addArea(_ area: inout CGRect?, _ r: CGRect, margin: CGFloat) {
  let grown = CGRect(_x: r._minX - margin, y: r._minY - margin, width: r._width + 2 * margin, height: r._height + 2 * margin)
  guard let a = area else {
    area = grown
    return
  }
  let x0 = min(a._minX, grown._minX), y0 = min(a._minY, grown._minY)
  let x1 = max(a._maxX, grown._maxX), y1 = max(a._maxY, grown._maxY)
  area = CGRect(_x: x0, y: y0, width: x1 - x0, height: y1 - y0)
}

/// Adds to `area` where `node`'s tree draws by itself (AppKit views in it
/// draw themselves), with a margin for what draws just outside a frame.
/// False when that can't be told (transforms and effects move or spread
/// what they draw).
@MainActor
func _bn_drawnArea(_ node: _ViewNode, _ area: inout CGRect?) -> Bool {
  if node is _PlatformViewNode { return true }
  if let t = node as? _TransformNode {
    // What its content draws, moved as it is drawn: about the frame's origin.
    var inner: CGRect? = nil
    for c in t.children where !_bn_drawnArea(c, &inner) { return false }
    guard let a = inner else { return true }
    let m = t.transform(t.frame.size), o = t.frame
    var x0 = CGFloat.infinity, y0 = CGFloat.infinity, x1 = -CGFloat.infinity, y1 = -CGFloat.infinity
    for (px, py) in [(a._minX, a._minY), (a._maxX, a._minY), (a._minX, a._maxY), (a._maxX, a._maxY)] {
      let lx = px - o._minX, ly = py - o._minY
      let x = m.a * lx + m.c * ly + m.tx + o._minX, y = m.b * lx + m.d * ly + m.ty + o._minY
      x0 = min(x0, x); y0 = min(y0, y); x1 = max(x1, x); y1 = max(y1, y)
    }
    _bn_addArea(&area, CGRect(_x: x0, y: y0, width: x1 - x0, height: y1 - y0), margin: 0)
    return true
  }
  if let e = node as? _DrawEffectNode {
    // An effect (opacity, clip, shadow, blur) draws its content, spread
    // by its own expansion margin (shadow radius/offset or blur radius).
    var inner: CGRect? = nil
    for c in e.children where !_bn_drawnArea(c, &inner) { return false }
    if let a = inner { _bn_addArea(&area, a, margin: e.margin) }
    return true
  }
  let drawsOwnFrame = node.children.isEmpty || node is _ScrollNode || node is _ButtonNode || node is _TextFieldNode ||
    node is _SliderNode || node is _ProgressNode || node is _DividerNode || node is _ImageNode || node is _ToggleMarkNode
  if drawsOwnFrame {
    let f = node.frame
    if f.size.width > 0 && f.size.height > 0 { _bn_addArea(&area, f, margin: 12) }
    if node is _ScrollNode { return true }   // its content is clipped to it
  }
  for c in node.children where !_bn_drawnArea(c, &area) { return false }
  return true
}

/// Whether `event` is `shortcut`'s key with its modifiers.
func _matches(_ shortcut: KeyboardShortcut, _ event: NSEvent) -> Bool {
  var want: NSEvent.ModifierFlags = []
  if shortcut.modifiers.contains(.command) { want.insert(.command) }
  if shortcut.modifiers.contains(.shift) { want.insert(.shift) }
  if shortcut.modifiers.contains(.option) { want.insert(.option) }
  if shortcut.modifiers.contains(.control) { want.insert(.control) }
  let have = event.modifierFlags.intersection([.command, .shift, .option, .control])
  let key = String(shortcut.key.character)
  let typed = event.charactersIgnoringModifiers ?? ""
  if key == "\r" && (typed == "\r" || typed == "\u{3}") { return have == want }   // Return or Enter
  if key.lowercased() != typed.lowercased() { return false }
  // An uppercase key implies shift, as in menus.
  if key != key.lowercased() { want.insert(.shift) }
  return have == want
}

/// The enabled button in `node`'s subtree whose keyboard shortcut is
/// `event`'s key (the frontmost, when more than one has it).
func _shortcutButton(_ node: _ViewNode, _ event: NSEvent) -> _ButtonNode? {
  for c in node.children.reversed() {
    if let b = _shortcutButton(c, event) { return b }
  }
  if let b = node as? _ButtonNode, b.environment.isEnabled, let shortcut = b.environment._keyboardShortcut,
     _matches(shortcut, event) {
    return b
  }
  return nil
}

/// The button of the alert in front that Escape (the one that cancels) or
/// Return (the first that neither cancels nor destroys) presses.
func _dialogButton(_ root: _ViewNode, _ event: NSEvent) -> _ButtonNode? {
  var buttons: [_ButtonNode] = []
  func collect(_ n: _ViewNode) {
    if let b = n as? _ButtonNode, b.environment.isEnabled, b.environment._afterButtonTap != nil { buttons.append(b) }
    for c in n.children { collect(c) }
  }
  if _matches(.cancelAction, event) {
    collect(root)
    return buttons.last { $0.role == .cancel }
  }
  if _matches(.defaultAction, event) {
    collect(root)
    return buttons.first { $0.role == nil }
  }
  return nil
}

/// What every NSHostingView does, whatever its root view's type.
@MainActor @preconcurrency
open class _HostingViewBase: NSView {
  let _context = _RenderContext()
  var _root: _ViewNode?
  var _environment = EnvironmentValues()
  var _pressed: _ViewNode?
  var _placedIn = CGSize(width: -1, height: -1)
  /// A rebuild of this host alone is waiting for the main queue.
  var _invalidateScheduled = false
  /// Set while the host asks for its own repaint.
  var _bn_ownRepaint = false
  /// Repaints the host's content now that something it draws changed
  /// without a rebuild (a text selection): a plain needsDisplay is let go
  /// while the tree is placed at this size.
  func _bn_requestRepaint() { _bn_repaintWhole() }
  /// Repaints all of the host (its tree changed in ways it can't bound).
  func _bn_repaintWhole() {
    _bn_ownRepaint = true
    needsDisplay = true
    _bn_ownRepaint = false
  }
  /// On macOS a hosting view's own layer is empty and its SwiftUI content
  /// draws itself when it changes, so a program marking the view as needing
  /// display redraws nothing. Here the view draws the tree: when the tree is
  /// built and placed at this size, drawing it again would show the same
  /// pixels, so such a request is let go.
  override open var needsDisplay: Bool {
    get { return super.needsDisplay }
    set {
      if newValue, !_bn_ownRepaint, window != nil, _root != nil, !_rebuildRepaint, _placedIn == bounds.size { return }
      super.needsDisplay = newValue
    }
  }

  override public init(frame: NSRect) {
    super.init(frame: frame)
    // A change to what this host's graph keeps or watches rebuilds this
    // host only (it updates any it hosts itself).
    let me = _WeakHost(self)
    // The build count when the change came: a tree built after it already
    // shows it, and isn't thrown away for it.
    // (Weakly: timers and subscriptions holding this can outlive the
    // context for a moment as it goes.)
    _context.scheduleRebuild = { [weak ctx = _context] in
      guard let ctx = ctx else { return }
      _GraphHost.invalidate(me, since: ctx.treeBuilds)
    }
    _context.hostView = self
    _GraphHost.hosts.removeAll { $0.view == nil }
    _GraphHost.hosts.append(_WeakHost(self))
  }
  /// What the tree watched and kept goes with the view.
  deinit { _context.teardown() }

  /// A button's `keyboardShortcut` (⌘-keys, Return for `.defaultAction`,
  /// Escape for `.cancelAction`) performs it, as SwiftUI does.
  override open func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let root = _root, let button = _shortcutButton(root, event) ?? _dialogButton(root, event) {
      button.tap()
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  func _makeRoot() -> _ViewNode { fatalError("abstract") }

  /// An invalidation that arrived while the tree was being placed: the
  /// tree is dropped once placing is done, not under the nodes running.
  var _invalidatedWhilePlacing = false

  /// The colour scheme the view's appearance gives its content, as
  /// SwiftUI's hosting views do (a view's own .colorScheme still wins).
  var _appearanceScheme: ColorScheme {
    return String(describing: effectiveAppearance.name).contains("Dark") ? .dark : .light
  }
  override open func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    if _environment.colorScheme != _appearanceScheme { _bn_invalidate("appearance") }
  }

  func _bn_invalidate(_ why: StaticString = "") {
    if _debugRebuild { _dbg("bitten: invalidate \(why) host \(UInt(bitPattern: ObjectIdentifier(self).hashValue)) root \(_root != nil)") }
    if _placing {
      _invalidatedWhilePlacing = true
      return
    }
    // A rebuild already pending covers this one too.
    if _root == nil && _rebuildRepaint { return }
    let old = _root
    _root = nil
    // In a window, a rebuilt tree repaints where the old tree drew and where
    // the new one does (AppKit views in it repaint themselves as they move);
    // the new one is built when the window lays out before drawing.
    var area: CGRect? = nil
    if let w = window, let o = old, _bn_drawnArea(o, &area) {
      _rebuildRepaint = true
      needsLayout = true
      w._bn_invalidateRect(area.map { convert($0, to: nil) } ?? NSZeroRect)
      return
    }
    if getenv("BITTEN_DISPLAY_DEBUG") != nil {
      _dbg("bitten: swiftui host repaints whole: window \(window != nil) old tree \(old != nil) \(type(of: self))".prefix(200).description)
    }
    _bn_repaintWhole()
  }
  /// Set when a rebuild is to repaint only where the trees draw.
  var _rebuildRepaint = false
  /// Shown again: a rebuild put off while hidden happens now.
  override open func viewDidUnhide() {
    super.viewDidUnhide()
    if _rebuildRepaint { needsLayout = true }
    if _root == nil { _bn_repaintWhole() }
  }
  override open func layout() {
    super.layout()
    guard _rebuildRepaint else { return }
    // Hidden (a page kept for later, say): rebuilt when shown, not on
    // every change to what it watches.
    if isHiddenOrHasHiddenAncestor { return }
    // An enclosing host that is to be rebuilt may give this one a new root
    // view (a page in a split view): it goes first, and this host is built
    // once after it, on the next pass.
    _GraphHost.flushPending()
    if let outer = _bn_outerHostAwaitingRebuild() {
      if _debugRebuild { _dbg("bitten: rebuild deferred host \(UInt(bitPattern: ObjectIdentifier(self).hashValue)) for outer host \(UInt(bitPattern: ObjectIdentifier(outer).hashValue))") }
      outer.needsLayout = true
      DispatchQueue.main.async { [weak self] in self?.needsLayout = true }
      return
    }
    _rebuildRepaint = false
    let r = _layout()
    var area: CGRect? = nil
    if let w = window, _bn_drawnArea(r, &area) {
      if let a = area { w._bn_invalidateRect(convert(a, to: nil)) }
    } else {
      _bn_repaintWhole()
    }
  }

  /// The nearest enclosing hosting view whose tree is to be rebuilt in a
  /// layout pass, if any.
  func _bn_outerHostAwaitingRebuild() -> _HostingViewBase? {
    var v = superview
    while let s = v {
      if let h = s as? _HostingViewBase, h._root == nil, h._rebuildRepaint, h.window != nil, !h.isHiddenOrHasHiddenAncestor {
        return h
      }
      v = s.superview
    }
    return nil
  }

  /// The tree, built (and laid out in the bounds) on demand.
  /// Set while the tree is being placed: AppKit views placed in it can
  /// lay themselves out and ask for this host's tree again, which must not
  /// rebuild or re-place the tree being placed.
  var _placing = false

  func _layout() -> _ViewNode {
    var built = (_root == nil || _rootUnplaced) && !_placing
    // A change made to this tree since it was built (a click setting
    // state) is shown in the frame about to be drawn, not one frame later.
    // (Through the usual invalidation, so the window repaints it too: this
    // may run outside drawing, for hit testing or a tool tip.)
    if !built && !_placing && _GraphHost.takePending(self) {
      _bn_invalidate("pending change")
      built = _root == nil
    }
    var r = _layoutOnce()
    guard built else { return r }
    // State a new tree's placement changed (sizes it measured and stored)
    // is applied now, before it is drawn, as SwiftUI updates until its
    // graph settles before a frame: not one stale frame first.
    for _ in 0..<3 {
      _GraphHost.runPlacementActions()
      guard _GraphHost.takePending(self) else { break }
      if _debugRebuild { _dbg("bitten: rebuild again before drawing host \(UInt(bitPattern: ObjectIdentifier(self).hashValue))") }
      _root = nil
      r = _layoutOnce()
    }
    return r
  }

  /// The tree was built but not placed yet (built to be measured): its
  /// first placement finishes the build (state and places it left go).
  var _rootUnplaced = false
  /// The ideal size last given to what lays this view out.
  var _reportedIdeal: NSSize?

  /// The tree, built if there is none (not placed). The graph's places
  /// keep what did not change, so a rebuild re-evaluates only the views
  /// whose inputs or dependencies did.
  func _ensureRoot() -> _ViewNode {
    if let r = _root { return r }
    _context.treeBuilds += 1
    _context.beginTouching()
    let r: _ViewNode
    if _debugRebuild {
      let t0 = DispatchTime.now().uptimeNanoseconds
      r = _makeRoot()
      let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
      _dbg("bitten: rebuild \(type(of: self)) host \(UInt(bitPattern: ObjectIdentifier(self).hashValue)) \(ms) ms")
    } else {
      r = _makeRoot()
    }
    _root = r
    _rootUnplaced = true
    return r
  }

  func _layoutOnce() -> _ViewNode {
    if let r = _root, _placing || (!_rootUnplaced && _placedIn.width == bounds.size.width && _placedIn.height == bounds.size.height) {
      return r
    }
    _measureGeneration &+= 1
    let r = _ensureRoot()
    let building = _rootUnplaced
    _rootUnplaced = false
    _placing = true
    defer {
      _placing = false
      if _invalidatedWhilePlacing {
        _invalidatedWhilePlacing = false
        // Rebuild on the next pass; this one returns the tree it placed.
        DispatchQueue.main.async { [weak self] in self?._bn_invalidate("changed while placing") }
      }
    }
    // The root takes the size it wants of the bounds, centred in them.
    let want = r.measure(ProposedViewSize(bounds.size))
    let size = CGSize(width: min(want.width, bounds.size.width), height: min(want.height, bounds.size.height))
    let origin = CGPoint(x: ((bounds.size.width - size.width) / 2).rounded(.down),
                         y: ((bounds.size.height - size.height) / 2).rounded(.down))
    // Content built while laying out (geometry readers) is watched as well.
    let ctx = _context
    let generation = ctx.generation
    let tPlace = _debugRebuild ? DispatchTime.now().uptimeNanoseconds : 0
    defer {
      if _debugRebuild {
        let ms = Double(DispatchTime.now().uptimeNanoseconds - tPlace) / 1e6
        _dbg("bitten: place \(type(of: self)) host \(UInt(bitPattern: ObjectIdentifier(self).hashValue)) \(ms) ms")
      }
    }
    ctx.beginPlacement()
    let weakContext = _WeakContext(ctx)
    let (_, token) = _bitten_withObservationTracking({ r.place(in: CGRect(origin: origin, size: size)) },
                                                     onChange: {
                                                       if let ctx = weakContext.context, generation == ctx.generation {
                                                         if _debugRebuild { _dbg("bitten: observed change in a placement") }
                                                         ctx.invalidate()
                                                       }
                                                     })
    if !ctx.scrollRequests.isEmpty && ctx.applyScrolls(r) {
      _measureGeneration &+= 1
      r.place(in: CGRect(origin: origin, size: size))
    }
    ctx.endPlacement()
    if let t = token { ctx.placementTrackings.append(t) }
    if building {
      // The build is complete once placed: state, and places, of views
      // it no longer has go.
      ctx.finishBuild()
      ctx.pruneUntouched()
      ctx.sweepPlaces()
      if _reportedIdeal != nil { DispatchQueue.main.async { [weak self] in self?._checkIdealSize() } }
      // A rebuild made outside a layout pass (to draw or hit-test) repaints
      // where the new tree draws, as the layout pass would have.
      if _rebuildRepaint {
        _rebuildRepaint = false
        var area: CGRect? = nil
        if let w = window, _bn_drawnArea(r, &area) {
          if let a = area { w._bn_invalidateRect(convert(a, to: nil)) }
        } else {
          _bn_repaintWhole()
        }
      }
    } else {
      // A resize placement (e.g. GeometryReader swapping content) may have
      // registered new appear actions without a full rebuild.
      ctx.flushPendingAppear()
    }
    _placedIn = bounds.size
    if _debugTree { _dbg("bitten: swiftui tree in \(bounds.size) host \(UInt(bitPattern: ObjectIdentifier(self).hashValue)) hidden \(isHiddenOrHasHiddenAncestor) window \(window != nil)"); r._dumpTree() }
    _orderPlatformViews(r)
    if building {
      _registerDrops(r)
      _bridgeTitles(r)
      _bridgeToolbar(r)
    }
    return r
  }

  /// Stacks the representables' AppKit views the way SwiftUI draws them
  /// (a background's below the content, an overlay's above), whatever
  /// order layout added them in.
  func _orderPlatformViews(_ root: _ViewNode) {
    var order: [NSView] = []
    root.collectPlatformViews(&order)
    if order.count < 2 { return }
    // Nothing to do when no view's subviews changed and the tree wants the
    // order it wanted when this was last checked (reading `subviews` copies
    // the whole array).
    let generation = _bn_subviews_generation()
    let ids = order.map { ObjectIdentifier($0) }
    if generation == _orderedAtGeneration && ids == _orderedIDs { return }
    defer {
      _orderedAtGeneration = _bn_subviews_generation()
      _orderedIDs = ids
    }
    let current = subviews
    let inTree = Set(order.map { ObjectIdentifier($0) })
    let placed = current.filter { inTree.contains(ObjectIdentifier($0)) }
    let isPlaced = Set(placed.map { ObjectIdentifier($0) })
    let wanted = order.filter { isPlaced.contains(ObjectIdentifier($0)) }
    if placed.count < 2 || zip(placed, wanted).allSatisfy({ $0 === $1 }) { return }
    var next = wanted.makeIterator()
    subviews = current.map { v in isPlaced.contains(ObjectIdentifier(v)) ? next.next()! : v }
  }

  var _orderedAtGeneration: UInt = .max
  var _orderedIDs: [ObjectIdentifier] = []

  override open var isFlipped: Bool { return true }
  @objc func _bn_drawsOwnSubviews() -> Bool { return true }

  /// Hit testing in SwiftUI's z-order: an AppKit view of a representable
  /// gets the click only where nothing SwiftUI draws above it takes it
  /// (a representable used as a background stays behind the buttons).
  /// The tool tip (`.help`) of the content at `point`, for AppKit's tool tips.
  @objc(_bn_toolTipAtPoint:) func _bn_toolTip(at point: NSPoint) -> NSString? {
    return _helpText(_layout(), at: CGPoint(x: point.x, y: point.y)) as NSString?
  }
  /// A right click on SwiftUI content with a context menu shows it.
  override open func menu(for event: NSEvent) -> NSMenu? {
    let p = convert(event.locationInWindow, from: nil)
    if let entries = _contextMenuEntries(_layout(), at: CGPoint(x: p.x, y: p.y)) {
      let items = entries()
      if !items.isEmpty { return _bn_contextMenu(items) }
    }
    return super.menu(for: event)
  }
  override open func hitTest(_ point: NSPoint) -> NSView? {
    if isHidden { return nil }
    let p = convert(point, from: superview)
    guard NSPointInRect(p, bounds) else { return nil }
    let node = _layout().hit(CGPoint(x: p.x, y: p.y))
    if getenv("BITTEN_HIT_DEBUG") != nil { _dbg("bitten: hitTest at \(p) -> \(node.map { "\(type(of: $0))" } ?? "nil")") }
    if let platform = node as? _PlatformViewNode { return platform.view.hitTest(p) }
    if node != nil { return self }
    // Nothing of SwiftUI's here: AppKit views the program added itself.
    // Views SwiftUI placed (representables) get clicks only through its own
    // hit testing above, so one under allowsHitTesting(false) gets none.
    let placed = _context.livePlatformViews
    for v in subviews.reversed() where !v.isHidden && !placed.contains(ObjectIdentifier(v)) {
      if let hit = v.hitTest(p) { return hit }
    }
    return self
  }

  override open func draw(_ dirtyRect: NSRect) {
    guard let cg = NSGraphicsContext.current?.cgContext else { return }
    let root = _layout()
    let tDraw = _debugRebuild ? DispatchTime.now().uptimeNanoseconds : 0
    defer {
      if _debugRebuild {
        let ms = Double(DispatchTime.now().uptimeNanoseconds - tDraw) / 1e6
        _dbg("bitten: draw \(type(of: self)) host \(UInt(bitPattern: ObjectIdentifier(self).hashValue)) \(ms) ms")
      }
    }
    // On macOS a hosting view draws into its own layer: blend modes in its
    // tree (a destinationOut cut-out in a dimming overlay) mix with its own
    // drawing only, never with the window under it.
    // (A host inside another's scroll view draws in its own coordinates.)
    _bn_withoutCulling {
      if _LayerEffectNode._blends(root) {
        CGContextBeginTransparencyLayer(cg, nil)
        root.draw(cg)
        CGContextEndTransparencyLayer(cg)
      } else {
        root.draw(cg)
      }
    }
  }

  // MARK: hover
  /// The hover regions the pointer is in, by path.
  var _hovered = Set<String>()
  override open func updateTrackingAreas() {
    super.updateTrackingAreas()
    for a in trackingAreas where a.owner === self { removeTrackingArea(a) }
    addTrackingArea(NSTrackingArea(rect: NSMakeRect(0, 0, 0, 0), options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways,
                                                          .inVisibleRect], owner: self, userInfo: nil))
  }
  func _hover(at point: CGPoint?) {
    var now: [(String, _HoverNode, CGPoint)] = []
    if let p = point { _layout().collectHover(p, path: "", into: &now) }
    let paths = Set(now.map { $0.0 })
    // Regions left are known by path only: find them in the current tree.
    let left = _hovered.subtracting(paths)
    if !left.isEmpty {
      var byPath: [String: _HoverNode] = [:]
      _collectAllHover(_layout(), path: "", into: &byPath)
      for path in left { byPath[path]?.hover(nil, entering: false) }
    }
    for (path, node, localPoint) in now { node.hover(localPoint, entering: !_hovered.contains(path)) }
    _hovered = paths
  }
  private func _collectAllHover(_ node: _ViewNode, path: String, into: inout [String: _HoverNode]) {
    if let h = node as? _HoverNode { into[path] = h }
    for (i, c) in node.children.enumerated() { _collectAllHover(c, path: path + "/\(i)", into: &into) }
  }
  override open func mouseMoved(with event: NSEvent) { _hover(at: convert(event.locationInWindow, from: nil)) }
  override open func mouseEntered(with event: NSEvent) { _hover(at: convert(event.locationInWindow, from: nil)) }
  override open func mouseExited(with event: NSEvent) { _hover(at: nil) }

  var _pressedPath: [Int]?
  private func _path(of node: _ViewNode, in root: _ViewNode) -> [Int]? {
    if node === root { return [] }
    for (i, c) in root.children.enumerated() {
      if let p = _path(of: node, in: c) { return [i] + p }
    }
    return nil
  }
  var _pressPoint = CGPoint(x: 0, y: 0)
  var _pressStart = CGPoint(x: 0, y: 0)
  /// The gestures and the control the press may be for.
  var _arbiter: _GestureArbiter?
  /// A list's row being dragged to another place.
  var _movedRow: _ListRowNode?
  /// Whether this press has been looked at for something to drag.
  var _dragTried = false
  let _drops = _DropState()
  override open func mouseDown(with event: NSEvent) {
    _Click.modifiers = event.modifierFlags
    let p = convert(event.locationInWindow, from: nil)
    _pressPoint = p
    _dragTried = false
    let root = _layout()
    _pressed = root.hit(p)
    _pressedPath = _pressed.flatMap { _path(of: $0, in: root) }
    if getenv("BITTEN_EVENT_DEBUG") != nil {
      _dbg("bitten: swiftui press at \(p) on \(_pressed.map { String(describing: type(of: $0)) } ?? "nothing")")
    }
    _press(event, at: p, control: _pressed)
  }
  override open func mouseDragged(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    guard let arbiter = _arbiter else { return }
    _send(event, .moved, p)
    if arbiter.hasActive {
      _bn_repaintWhole()
    } else if !arbiter.followsDrags && !_dragTried && Swift.abs(p.x - _pressPoint.x) + Swift.abs(p.y - _pressPoint.y) >= 3 {
      // Nothing under the press follows the pointer itself: it may be draggable.
      _dragTried = true
      if _beginDrag(at: _pressPoint, event: event) {
        arbiter.cancel()
        _arbiter = nil
      } else if let row = _movableRow(_layout(), at: _pressPoint) {
        arbiter.cancel()
        row.isMoving = true
        _movedRow = row
        _arbiter = _GestureArbiter([], control: _ControlRecognizer(row, self))
        _send(event, .moved, p)
        _bn_repaintWhole()
      }
    }
  }
  private func _movableRow(_ node: _ViewNode, at p: CGPoint) -> _ListRowNode? {
    guard node.frame._contains(p) else { return nil }
    for c in node.children.reversed() { if let r = _movableRow(c, at: p) { return r } }
    return (node as? _ListRowNode).flatMap { $0.canMove ? $0 : nil }
  }
  override open func mouseUp(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    _Click.modifiers = event.modifierFlags
    _Click.count = event.clickCount
    let wasActive = _arbiter?.hasActive == true
    _send(event, .up, p)
    _movedRow?.isMoving = false
    _movedRow = nil
    if wasActive { _bn_repaintWhole() }
    _pressed = nil
    _pressedPath = nil
  }
  /// A click on the control the press began on, unless it ended elsewhere.
  func _tap(_ pressed: _ViewNode, at p: CGPoint) {
    // The tree may have been rebuilt since the press: the same control
    // is the node at the same place in the new tree.
    let root = _layout()
    if let hit = root.hit(p), hit === pressed || (_pressedPath != nil && _path(of: hit, in: root) == _pressedPath) {
      hit.press(at: p)
      hit.tap()
      hit.released()
    }
  }
  // MARK: drops (DragDrop.swift)
  override open func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { return _dropMoved(sender) }
  override open func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { return _dropMoved(sender) }
  override open func draggingExited(_ sender: NSDraggingInfo?) { _dropLeft() }
  override open func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { return _drops.over != nil }
  override open func performDragOperation(_ sender: NSDraggingInfo) -> Bool { return _dropDone(sender) }
  override open func scrollWheel(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    if _layout().scroll(at: p, dx: event.scrollingDeltaX, dy: event.scrollingDeltaY) { _bn_scrolled() }
  }
  /// Scrolling moves content without rebuilding it.
  func _bn_scrolled() {
    _placedIn = CGSize(width: -1, height: -1)
    _bn_repaintWhole()
  }
  /// Which of its content's titles and toolbars the window shows.
  /// (All of it unless said otherwise when it is a window's content view.)
  var _bridging: NSHostingSceneBridgingOptions {
    get { return _givenBridging ?? (window.map { $0.contentView === self } == true ? .all : []) }
    set { _givenBridging = newValue }
  }
  var _givenBridging: NSHostingSceneBridgingOptions?
  var _toolbarBridge: _ToolbarBridge?
  /// The window's title before the content gave it one.
  var _ownTitle: String?
  var _bridgedSubtitle = false
  override open func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard let r = _root else { return }
    // Toolbar content goes elsewhere now, or its search field does.
    if _context.bridgesToolbars != _bridging.contains(.toolbars) { return _bn_invalidate("toolbars") }
    _bridgeTitles(r)
    _bridgeToolbar(r)
  }
  /// The View menu's and programs' action for a split view's sidebar; not
  /// this view's when it has none.
  @objc func toggleSidebar(_ sender: Any?) { _sidebar(_layout())?.toggle() }
  override open func responds(to selector: Selector!) -> Bool {
    if selector == NSSelectorFromString("toggleSidebar:") { return _root.flatMap { _sidebar($0) } != nil }
    if selector == NSSelectorFromString("delete:") { return _root.flatMap { _deletion($0) } != nil }
    return super.responds(to: selector)
  }
  override open var acceptsFirstResponder: Bool { return true }
  override open func keyDown(with event: NSEvent) {
    _KeyboardFocus.modifiers = event.modifierFlags
    if _layout().keyPress(KeyPress(event), focused: _KeyboardFocus.field) {
      _bn_repaintWhole()
      return
    }
    if _layout().key(event.characters ?? "", keyCode: event.keyCode) {
      _bn_repaintWhole()
      return
    }
    // Not the tree's: on along the responder chain (to the window, which
    // offers it as a key equivalent: Escape to a .cancelAction button).
    super.keyDown(with: event)
  }
  override open func keyUp(with event: NSEvent) {
    if !_layout().keyPress(KeyPress(event), focused: _KeyboardFocus.field) { super.keyUp(with: event) }
  }

  // The Edit menu's commands, for a text field being edited in the tree.
  private func _focusedField() -> _TextFieldNode? {
    guard let f = _KeyboardFocus.field else { return nil }
    func find(_ n: _ViewNode) -> _TextFieldNode? {
      if let t = n as? _TextFieldNode, t.state === f { return t }
      for c in n.children { if let t = find(c) { return t } }
      return nil
    }
    return find(_layout())
  }
  @objc open func copy(_ sender: Any?) {
    if let f = _focusedField() {
      _TextFieldNode.copyToPasteboard(f.selectedText())
    } else if let t = _TextSelection.text {
      // selectable text (textSelection(.enabled))
      _TextFieldNode.copyToPasteboard(t)
    }
  }
  @objc open func cut(_ sender: Any?) {
    guard let f = _focusedField() else { return }
    _TextFieldNode.copyToPasteboard(f.selectedText())
    f.replaceSelection(with: "")
    _bn_repaintWhole()
  }
  @objc open func paste(_ sender: Any?) {
    guard let f = _focusedField(), let s = _TextFieldNode.pasteboardString() else { return }
    f.replaceSelection(with: s)
    _bn_repaintWhole()
  }
  /// The text field being edited gives up the keyboard: something else was
  /// clicked that takes it.
  func _endTextFocus() {
    guard _KeyboardFocus.field != nil else { return }
    _focusedField()?.focus?.set(false)
    _KeyboardFocus.field = nil
    _KeyboardFocus.current = nil
  }
  /// The list that has the keyboard: the one clicked last, or the first with
  /// a selection.
  private func _focusedList(_ node: _ViewNode) -> _ListNode? {
    if let l = node as? _ListNode, l.state.selection != nil, _context.focusedList == nil || _context.focusedList === l.state { return l }
    for c in node.children { if let l = _focusedList(c) { return l } }
    return nil
  }
  /// What the Edit menu's Delete does: an onDeleteCommand, or the deletion
  /// of a list's selected rows.
  private func _deletion(_ root: _ViewNode) -> (() -> Void)? {
    if _KeyboardFocus.field != nil { return nil }
    func command(_ n: _ViewNode) -> _DeleteCommandNode? {
      for c in n.children { if let d = command(c) { return d } }
      return (n as? _DeleteCommandNode).flatMap { $0.environment.isEnabled ? $0 : nil }
    }
    if let d = command(root) { return d.action }
    guard let deletions = _focusedList(root)?.deletions(), !deletions.isEmpty else { return nil }
    return { for d in deletions { d.action(d.elements) } }
  }
  @objc open func delete(_ sender: Any?) { _deletion(_layout())?() }
  @objc open func selectAll(_ sender: Any?) {
    guard let f = _focusedField() else {
      if let l = _focusedList(_layout()), l.canSelectAll { l.selectAll() }
      return
    }
    f.selectAll()
    _bn_repaintWhole()
  }

  /// The size the content wants when nothing is proposed.
  public var fittingContentSize: NSSize { return _contentSize(.unspecified) }
  /// The content's size for `proposal` (its ideal size for none).
  /// (The host's own tree, built once if it has none: a sizing build of
  /// its own would run the views' side effects again on the live state.)
  func _contentSize(_ proposal: ProposedViewSize) -> CGSize {
    _measureGeneration &+= 1
    return _ensureRoot().measure(proposal)
  }
  /// The ideal size, and that it was asked for: what lays the view out by
  /// it hears when it changes.
  final func _reportIdealSize() -> NSSize {
    if _placing, let s = _reportedIdeal { return s }
    let s = fittingContentSize
    let up = NSSize(width: s.width.rounded(.up), height: s.height.rounded(.up))
    _reportedIdeal = up
    return up
  }
  final func _checkIdealSize() {
    guard let was = _reportedIdeal else { return }
    let now = _reportIdealSize()
    if now.width == was.width && now.height == was.height { return }
    invalidateIntrinsicContentSize()
    superview?.needsLayout = true
  }
}

/// An AppKit view that hosts a SwiftUI view tree.
@MainActor @preconcurrency
open class NSHostingView<Content: View>: _HostingViewBase {
  /// A new root view rebuilds the tree, unless it is the same value as
  /// before (apps often set the same content again when their own state
  /// updates; SwiftUI then re-evaluates nothing).
  public var rootView: Content {
    didSet {
      if _bn_identicalValues(oldValue, rootView) {
        if _debugRebuild { _dbg("bitten: rootView unchanged host \(UInt(bitPattern: ObjectIdentifier(self).hashValue))") }
        return
      }
      _bn_invalidate("rootView")
    }
  }
  /// Which content sizes become the view's intrinsic size and constraints.
  public var sizingOptions: NSHostingSizingOptions = .standardBounds {
    didSet { if sizingOptions != oldValue { invalidateIntrinsicContentSize() } }
  }
  /// The content's ideal size. (A window's content has the window's size,
  /// which changes between the content's limits; it asks for none.)
  open override var intrinsicContentSize: NSSize {
    if !sizingOptions.contains(.intrinsicContentSize) || window?.contentView === self { return super.intrinsicContentSize }
    return _reportIdealSize()
  }
  open override var fittingSize: NSSize {
    return sizingOptions.isEmpty ? super.fittingSize : _reportIdealSize()
  }
  public var safeAreaRegions: SafeAreaRegions = .all
  open var sceneBridgingOptions: NSHostingSceneBridgingOptions {
    get { return _bridging }
    set {
      _bridging = newValue
      _bn_invalidate("scene bridging")
    }
  }
  public required init(rootView: Content) {
    self.rootView = rootView
    super.init(frame: NSMakeRect(0, 0, 100, 100))
  }
  /// For a subclass made from a nib, whose own `init(coder:)` calls this.
  public init?(coder: NSCoder, rootView: Content) {
    self.rootView = rootView
    var frame = NSMakeRect(0, 0, 100, 100)
    if coder.allowsKeyedCoding {
      if let s = coder.decodeObject(forKey: "NSFrame") as? String {
        frame = NSRectFromString(s)
      } else if let s = coder.decodeObject(forKey: "NSFrameSize") as? String {
        frame = NSRect(origin: .zero, size: NSSizeFromString(s))
      }
    }
    super.init(frame: frame)
    if coder.allowsKeyedCoding { _bn_nib_decode_view(self, coder) }
  }
  open override var isFlipped: Bool { return true }
  override func _makeRoot() -> _ViewNode {
    // (Written only when it changes: a write gives the environment new
    // storage, and every view would find its environment changed.)
    let scheme = _appearanceScheme
    if _environment.colorScheme != scheme { _environment.colorScheme = scheme }
    let inputs = _ViewInputs(_GraphInputs(environment: _environment, context: _context, path: ""))
    _context.bridgesToolbars = _bridging.contains(.toolbars)
    _context.beginBuild()
    // Observable reads made while building but outside every view's place
    // (builder closures run by the root's containers) rebuild the tree too;
    // views' own reads are their places' (and re-evaluate those alone).
    let root = _withObservation(inputs) { _makeNode(rootView, inputs: inputs) }
    _context.endBuild()
    return root
  }
}

@MainActor @preconcurrency
open class NSHostingController<Content: View>: NSViewController {
  public var rootView: Content {
    didSet { (viewIfLoaded as? NSHostingView<Content>)?.rootView = rootView }
  }
  public init(rootView: Content) {
    self.rootView = rootView
    super.init(nibName: nil, bundle: nil)
  }
  /// For a subclass made from a nib, whose own `init(coder:)` calls this.
  public init?(coder: NSCoder, rootView: Content) {
    self.rootView = rootView
    super.init(nibName: nil, bundle: nil)
    if coder.allowsKeyedCoding, let title = coder.decodeObject(forKey: "NSTitle") as? String { self.title = title }
  }
  override open func loadView() {
    let v = NSHostingView(rootView: rootView)
    v.sizingOptions = sizingOptions
    v.safeAreaRegions = safeAreaRegions
    if let given = _givenBridging { v.sceneBridgingOptions = given }
    view = v
  }
  public var sizingOptions: NSHostingSizingOptions = .standardBounds {
    didSet { (viewIfLoaded as? NSHostingView<Content>)?.sizingOptions = sizingOptions }
  }
  public var safeAreaRegions: SafeAreaRegions = .all {
    didSet { (viewIfLoaded as? NSHostingView<Content>)?.safeAreaRegions = safeAreaRegions }
  }
  open var sceneBridgingOptions: NSHostingSceneBridgingOptions {
    get { return (viewIfLoaded as? NSHostingView<Content>)?.sceneBridgingOptions ?? _givenBridging ?? [] }
    set {
      _givenBridging = newValue
      (viewIfLoaded as? NSHostingView<Content>)?.sceneBridgingOptions = newValue
    }
  }
  private var _givenBridging: NSHostingSceneBridgingOptions?
  /// The size the content wants within `size`.
  public func sizeThatFits(in size: CGSize) -> CGSize {
    let host = (viewIfLoaded as? NSHostingView<Content>) ?? NSHostingView(rootView: rootView)
    return host._contentSize(ProposedViewSize(width: size.width, height: size.height))
  }
}

/// The sizes of a hosting view's content it turns into constraints.
public struct NSHostingSizingOptions: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let minSize = NSHostingSizingOptions(rawValue: 1 << 0)
  public static let intrinsicContentSize = NSHostingSizingOptions(rawValue: 1 << 1)
  public static let maxSize = NSHostingSizingOptions(rawValue: 1 << 2)
  public static let preferredContentSize = NSHostingSizingOptions(rawValue: 1 << 3)
  public static let standardBounds: NSHostingSizingOptions = [.minSize, .intrinsicContentSize, .maxSize]
}

/// What an archived view keeps besides its frame.
@_silgen_name("bn_nib_decode_view") internal func _bn_nib_decode_view(_ view: NSView, _ coder: NSCoder)
@_silgen_name("bn_subviews_generation") internal func _bn_subviews_generation() -> UInt
