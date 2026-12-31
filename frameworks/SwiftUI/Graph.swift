// The view graph. Apple's View protocol builds views through static
// requirements (`_makeView(view:inputs:)` and friends) whose types —
// _GraphValue, _ViewInputs, _ViewOutputs, ... — are SwiftUI's own. Programs
// only pass them through to SwiftUI's default implementations, so here they
// carry our engine: each view becomes a retained render node (layout and
// drawing into a CGContext), and state lives in storage keyed by the view's
// structural position, which survives the tree being rebuilt.

import CoreGraphics
import Dispatch
import Observation

// MARK: - graph types

public struct _Graph {
  internal init() {}
}

/// A value in the graph: how to read the current view value.
public struct _GraphValue<Value>: Equatable {
  internal let _read: () -> Value
  /// Lends the value to a function without copying it: a container's parts
  /// are reached through the whole, so a deep chain of modifiers is not
  /// copied again at every level.
  internal let _borrow: ((Value) -> Void) -> Void
  internal let _id: Int

  internal init(_ read: @escaping () -> Value, id: Int = 0) {
    _read = read
    _borrow = { f in f(read()) }
    _id = id
  }
  /// A value owned by the graph (kept in a box the readers share).
  internal init(owning value: Value, id: Int = 0) {
    let box = _ValueBox(value)
    _read = { box.value }
    _borrow = { f in f(box.value) }
    _id = id
  }
  /// A part of another graph value, reached through it.
  internal init(borrowing borrow: @escaping ((Value) -> Void) -> Void, id: Int = 0) {
    _borrow = borrow
    _read = {
      var out: Value? = nil
      borrow { out = $0 }
      return out!
    }
    _id = id
  }
  internal var value: Value { return _read() }

  public subscript<Member>(keyPath: KeyPath<Value, Member>) -> _GraphValue<Member> {
    let read = _read
    return _GraphValue<Member>({ read()[keyPath: keyPath] }, id: _id)
  }
  public static func == (a: _GraphValue<Value>, b: _GraphValue<Value>) -> Bool { return a._id == b._id }
}

/// Storage that is only state: dropped when its view leaves the tree.
/// (Storage that tears down what it made, such as AppKit views, timers and
/// sheets, goes through its view's disappearance instead.)
internal protocol _PrunableState: AnyObject {}

internal final class _ValueBox<T> {
  let value: T
  init(_ v: T) { value = v }
}

/// One place in a host's view structure where a view with a body (a
/// program's own view) is evaluated: what its last evaluation read and
/// made, so that a rebuild of the host re-evaluates only the places whose
/// inputs or dependencies changed and reuses the nodes of the others.
internal final class _GraphPlace {
  /// The place's path id (see _PathTable).
  let id: Int
  /// The place whose evaluation built this one, and those this one built.
  weak var parent: _GraphPlace?
  var children: [_GraphPlace] = []
  /// Observation registrations of the body's evaluation, and of building
  /// its content (builder closures that containers and styles run). A
  /// place whose body is kept but whose content is rebuilt renews only the
  /// second; `againTrackings` are those of extra evaluations in one pass.
  var bodyTrackings: [AnyObject] = []
  var buildTrackings: [AnyObject] = []
  var againTrackings: [AnyObject] = []
  /// Storage keys its dynamic properties use, and those the rest of its
  /// evaluation used (outside the places under it); and its appear and
  /// disappear keys. A reused subtree reports them again, so its state is
  /// kept and its views stay appeared.
  var installKeys: Set<String> = []
  var stateKeys: Set<String> = []
  var appearKeys: Set<String> = []
  /// Something this place's evaluation depends on changed (its state, an
  /// observed property it read, its timeline), or something under it did.
  var dirtySelf = false
  var dirtyDescendant = false
  /// The last evaluation: the view's type and value (installed), its
  /// body, the environment it was given and the nodes it made (one, or a
  /// list for a container).
  var viewType: ObjectIdentifier?
  var cachedValue: Any?
  var cachedBody: Any?
  var cachedEnv: EnvironmentValues?
  var cachedNodes: [_ViewNode]?
  var cachedList = false
  /// Environments made by environment modifiers in its content, by path:
  /// an unchanged one is handed on as the same storage. `prevEnvCache` holds
  /// the prior build's entries while rebuilding so unreferenced paths are
  /// dropped when the build finishes.
  var envCache: [Int: EnvironmentValues] = [:]
  var prevEnvCache: [Int: EnvironmentValues] = [:]
  /// The build that last visited it (places a build leaves are dropped),
  /// the pass (build or placement) that last handed out its nodes, and
  /// the pass that linked it to its parent.
  var visitBuild = -1
  var handedOutPass = -1
  var linkedPass = -1
  /// Dropped from its host's graph.
  var removed = false
  init(id: Int) { self.id = id }

  /// Stops watching what it read.
  func cancelTrackings() {
    for t in bodyTrackings { _bitten_cancelObservationTracking(t) }
    for t in buildTrackings { _bitten_cancelObservationTracking(t) }
    for t in againTrackings { _bitten_cancelObservationTracking(t) }
    bodyTrackings = []
    buildTrackings = []
    againTrackings = []
  }
  func forget() {
    cachedValue = nil
    cachedBody = nil
    cachedEnv = nil
    cachedNodes = nil
    envCache = [:]
    prevEnvCache = [:]
  }
}

