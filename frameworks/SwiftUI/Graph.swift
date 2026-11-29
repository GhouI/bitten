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

/// Where state for a view lives, shared by every rebuild of one host.
internal final class _RenderContext {
  var storage: [String: AnyObject] = [:]
  var invalidate: () -> Void = {}
  /// The view AppKit subviews (representables) are added to.
  weak var hostView: NSView?
  /// AppKit subviews placed in the last layout.
  var livePlatformViews: Set<ObjectIdentifier> = []

  /// Appear/disappear: views seen in the build in progress, and the
  /// disappear actions of those seen in the last one.
  private var seen: Set<String> = []
  private var live: [String: (() -> Void)?] = [:]
  private var pendingAppear: [() -> Void] = []
  /// Counts builds. Observation registered by an earlier build watches a
  /// tree that is gone: a write that fires it while a newer tree is built
  /// (a view's initialiser storing what it was given) is not a change the
  /// new tree missed.
  var generation = 0
  /// Counts the builds of trees the host keeps (sizing builds aside): a
  /// change seen before one began is shown by it.
  var treeBuilds = 0
  /// What the current tree is watching (Observation); a new build or the
  /// host going away stops it.
  var trackings: [AnyObject] = []
  /// What the last placement watched (its reads, and bodies built while
  /// placing: geometry readers). A tree placed again watches anew, so the
  /// previous placement's registrations go then; kept, they would pile up
  /// in the observed objects' lists with every layout.
  var placementTrackings: [AnyObject] = []
  var placing = false
  func beginPlacement() {
    for t in placementTrackings { _bitten_cancelObservationTracking(t) }
    placementTrackings = []
    placing = true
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
    cancelObservation()
  }
  func lifecycle(_ key: String, appear: (() -> Void)?, disappear: (() -> Void)?) {
    seen.insert(key)
    if live[key] == nil, let a = appear { pendingAppear.append(a) }
    live[key] = .some(disappear)
  }
  /// Runs the appear actions of new views and the disappear actions of
  /// views that are gone, after the build is placed (before it is drawn).
  func endBuild() {
    for (k, d) in live where !seen.contains(k) {
      live[k] = nil
      if let d = d { _GraphHost.afterPlacement(d) }
    }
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
  /// Representables still here when the host goes are told (dismantle),
  /// and what the tree watched stops being watched: the registrations
  /// would otherwise stay in the observed objects' lists for as long as
  /// those live.
  deinit {
    cancelObservation()
    for case let b as _PlatformViewBox in storage.values { b.dismantleNow() }
  }
  func store<T: AnyObject>(_ key: String, _ make: () -> T) -> T {
    touched?.insert(key)
    if let s = storage[key] as? T { return s }
    let s = make()
    storage[key] = s
    return s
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
  nonisolated(unsafe) static let lock: UnsafeMutablePointer<UInt32> = {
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
    if children.count == 1 { return children[0].sizeThatFits(proposal) }
    return CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
  }
  func place(in rect: CGRect) {
    frame = rect
    for c in children { c.place(in: rect) }
  }
  func draw(_ context: CGContext) {
    // Inside a scroll view, children wholly outside what it shows (with a
    // margin for shadows and the like) are not drawn: a long list draws
    // its visible rows, not all of them.
    if children.count > 1, let visible = _bn_drawVisible {
      let near = visible.insetBy(dx: -_bn_cullMargin, dy: -_bn_cullMargin)
      for c in children where c.frame.intersects(near) { c.draw(context) }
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
  /// its path in the tree, which stays the same when the tree is rebuilt.
  func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode)]) {
    for (i, c) in children.enumerated() { c.collectHover(point, path: path + "/\(i)", into: &into) }
  }
  /// Whether something this subtree draws (or a content shape) is at
  /// `point`: gestures take clicks only there, as in SwiftUI.
  func hitsContent(_ point: CGPoint) -> Bool {
    guard frame._contains(point) else { return false }
    return children.contains { $0.hitsContent(point) }
  }
  func tap() {}
  /// Where a press that may become a tap began.
  func press(at point: CGPoint) {}
  /// A drag from `start` now at `point`; true when this node took it.
  func drag(from start: CGPoint, to point: CGPoint, ended: Bool) -> Bool { return false }
  /// The scroll wheel over `point`; true when something scrolled.
  func scroll(at point: CGPoint, dx: CGFloat, dy: CGFloat) -> Bool {
    for c in children.reversed() where c.frame._contains(point) {
      if c.scroll(at: point, dx: dx, dy: dy) { return true }
    }
    return false
  }
  /// A key typed while this host has focus; true when handled.
  func key(_ characters: String, keyCode: UInt16) -> Bool {
    for c in children where c.key(characters, keyCode: keyCode) { return true }
    return false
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
nonisolated(unsafe) let _bn_noMeasureCache = getenv("BITTEN_NO_MEASURE_CACHE") != nil
nonisolated(unsafe) let _debugGraph = getenv("BITTEN_SWIFTUI_DEBUG") != nil
nonisolated(unsafe) let _debugTree = getenv("BITTEN_SWIFTUI_TREE") != nil
/// BITTEN_REBUILD_DEBUG: each tree a host builds, with how long it took.
nonisolated(unsafe) let _debugRebuild = getenv("BITTEN_REBUILD_DEBUG") != nil
/// BITTEN_REP_DEBUG=Name prints representables whose type contains Name
/// (their values and the colour scheme) each time they are updated.
nonisolated(unsafe) let _debugRepOf: String? = getenv("BITTEN_REP_DEBUG").map { String(cString: $0) }
/// BITTEN_VIEW_DEBUG=Name prints views whose type contains Name (their
/// values and the colour scheme) each time their body is made.
nonisolated(unsafe) let _debugViewOf: String? = getenv("BITTEN_VIEW_DEBUG").map { String(cString: $0) }
/// BITTEN_SWIFTUI_BODY=Name prints the body type of views whose type starts with Name.
nonisolated(unsafe) let _debugBodyOf: String? = getenv("BITTEN_SWIFTUI_BODY").map { String(cString: $0) }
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
private struct _InstallableField {
  let offset: Int
  let name: String
  let type: _GraphInstallable.Type
}
nonisolated(unsafe) private var _installableFields: [ObjectIdentifier: [_InstallableField]] = [:]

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
        let key = inputs.base.path + "#" + f.name
        func install<T: _GraphInstallable>(_: T.Type) {
          (raw + f.offset).assumingMemoryBound(to: T.self).pointee._install(key: key, inputs: inputs)
        }
        install(f.type)
      }
    }
    return
  }
  withUnsafeMutablePointer(to: &value) { p in
    let raw = UnsafeRawPointer(p)
    let n = _sw_fieldCount(raw, V.self)
    if _debugGraph { _dbg("bitten: install \(V.self): \(n) fields") }
    var found: [_InstallableField] = []
    func visit(_ i: Int) {
      var name: UnsafePointer<CChar>? = nil
      var type: Any.Type? = nil
      guard let addr = _sw_field(raw, V.self, i, &name, &type), let t = type else { return }
      if _debugGraph {
        func size<T>(_: T.Type) -> Int { MemoryLayout<T>.size }
        _dbg("  field \(name.map { String(cString: $0) } ?? "?"): \(t) @\(addr - raw) size \(_openExistential(t, do: size)) installable=\(t is _GraphInstallable.Type)")
      }
      guard let installable = t as? _GraphInstallable.Type else { return }
      // A field outside the value would be written over someone else's memory.
      func fits<T>(_: T.Type) -> Bool { addr >= raw && addr - raw + MemoryLayout<T>.size <= MemoryLayout<V>.size }
      let fieldName = name.map { String(cString: $0) } ?? "\(i)"
      guard _openExistential(t, do: fits) else {
        _dbg("bitten: install \(V.self): field \(fieldName) at offset \(addr - raw) is outside the value (size \(MemoryLayout<V>.size)); skipped")
        return
      }
      found.append(_InstallableField(offset: addr - raw, name: fieldName, type: installable))
      let key = inputs.base.path + "#" + fieldName
      func install<T: _GraphInstallable>(_: T.Type) {
        UnsafeMutableRawPointer(mutating: addr).assumingMemoryBound(to: T.self).pointee._install(key: key, inputs: inputs)
      }
      install(installable)
    }
    for i in 0..<n { visit(i) }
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
  /// The default: install the view's dynamic properties, then build its body.
  public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
    var value = view.value
    _installDynamicProperties(&value, inputs: inputs)
    if Body.self == Never.self {
      return _ViewOutputs(_EmptyNode(environment: inputs.environment))
    }
    if let want = _debugViewOf, "\(Self.self)".contains(want) {
      _dbg("bitten: view \(Self.self) dark \(inputs.environment.colorScheme == .dark): \(String(describing: value))")
    }
    let body = _GraphValue(owning: _withObservation(inputs) { value.body })
    if let want = _debugBodyOf, "\(Self.self)".hasPrefix(want) { _dbg("bitten: body of \(Self.self) is \(Body.self)") }
    let out = Body._makeView(view: body, inputs: inputs.child(0))
    if _debugTree { _debugLabel(out.node, Self.self) }
    return out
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
  var value = view.value
  _installDynamicProperties(&value, inputs: inputs.base)
  let body = _GraphValue(owning: _withObservation(inputs.base) { value.body })
  let out = V.Body._makeViewList(view: body, inputs: _ViewListInputs(inputs.base.child(0)))
  if _debugTree { for n in out.nodes { _debugLabel(n, V.self) } }
  return out
}

extension View where Self: Animatable {
  public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
    var value = view.value
    _installDynamicProperties(&value, inputs: inputs)
    let body = _withObservation(inputs) { value.body }
    if let want = _debugBodyOf, "\(Self.self)".hasPrefix(want) { _dbg("bitten: body of \(Self.self) is \(Body.self)") }
    let out = Body._makeView(view: _GraphValue({ body }), inputs: inputs.child(0))
    if _debugTree { _debugLabel(out.node, Self.self) }
    return out
  }
  public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
    return _bodyViewList(view, inputs)
  }
}

/// Evaluates a body while watching the @Observable properties it reads:
/// when one changes, the host rebuilds.
internal func _withObservation<T>(_ inputs: _ViewInputs, _ body: () -> T) -> T {
  let context = inputs.base.context
  let generation = context.generation
  let (result, token) = _bitten_withObservationTracking(body, onChange: { [weak context] in
    guard let context = context, generation == context.generation else { return }
    if _debugGraph || _debugTree || _debugRebuild { _dbg("bitten: observed change in a body") }
    context.invalidate()
  })
  if let t = token { context.addTracking(t) }
  return result
}