/// Where state for a view lives, shared by every rebuild of one host.
internal final class _RenderContext {
  var storage: [String: AnyObject] = [:]
  /// Asks the host for a rebuild (set by the host).
  var scheduleRebuild: () -> Void = {}
  /// The view AppKit subviews (representables) are added to.
  weak var hostView: NSView?
  /// Whether the host shows toolbar content in its window's toolbar.
  var bridgesToolbars = false
  /// The scroll view the user scrolled last, which gets the paging keys.
  weak var lastScrolled: _ScrollState?
  /// The list clicked last, which gets the arrow keys.
  weak var focusedList: _ListState?
  /// Views to scroll to when the tree is next placed.
  var scrollRequests: [_ScrollRequest] = []
  /// AppKit subviews placed in the last layout.
  var livePlatformViews: Set<ObjectIdentifier> = []

  /// Appear/disappear: views seen in the build in progress, and the
  /// disappear actions of those seen in the last one.
  private var seen: Set<String> = []
  private var live: [String: (() -> Void)?] = [:]
  private var pendingAppear: [() -> Void] = []
  /// Counts builds. Observation registered outside any place by an earlier
  /// build watches a tree that is gone: a write that fires it while a
  /// newer tree is built (a view's initialiser storing what it was given)
  /// is not a change the new tree missed.
  var generation = 0
  /// Counts the builds of trees the host keeps (sizing builds aside): a
  /// change seen before one began is shown by it.
  var treeBuilds = 0
  /// What the current tree is watching outside any place (Observation);
  /// a new build or the host going away stops it.
  var trackings: [AnyObject] = []
  /// What the last placement watched (its reads, and bodies built while
  /// placing: geometry readers). A tree placed again watches anew, so the
  /// previous placement's registrations go then; kept, they would pile up
  /// in the observed objects' lists with every layout.
  var placementTrackings: [AnyObject] = []
  var placing = false

  // MARK: places

  /// The places of the graph by path id, and those being evaluated (the
  /// innermost last).
  var places: [Int: _GraphPlace] = [:]
  var placeStack: [_GraphPlace] = []
  var currentPlace: _GraphPlace? { return placeStack.last }
  /// The place whose dynamic properties are being installed.
  var installTarget: _GraphPlace?
  /// The place state installed now belongs to (a change to it re-evaluates
  /// that place); -1 for none.
  var installPlaceID: Int { return (installTarget ?? placeStack.last)?.id ?? -1 }
  /// Counts builds and placements: a place visited twice in one pass hands
  /// its nodes out once.
  var buildStamp = 0
  var pass = 0
  var building = false
  /// The next build re-evaluates every place (a change whose readers are
  /// not known; the first build), and whether the one in progress (with
  /// its first placement) does.
  var needsFullRebuild = true
  var fullBuild = true
  /// Places reused and evaluated by the build in progress (debugging).
  var reusedPlaces = 0, evaluatedPlaces = 0

  /// The place at `id`, visited by the pass in progress; `again` when it
  /// was already visited in this pass.
  func visitPlace(_ id: Int) -> (place: _GraphPlace, again: Bool) {
    let p: _GraphPlace
    if let have = places[id] {
      p = have
    } else {
      p = _GraphPlace(id: id)
      places[id] = p
    }
    let again = p.handedOutPass == pass
    if !again {
      for t in p.againTrackings { _bitten_cancelObservationTracking(t) }
      p.againTrackings = []
    }
    p.handedOutPass = pass
    p.visitBuild = buildStamp
    if p.linkedPass != pass {
      p.linkedPass = pass
      if let parent = placeStack.last, parent !== p {
        p.parent = parent
        parent.children.append(p)
      }
    }
    return (p, again)
  }

  /// A reused subtree: its places stay (visited), its state stays and its
  /// views stay appeared.
  func replay(_ p: _GraphPlace) {
    p.visitBuild = buildStamp
    p.handedOutPass = pass
    p.linkedPass = pass
    if touched != nil {
      touched!.formUnion(p.installKeys)
      touched!.formUnion(p.stateKeys)
    }
    seen.formUnion(p.appearKeys)
    for c in p.children where c.parent === p && !c.removed { replay(c) }
  }

  /// A change that place `id` depends on: it is re-evaluated (and the
  /// places around it look inside) at the next build, which is asked for.
  /// -1, or a place that is gone, re-evaluates everything.
  func invalidate(placeID id: Int) {
    guard Thread.isMainThread else {
      DispatchQueue.main.async { [weak self] in self?.invalidate(placeID: id) }
      return
    }
    if id < 0 {
      invalidate()
      return
    }
    guard let p = places[id], !p.removed else { return }
    if _debugRebuild { _dbg("bitten: place \(id) changed") }
    mark(p)
    // A place this build has yet to reach shows the change already.
    if building && p.visitBuild != buildStamp { return }
    scheduleRebuild()
  }
  /// A change to something read where the reader is not known: the next
  /// build re-evaluates every place.
  func invalidate() {
    guard Thread.isMainThread else {
      DispatchQueue.main.async { [weak self] in self?.invalidate() }
      return
    }
    needsFullRebuild = true
    scheduleRebuild()
  }
  private func mark(_ p: _GraphPlace) {
    p.dirtySelf = true
    var a = p.parent
    while let q = a, !q.dirtyDescendant {
      q.dirtyDescendant = true
      a = q.parent
    }
  }
  /// After a build and its placement: places the build did not reach are
  /// gone (what they watched is let go).
  func sweepPlaces() {
    var gone: [Int] = []
    for (id, p) in places where p.visitBuild != buildStamp { gone.append(id) }
    for id in gone {
      guard let p = places.removeValue(forKey: id) else { continue }
      p.removed = true
      p.cancelTrackings()
      p.forget()
      p.children = []
    }
    fullBuild = false
    if _debugRebuild {
      _dbg("bitten: build \(buildStamp): \(evaluatedPlaces) places evaluated, \(reusedPlaces) reused, \(gone.count) dropped, \(places.count) kept")
    }
  }

  func beginPlacement() {
    for t in placementTrackings { _bitten_cancelObservationTracking(t) }
    placementTrackings = []
    placing = true
    pass += 1
  }
  func endPlacement() { placing = false }
  func addTracking(_ t: AnyObject) {
    if placing { placementTrackings.append(t) } else { trackings.append(t) }
  }
  func cancelObservation() {
    for t in trackings { _bitten_cancelObservationTracking(t) }
    trackings = []
    for t in placementTrackings { _bitten_cancelObservationTracking(t) }
    placementTrackings = []
  }
  func beginBuild() {
    seen = Set(minimumCapacity: live.count)
    generation += 1
    buildStamp += 1
    pass += 1
    building = true
    fullBuild = needsFullRebuild || !_bn_incremental
    needsFullRebuild = false
    reusedPlaces = 0
    evaluatedPlaces = 0
    // Registrations outside any place belong to the tree being replaced;
    // the places keep theirs (a reused place still depends on them).
    cancelObservation()
  }
  func lifecycle(_ key: String, appear: (() -> Void)?, disappear: (() -> Void)?) {
    seen.insert(key)
    placeStack.last?.appearKeys.insert(key)
    if live[key] == nil, let a = appear { pendingAppear.append(a) }
    live[key] = .some(disappear)
  }
  func endBuild() { building = false }
  /// Runs the appear actions of new views and the disappear actions of
  /// views that are gone, after the build is placed (before it is drawn).
  /// (After the placement, not the build: content built while placing, a
  /// geometry reader's, is in the tree too, and does not disappear and
  /// appear again with every rebuild.)
  func finishBuild() {
    for (k, d) in live where !seen.contains(k) {
      live[k] = nil
      if let d = d { _GraphHost.afterPlacement(d) }
    }
    flushPendingAppear()
  }
  /// Runs any pending appear actions (also used when a resize placement
  /// builds new views inside a GeometryReader without a full rebuild).
  func flushPendingAppear() {
    guard !pendingAppear.isEmpty else { return }
    let appear = pendingAppear
    pendingAppear = []
    for a in appear { _GraphHost.afterPlacement(a) }
  }
  /// The storage keys a kept tree's build and placement used, while they
  /// run. State of views no longer in the tree is dropped after the
  /// placement, so a view that comes back starts afresh, as in SwiftUI.
  /// Placement is included because it builds content too (geometry
  /// readers). Sizing builds are never placed and do not prune.
  private var touched: Set<String>? = nil
  func beginTouching() { touched = Set(minimumCapacity: storage.count) }
  func pruneUntouched() {
    guard let t = touched else { return }
    touched = nil
    var gone: [String] = []
    for (k, v) in storage where v is _PrunableState && !t.contains(k) { gone.append(k) }
    for k in gone { storage[k] = nil }
    if _debugRebuild && !gone.isEmpty { _dbg("bitten: dropped the state of \(gone.count) places no longer in the tree") }
  }
  /// Whether the view `key` names was in the last build.
  func isLive(_ key: String) -> Bool { return live[key] != nil }
  /// Releases every observation registration, cached subtree, timer,
  /// subscription, and representable kept by this host (called both when
  /// the hosting view goes and as a safety net in deinit).
  func teardown() {
    cancelObservation()
    let allPlaces = places
    places = [:]
    for p in allPlaces.values {
      p.removed = true
      p.cancelTrackings()
      p.forget()
      p.children = []
    }
    let allStorage = storage
    storage = [:]
    live = [:]
    pendingAppear = []
    for v in allStorage.values {
      if let b = v as? _PlatformViewBox { b.dismantleNow() }
      if let t = v as? _TimelineTimer { t.stop() }
      if let s = v as? _SubscriptionBox { s.cancel() }
    }
  }
  deinit {
    teardown()
  }
  func store<T: AnyObject>(_ key: String, _ make: () -> T) -> T {
    touched?.insert(key)
    if let t = installTarget { t.installKeys.insert(key) } else { placeStack.last?.stateKeys.insert(key) }
    if let s = storage[key] as? T { return s }
    let s = make()
    storage[key] = s
    return s
  }

  /// An environment an environment modifier at `id` made: the one it made
  /// last time when it holds the same values, so the views under it are
  /// given the same storage (and are told unchanged cheaply).
  func intern(_ env: EnvironmentValues, at id: Int) -> EnvironmentValues {
    guard _bn_incremental, let p = placeStack.last else { return env }
    if let last = p.prevEnvCache[id] ?? p.envCache[id], _bn_envSame(env, last) {
      p.envCache[id] = last
      return last
    }
    p.envCache[id] = env
    return env
  }
}

public struct _GraphInputs {
  internal var environment: EnvironmentValues
  internal var context: _RenderContext
  /// The place in the structure, as a short name ("~1k3"): each step from
  /// a place is numbered once, so names stay a few characters however deep
  /// the tree, cheap to make, hash and compare. (They only name state; they
  /// are never taken apart.)
  internal var path: String
  internal var pathID: Int
  internal init(environment: EnvironmentValues, context: _RenderContext, path: String) {
    self.environment = environment
    self.context = context
    self.pathID = _PathTable.id(parent: -1, step: path, index: 0)
    self.path = _PathTable.name(pathID)
  }
  internal init(environment: EnvironmentValues, context: _RenderContext, path: String, pathID: Int) {
    self.environment = environment
    self.context = context
    self.path = path
    self.pathID = pathID
  }
  internal func step(_ name: String, _ index: Int) -> _GraphInputs {
    var c = self
    c.pathID = _PathTable.id(parent: pathID, step: name, index: index)
    c.path = _PathTable.name(c.pathID)
    return c
  }
}

/// Numbers the steps from one place to another (a child index or a name).
internal enum _PathTable {
  struct Step: Hashable {
    let parent: Int, index: Int, name: String
  }
  nonisolated(unsafe) static var ids: [Step: Int] = [:]
  static let lock: UnsafeMutablePointer<UInt32> = {
    let l = UnsafeMutablePointer<UInt32>.allocate(capacity: 1)
    l.initialize(to: 0)
    return l
  }()
  static func id(parent: Int, step name: String, index: Int) -> Int {
    let key = Step(parent: parent, index: index, name: name)
    _bn_swiftui_lock(lock)
    defer { _bn_swiftui_unlock(lock) }
    if let id = ids[key] { return id }
    let id = ids.count + 1
    ids[key] = id
    names.append("~" + String(id, radix: 36))
    return id
  }
  /// Each id's name, made once (ids only grow): index id - 1.
  nonisolated(unsafe) static var names: [String] = []
  static func name(_ id: Int) -> String {
    _bn_swiftui_lock(lock)
    defer { _bn_swiftui_unlock(lock) }
    return id >= 1 && id <= names.count ? names[id - 1] : "~" + String(id, radix: 36)
  }
}
@_silgen_name("os_unfair_lock_lock") internal func _bn_swiftui_lock(_ l: UnsafeMutablePointer<UInt32>)
@_silgen_name("os_unfair_lock_unlock") internal func _bn_swiftui_unlock(_ l: UnsafeMutablePointer<UInt32>)

public struct _ViewInputs {
  internal var base: _GraphInputs
  internal init(_ base: _GraphInputs) { self.base = base }
  internal var environment: EnvironmentValues {
    get { return base.environment }
    set { base.environment = newValue }
  }
  /// Inputs for a child at `index`: its own place in the structure.
  internal func child(_ index: Int) -> _ViewInputs {
    var c = self
    c.base = base.step("", index)
    return c
  }
  internal func named(_ name: String) -> _ViewInputs {
    var c = self
    c.base = base.step(name, -1)
    return c
  }
}

public struct _ViewOutputs {
  internal var node: _ViewNode
  internal init(_ node: _ViewNode) { self.node = node }
}

public struct _ViewListInputs {
  internal var base: _ViewInputs
  internal init(_ base: _ViewInputs) { self.base = base }
}

public struct _ViewListOutputs {
  internal var nodes: [_ViewNode]
  internal init(_ nodes: [_ViewNode]) { self.nodes = nodes }
}

public struct _ViewListCountInputs {
  internal init() {}
}

// MARK: - render nodes

/// A laid-out piece of the view tree. Coordinates are top-left based, in
/// the hosting view's (flipped) space.
internal class _ViewNode {
  var frame: CGRect = ._zero
  var children: [_ViewNode] = []
  var environment: EnvironmentValues
  /// The elements and identities the node was made for, innermost first.
  var identities: [_Identity] = []
  /// What the node is in a menu, for controls that are items there.
  var menuItems: (() -> [_MenuItemEntry])?
  /// The view type that made this node (set only with BITTEN_SWIFTUI_TREE).
  var _debugName: String?

  /// Prints the placed subtree (BITTEN_SWIFTUI_TREE=1).
  func _dumpTree(_ depth: Int = 0) {
    let f = frame
    var name = _debugName.map { String($0.prefix(160)) } ?? ""
    if let t = self as? _TextNode { name += " \"" + String(t.string.prefix(40)) + "\"" }
    if let fr = self as? _FrameNode {
      func d(_ v: CGFloat?) -> String { return v.map { "\($0)" } ?? "-" }
      name += " [w \(d(fr.minW))/\(d(fr.idealW))/\(d(fr.maxW)) h \(d(fr.minH))/\(d(fr.idealH))/\(d(fr.maxH))]"
    }
    _dbg(String(repeating: "  ", count: depth) + "\(type(of: self)) \(name) (\(f.origin.x),\(f.origin.y) \(f.size.width)x\(f.size.height))")
    for c in children { c._dumpTree(depth + 1) }
  }

  init(environment: EnvironmentValues, children: [_ViewNode] = []) {
    self.environment = environment
    self.children = children
  }

  /// Sizes measured in the current layout pass (see _measureGeneration).
  private var _measuredGen = -1
  private var _measured: [(ProposedViewSize, CGSize)] = []
  /// sizeThatFits, remembered for the rest of the layout pass: stacks ask
  /// their children several times (ideal, least, most, final), which nested
  /// stacks would otherwise multiply level by level.
  final func measure(_ p: ProposedViewSize) -> CGSize {
    if _measuredGen != _measureGeneration {
      _measured.removeAll(keepingCapacity: true)
      _measuredGen = _measureGeneration
    }
    if _bn_noMeasureCache { return sizeThatFits(p) }
    for (q, size) in _measured where q == p { return size }
    let size = sizeThatFits(p)
    if _measured.count < 8 { _measured.append((p, size)) }
    return size
  }

  /// The size this node wants for a proposal (nil dimensions: ideal size).
  func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    // By default a node is as big as its single child, or takes what it is given.
    if children.count == 1 { return children[0].measure(proposal) }
    return CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
  }
  func place(in rect: CGRect) {
    frame = rect
    for c in children { c.place(in: rect) }
  }
  func draw(_ context: CGContext) {
    // Inside a scroll view, children wholly outside what it shows (with a
    // margin for shadows and the like) are not drawn: a long list draws
    // its visible rows, not all of them. Transformed or zero-sized children
    // (which may draw outside their layout frame) are never culled here.
    if children.count > 1, let visible = _bn_drawVisible {
      let near = visible.insetBy(dx: -_bn_cullMargin, dy: -_bn_cullMargin)
      for c in children where c is _TransformNode || c.frame.size.width <= 0 || c.frame.size.height <= 0 || c.frame.intersects(near) {
        c.draw(context)
      }
      return
    }
    for c in children { c.draw(context) }
  }
  /// The AppKit views (representables) in this subtree, back to front.
  func collectPlatformViews(_ into: inout [NSView]) {
    for c in children { c.collectPlatformViews(&into) }
  }
  /// The deepest node under `point` that handles taps.
  func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    for c in children.reversed() {
      if let h = c.hit(point) { return h }
    }
    return handlesTaps ? self : nil
  }
  var handlesTaps: Bool { return false }
  /// The hover regions (onHover, onContinuousHover) at `point`, each with
  /// its path in the tree (which stays the same when rebuilt) and the point
  /// in that node's coordinate space (after any enclosing transforms).
  func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode, CGPoint)]) {
    for (i, c) in children.enumerated() { c.collectHover(point, path: path + "/\(i)", into: &into) }
  }
  /// The gestures around `point`, outermost first, each with what turns a
  /// point of the host's space into one of its own (after enclosing
  /// transforms). Those inside a control are left out: the press is its.
  func collectGestures(_ point: CGPoint, map: @escaping (CGPoint) -> CGPoint, into: inout [(_GestureNode, (CGPoint) -> CGPoint)]) {
    if self is _ButtonNode || self is _ControlNode { return }
    let next = pressOrder.first { $0.hit(point) != nil } ?? pressOrder.first { $0.hitsContent(point) }
    next?.collectGestures(point, map: map, into: &into)
  }
  /// The children in the order they take a press.
  var pressOrder: [_ViewNode] { return children.reversed() }
  /// Whether something this subtree draws (or a content shape) is at
  /// `point`: gestures take clicks only there, as in SwiftUI.
  func hitsContent(_ point: CGPoint) -> Bool {
    guard frame._contains(point) else { return false }
    return children.contains { $0.hitsContent(point) }
  }
  func tap() {}
  /// Where a press that may become a tap began.
  func press(at point: CGPoint) {}
  /// The mouse button came up again, wherever that was.
  func released() {}
  /// A drag from `start` now at `point`; true when this node took it.
  func drag(from start: CGPoint, to point: CGPoint, ended: Bool) -> Bool { return false }
  /// The scroll wheel over `point`; true when something scrolled.
  func scroll(at point: CGPoint, dx: CGFloat, dy: CGFloat) -> Bool {
    for c in children.reversed() where c.frame._contains(point) {
      if c.scroll(at: point, dx: dx, dy: dy) { return true }
    }
    return false
  }
  /// A key press for the views that ask for them (onKeyPress), before
  /// anything else uses it; true when one handled it.
  func keyPress(_ press: KeyPress, focused: _TextFieldState?) -> Bool {
    for c in children where c.keyPress(press, focused: focused) { return true }
    return false
  }
  /// A key typed while this host has focus; true when handled.
  func key(_ characters: String, keyCode: UInt16) -> Bool {
    for c in children where c.key(characters, keyCode: keyCode) { return true }
    return false
  }
  /// Where an alignment guide lies in this view at `size` when it or a
  /// view in it says so; nil for the guide's default.
  func explicitGuide(_ key: AlignmentKey, in size: CGSize) -> CGFloat? {
    return children.count == 1 ? children[0].explicitGuide(key, in: size) : nil
  }
  /// Layout priority and flexibility, for stacks.
  var layoutPriority: Double { return children.count == 1 ? children[0].layoutPriority : 0 }
  var isSpacer: Bool { return false }
  /// Values for custom layouts (`layoutValue(key:value:)`).
  var layoutValues: [ObjectIdentifier: Any] { return children.count == 1 ? children[0].layoutValues : [:] }
  /// Collects the preference values for `key` written in this subtree.
  func preference(_ key: ObjectIdentifier, into values: inout [Any]) {
    for c in children { c.preference(key, into: &values) }
  }
}

/// Nodes of views made from other nodes without adding anything.
internal final class _GroupNode: _ViewNode {}

/// Shows nothing and takes no space.
internal final class _EmptyNode: _ViewNode {
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { return ._zero }
}

// MARK: - dynamic properties

/// What @State and friends do when their view joins the graph: find their
/// storage (by the view's position and the property's).
internal protocol _GraphInstallable {
  mutating func _install(key: String, inputs: _ViewInputs)
}

@_silgen_name("_bitten_mirror_count")
internal func _sw_fieldCount(_ value: UnsafeRawPointer, _ type: Any.Type) -> Int
@_silgen_name("_bitten_mirror_child")
internal func _sw_field(_ value: UnsafeRawPointer, _ type: Any.Type, _ index: Int,
                        _ name: UnsafeMutablePointer<UnsafePointer<CChar>?>,
                        _ childType: UnsafeMutablePointer<Any.Type?>) -> UnsafeRawPointer?

/// Bumped at the start of every layout pass: measurements from an earlier
/// pass are stale.
nonisolated(unsafe) var _measureGeneration = 0
let _bn_noMeasureCache = getenv("BITTEN_NO_MEASURE_CACHE") != nil
let _debugGraph = getenv("BITTEN_SWIFTUI_DEBUG") != nil
let _debugTree = getenv("BITTEN_SWIFTUI_TREE") != nil
/// BITTEN_REBUILD_DEBUG: each tree a host builds, with how long it took.
let _debugRebuild = getenv("BITTEN_REBUILD_DEBUG") != nil
/// BITTEN_REP_DEBUG=Name prints representables whose type contains Name
/// (their values and the colour scheme) each time they are updated.
let _debugRepOf: String? = getenv("BITTEN_REP_DEBUG").map { String(cString: $0) }
/// BITTEN_VIEW_DEBUG=Name prints views whose type contains Name (their
/// values and the colour scheme) each time their body is made.
let _debugViewOf: String? = getenv("BITTEN_VIEW_DEBUG").map { String(cString: $0) }
/// BITTEN_SWIFTUI_BODY=Name prints the body type of views whose type starts with Name.
let _debugBodyOf: String? = getenv("BITTEN_SWIFTUI_BODY").map { String(cString: $0) }
/// While drawing inside scroll views: the part of the drawing coordinates
/// they show (nil elsewhere, and under transforms or in other contexts,
/// where frames are not in those coordinates). Drawing is on the main thread.
nonisolated(unsafe) internal var _bn_drawVisible: CGRect? = nil
internal let _bn_cullMargin: CGFloat = 50
/// Runs `body` with culling off (a new coordinate space or context).
@inline(__always) internal func _bn_withoutCulling(_ body: () -> Void) {
  let saved = _bn_drawVisible
  _bn_drawVisible = nil
  body()
  _bn_drawVisible = saved
}
/// Debug output, unbuffered (it often comes just before a crash).
internal func _dbg(_ s: String) { fputs(s + "\n", stderr) }

/// Installs every installable stored property of `value` (a struct).
/// Per view type, the fields that are dynamic properties (most types have
/// none), with their offsets, names and types: found once, by reflection,
/// not on every build (resolving a field's type demangles its name).
/// (A program's own dynamic property is installed by its parts, and told to
/// update once they are.)
private struct _InstallableField {
  let offset: Int
  let name: String
  let type: _GraphInstallable.Type?
  let updates: (any DynamicProperty.Type)?
}
nonisolated(unsafe) private var _installableFields: [ObjectIdentifier: [_InstallableField]] = [:]

private func _update(_ type: any DynamicProperty.Type, _ at: UnsafeMutableRawPointer) {
  func update<T: DynamicProperty>(_: T.Type) { at.assumingMemoryBound(to: T.self).pointee.update() }
  update(type)
}

internal func _installDynamicProperties<V>(_ value: inout V, inputs: _ViewInputs) {
  let typeID = ObjectIdentifier(V.self)
  // (structs only: an enum's fields are its current case's)
  let kind = unsafeBitCast(V.self as Any.Type, to: UnsafeRawPointer.self).load(as: Int.self)
  let cacheable = kind == 0x200 && !_debugGraph
  if cacheable, let known = _installableFields[typeID] {
    if known.isEmpty { return }
    withUnsafeMutablePointer(to: &value) { p in
      let raw = UnsafeMutableRawPointer(p)
      for f in known {
        if let t = f.updates { _update(t, raw + f.offset) }
        guard let type = f.type else { continue }
        let key = inputs.base.path + "#" + f.name
        func install<T: _GraphInstallable>(_: T.Type) {
          (raw + f.offset).assumingMemoryBound(to: T.self).pointee._install(key: key, inputs: inputs)
        }
        install(type)
      }
    }
    return
  }
  withUnsafeMutablePointer(to: &value) { p in
    let raw = UnsafeRawPointer(p)
    let n = _sw_fieldCount(raw, V.self)
    if _debugGraph { _dbg("bitten: install \(V.self): \(n) fields") }
    var found: [_InstallableField] = []
    func visit(_ i: Int, of owner: UnsafeRawPointer, _ ownerType: Any.Type, _ prefix: String) {
      var name: UnsafePointer<CChar>? = nil
      var type: Any.Type? = nil
      guard let addr = _sw_field(owner, ownerType, i, &name, &type), let t = type else { return }
      if _debugGraph {
        func size<T>(_: T.Type) -> Int { MemoryLayout<T>.size }
        _dbg("  field \(name.map { String(cString: $0) } ?? "?"): \(t) @\(addr - raw) size \(_openExistential(t, do: size)) installable=\(t is _GraphInstallable.Type)")
      }
      let known = t as? _GraphInstallable.Type
      let custom = known == nil ? t as? any DynamicProperty.Type : nil
      guard known != nil || custom != nil else { return }
      // A field outside the value would be written over someone else's memory.
      func fits<T>(_: T.Type) -> Bool { addr >= raw && addr - raw + MemoryLayout<T>.size <= MemoryLayout<V>.size }
      let fieldName = prefix + (name.map { String(cString: $0) } ?? "\(i)")
      guard _openExistential(t, do: fits) else {
        _dbg("bitten: install \(V.self): field \(fieldName) at offset \(addr - raw) is outside the value (size \(MemoryLayout<V>.size)); skipped")
        return
      }
      guard let installable = known else {
        for j in 0..<_sw_fieldCount(addr, t) { visit(j, of: addr, t, fieldName + ".") }
        found.append(_InstallableField(offset: addr - raw, name: fieldName, type: nil, updates: custom))
        _update(custom!, UnsafeMutableRawPointer(mutating: addr))
        return
      }
      found.append(_InstallableField(offset: addr - raw, name: fieldName, type: installable, updates: nil))
      let key = inputs.base.path + "#" + fieldName
      func install<T: _GraphInstallable>(_: T.Type) {
        UnsafeMutableRawPointer(mutating: addr).assumingMemoryBound(to: T.self).pointee._install(key: key, inputs: inputs)
      }
      install(installable)
    }
    for i in 0..<n { visit(i, of: raw, V.self, "") }
    if cacheable { _installableFields[typeID] = found }
  }
}

// MARK: - building

/// Builds the node for a view value, through its type's _makeView.
internal func _makeNode<V: View>(_ view: V, inputs: _ViewInputs) -> _ViewNode {
  let node = V._makeView(view: _GraphValue(owning: view), inputs: inputs).node
  if _debugTree { _debugLabel(node, V.self) }
  return node
}

/// Prepends a view type's name to a node's debug label.
internal func _debugLabel(_ node: _ViewNode, _ type: Any.Type) {
  let full = "\(type)"
  let short = full.split(separator: "<").first.map(String.init) ?? full
  if node._debugName?.hasPrefix(short + "/") == true || node._debugName == short { return }
  node._debugName = node._debugName.map { short + "/" + $0 } ?? short
}

/// Builds the list of nodes a view contributes to a stack.
internal func _makeNodes<V: View>(_ view: V, inputs: _ViewInputs) -> [_ViewNode] {
  return V._makeViewList(view: _GraphValue(owning: view), inputs: _ViewListInputs(inputs)).nodes
}

extension View {
  /// The default: install the view's dynamic properties, then build its
  /// body (at its place in the graph: kept when nothing it depends on
  /// changed).
  public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
    if Body.self == Never.self {
      var value = view.value
      _installDynamicProperties(&value, inputs: inputs)
      return _ViewOutputs(_EmptyNode(environment: inputs.environment))
    }
    let nodes = _evaluatePlace(view, inputs, list: false)
    return _ViewOutputs(nodes[0])
  }

  /// A view's elements in a container are its body's: a view whose body
  /// is a ForEach or several views gives the stack, picker or list around
  /// it one element per view, as in SwiftUI.
  public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
    if Body.self == Never.self { return _ViewListOutputs([_makeView(view: view, inputs: inputs.base).node]) }
    return _bodyViewList(view, inputs)
  }

  public static func _viewListCount(inputs: _ViewListCountInputs) -> Int? {
    return Body.self == Never.self ? 1 : Body._viewListCount(inputs: inputs)
  }
}

/// The view list of a view's body (dynamic properties installed, reads
/// watched), at the same place in the graph its _makeView builds it.
internal func _bodyViewList<V: View>(_ view: _GraphValue<V>, _ inputs: _ViewListInputs) -> _ViewListOutputs {
  return _ViewListOutputs(_evaluatePlace(view, inputs.base, list: true))
}

extension View where Self: Animatable {
  public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
    if Body.self == Never.self {
      var value = view.value
      _installDynamicProperties(&value, inputs: inputs)
      return _ViewOutputs(_EmptyNode(environment: inputs.environment))
    }
    return _ViewOutputs(_evaluatePlace(view, inputs, list: false)[0])
  }
  public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
    if Body.self == Never.self { return _ViewListOutputs([_makeView(view: view, inputs: inputs.base).node]) }
    return _bodyViewList(view, inputs)
  }
}

/// BITTEN_NO_INCREMENTAL: every build re-evaluates every view (as before
/// places kept their evaluations).
let _bn_incremental = getenv("BITTEN_NO_INCREMENTAL") == nil

/// Evaluates a view with a body at its place: the place's last nodes when
/// its value, environment and dependencies are unchanged (and nothing under
/// it changed); else its body (the last one, when only something under it
/// changed or its environment did, in ways its body does not read) built
/// anew. Its body's and its content's reads are watched for the place
/// alone: a change re-evaluates this place, not the views around it.
internal func _evaluatePlace<V: View>(_ view: _GraphValue<V>, _ inputs: _ViewInputs, list: Bool) -> [_ViewNode] {
  var inputs = inputs
  let context = inputs.base.context
  let (place, again) = context.visitPlace(inputs.base.pathID)
  let typeID = ObjectIdentifier(V.self)
  let sameType = !again && _bn_incremental && place.viewType == typeID
  // Canonicalise the environment before installing dynamic properties so
  // @Environment reads of equal boxed values (Color, Font, AnyShapeStyle...)
  // receive the same box pointer as the cached view value.
  var sameEnv = false
  if sameType, let env = place.cachedEnv, _bn_envSame(inputs.environment, env) {
    inputs.environment = env
    sameEnv = true
  }
  var value = view.value
  // Dynamic properties first: their installed values (state's storage,
  // the environment values read) are part of what is compared.
  if !again { place.installKeys.removeAll(keepingCapacity: true) }
  let savedTarget = context.installTarget
  context.installTarget = place
  _installDynamicProperties(&value, inputs: inputs)
  context.installTarget = savedTarget
  if let want = _debugViewOf, "\(V.self)".contains(want) {
    _dbg("bitten: view \(V.self) dark \(inputs.environment.colorScheme == .dark): \(String(describing: value))")
  }

  context.placeStack.append(place)
  defer { context.placeStack.removeLast() }

  if again {
    // A second evaluation in one pass (a view built twice by its
    // container): built afresh, its nodes not kept; its registrations go
    // at the place's next visit.
    let body = _withPlaceTracking(context, place, into: \.againTrackings) { value.body }
    return _withPlaceTracking(context, place, into: \.againTrackings) { _buildBody(V.self, body, inputs, list: list) }
  }

  let sameValue = sameType && !context.fullBuild && !place.dirtySelf &&
    place.cachedValue.map { _bn_identicalValues(value, $0 as! V) } == true
  // Unchanged throughout: the nodes it made last time.
  if sameValue, sameEnv, !place.dirtyDescendant, place.cachedList == list, let nodes = place.cachedNodes {
    context.reusedPlaces += 1
    context.replay(place)
    return nodes
  }
  context.evaluatedPlaces += 1
  place.dirtySelf = false
  place.dirtyDescendant = false
  place.stateKeys.removeAll(keepingCapacity: true)
  place.appearKeys.removeAll(keepingCapacity: true)
  for c in place.children where c.parent === place { c.parent = nil }
  place.children.removeAll(keepingCapacity: true)
  for t in place.buildTrackings { _bitten_cancelObservationTracking(t) }
  place.buildTrackings = []

  let body: V.Body
  if sameValue, let kept = place.cachedBody as? V.Body {
    // Only its content (or its environment) changed: the body it gave.
    body = kept
  } else {
    for t in place.bodyTrackings { _bitten_cancelObservationTracking(t) }
    place.bodyTrackings = []
    body = _withPlaceTracking(context, place, into: \.bodyTrackings) { value.body }
  }
  if let want = _debugBodyOf, "\(V.self)".hasPrefix(want) { _dbg("bitten: body of \(V.self) is \(V.Body.self)") }
  place.prevEnvCache = place.envCache
  place.envCache = [:]
  let nodes = _withPlaceTracking(context, place, into: \.buildTrackings) { _buildBody(V.self, body, inputs, list: list) }
  place.prevEnvCache = [:]
  place.viewType = typeID
  place.cachedValue = value
  place.cachedBody = body
  place.cachedEnv = inputs.environment
  place.cachedNodes = nodes
  place.cachedList = list
  return nodes
}

private func _buildBody<V: View>(_: V.Type, _ body: V.Body, _ inputs: _ViewInputs, list: Bool) -> [_ViewNode] {
  if list {
    let out = V.Body._makeViewList(view: _GraphValue(owning: body), inputs: _ViewListInputs(inputs.child(0))).nodes
    if _debugTree { for n in out { _debugLabel(n, V.self) } }
    return out
  }
  let node = V.Body._makeView(view: _GraphValue(owning: body), inputs: inputs.child(0)).node
  if _debugTree { _debugLabel(node, V.self) }
  return [node]
}

/// Runs `body` watching the @Observable properties it reads for `place`
/// alone (views evaluated inside keep their own reads): when one changes,
/// the place is re-evaluated.
private func _withPlaceTracking<T>(_ context: _RenderContext, _ place: _GraphPlace,
                                   into list: ReferenceWritableKeyPath<_GraphPlace, [AnyObject]>, _ body: () -> T) -> T {
  let id = place.id
  let (result, token) = _bitten_withObservationTracking(body, propagateToParent: false, onChange: { [weak context] in
    guard let context = context else { return }
    if _debugGraph || _debugTree || _debugRebuild { _dbg("bitten: observed change in a body") }
    context.invalidate(placeID: id)
  })
  if let t = token { place[keyPath: list].append(t) }
  return result
}

/// Evaluates a body outside a view's own place (a modifier's body, a
/// style's) while watching what it reads: inside a place, the place's own
/// tracking around it already does (a change re-evaluates that place);
/// outside any, a change rebuilds the host.
internal func _withObservation<T>(_ inputs: _ViewInputs, _ body: () -> T) -> T {
  let context = inputs.base.context
  if context.currentPlace != nil { return body() }
  let generation = context.generation
  let (result, token) = _bitten_withObservationTracking(body, onChange: { [weak context] in
    guard let context = context, generation == context.generation else { return }
    if _debugGraph || _debugTree || _debugRebuild { _dbg("bitten: observed change in a body") }
    context.invalidate()
  })
  if let t = token { context.addTracking(t) }
  return result
}
