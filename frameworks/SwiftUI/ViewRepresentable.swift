// AppKit views and view controllers inside SwiftUI.

import CoreGraphics
import Dispatch

public struct _LayoutTraits {
  internal init() {}
}
public struct _ProposedSize {
  public var width: CGFloat?
  public var height: CGFloat?
  internal init(width: CGFloat?, height: CGFloat?) {
    self.width = width
    self.height = height
  }
}
public enum _IdentifiedViewTree {
  case empty
  case proxy(_IdentifiedViewProxy)
}
public struct _IdentifiedViewProxy {
  internal init() {}
}
public struct _PlatformViewRepresentableLayoutOptions: OptionSet {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
}

@MainActor @preconcurrency
public struct NSViewRepresentableContext<Representable: NSViewRepresentable> {
  public let coordinator: Representable.Coordinator
  public var transaction: Transaction
  public var environment: EnvironmentValues
}
@MainActor @preconcurrency
public struct NSViewControllerRepresentableContext<Representable: NSViewControllerRepresentable> {
  public let coordinator: Representable.Coordinator
  public var transaction: Transaction
  public var environment: EnvironmentValues
}

@MainActor @preconcurrency
public protocol NSViewRepresentable: View where Body == Never {
  associatedtype NSViewType: NSView
  func makeNSView(context: Context) -> NSViewType
  func updateNSView(_ nsView: NSViewType, context: Context)
  static func _modifyBridgedViewInputs(_ inputs: inout _ViewInputs)
  func _identifiedViewTree(in nsView: NSViewType) -> _IdentifiedViewTree
  func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSViewType, context: Context) -> CGSize?
  func _overrideSizeThatFits(_ size: inout CGSize, in proposedSize: _ProposedSize, nsView: NSViewType)
  func _overrideLayoutTraits(_ layoutTraits: inout _LayoutTraits, for nsView: NSViewType)
  static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator)
  associatedtype Coordinator = Void
  func makeCoordinator() -> Coordinator
  static var _invalidatesSizeOnConstraintChanges: Bool { get }
  static func _layoutOptions(_ provider: NSViewType) -> _PlatformViewRepresentableLayoutOptions
  typealias Context = NSViewRepresentableContext<Self>
}

extension NSViewRepresentable {
  public var body: Never { return fatalError("NSViewRepresentable has no body") }
  public static func _modifyBridgedViewInputs(_ inputs: inout _ViewInputs) {}
  public func _identifiedViewTree(in nsView: NSViewType) -> _IdentifiedViewTree { return .empty }
  public func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSViewType, context: Context) -> CGSize? { return nil }
  public func _overrideSizeThatFits(_ size: inout CGSize, in proposedSize: _ProposedSize, nsView: NSViewType) {}
  public func _overrideLayoutTraits(_ layoutTraits: inout _LayoutTraits, for nsView: NSViewType) {}
  public static func dismantleNSView(_ nsView: NSViewType, coordinator: Coordinator) {}
  public static var _invalidatesSizeOnConstraintChanges: Bool { return true }
  public static func _layoutOptions(_ provider: NSViewType) -> _PlatformViewRepresentableLayoutOptions { return [] }

  nonisolated public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
    return MainActor.assumeIsolated {
      var rep = view.value
      _installDynamicProperties(&rep, inputs: inputs)
      let host = inputs.base.context.store(inputs.base.path + "#nsview") { _PlatformViewBox() }
      let coordinator: Coordinator
      if let c = host.coordinator as? Coordinator {
        coordinator = c
      } else {
        coordinator = rep.makeCoordinator()
        host.coordinator = coordinator
      }
      let context = Context(coordinator: coordinator, transaction: Transaction(), environment: inputs.environment)
      let nsView: NSViewType
      if let v = host.view as? NSViewType {
        nsView = v
      } else {
        nsView = rep.makeNSView(context: context)
        host.view = nsView
        host.dismantle = { Self.dismantleNSView(nsView, coordinator: coordinator) }
      }
      _PlatformViewBox.track(host, key: inputs.base.path + "#nsview", context: inputs.base.context)
      if let want = _debugRepOf, "\(Self.self)".contains(want) {
        if getenv("BITTEN_REP_ENV") != nil { for (_, v) in inputs.environment._values { let d = String(describing: v); if d.contains("Interface") || d.contains("Style") || d.contains("ppearance") { _dbg("bitten:   env \(d.prefix(200))") } } }
        _dbg("bitten: update \(Self.self) dark \(inputs.environment.colorScheme == .dark) drawing \(NSAppearance.currentDrawing.name) app \(NSApp.effectiveAppearance.name): \(String(describing: rep).prefix(80))")
      }
      rep.updateNSView(nsView, context: context)
      let sizer: (ProposedViewSize) -> CGSize? = { p in rep.sizeThatFits(p, nsView: nsView, context: context) }
      return _ViewOutputs(_PlatformViewNode(view: nsView, context: inputs.base.context, sizer: sizer,
                                            environment: inputs.environment))
    }
  }
  nonisolated public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
    return _ViewListOutputs([_makeView(view: view, inputs: inputs.base).node])
  }
}
extension NSViewRepresentable where Coordinator == () {
  public func makeCoordinator() -> () { return () }
}

@MainActor @preconcurrency
public protocol NSViewControllerRepresentable: View where Body == Never {
  associatedtype NSViewControllerType: NSViewController
  func makeNSViewController(context: Context) -> NSViewControllerType
  func updateNSViewController(_ nsViewController: NSViewControllerType, context: Context)
  func _identifiedViewTree(in nsViewController: NSViewControllerType) -> _IdentifiedViewTree
  func sizeThatFits(_ proposal: ProposedViewSize, nsViewController: NSViewControllerType, context: Context) -> CGSize?
  static func dismantleNSViewController(_ nsViewController: NSViewControllerType, coordinator: Coordinator)
  associatedtype Coordinator = Void
  func makeCoordinator() -> Coordinator
  static var _invalidatesSizeOnConstraintChanges: Bool { get }
  static func _layoutOptions(_ provider: NSViewControllerType) -> _PlatformViewRepresentableLayoutOptions
  typealias Context = NSViewControllerRepresentableContext<Self>
}

extension NSViewControllerRepresentable {
  public var body: Never { return fatalError("NSViewControllerRepresentable has no body") }
  public func _identifiedViewTree(in nsViewController: NSViewControllerType) -> _IdentifiedViewTree { return .empty }
  public func sizeThatFits(_ proposal: ProposedViewSize, nsViewController: NSViewControllerType,
                           context: Context) -> CGSize? { return nil }
  public static func dismantleNSViewController(_ nsViewController: NSViewControllerType, coordinator: Coordinator) {}
  public static var _invalidatesSizeOnConstraintChanges: Bool { return true }
  public static func _layoutOptions(_ provider: NSViewControllerType) -> _PlatformViewRepresentableLayoutOptions {
    return []
  }
  nonisolated public static func _makeView(view: _GraphValue<Self>, inputs: _ViewInputs) -> _ViewOutputs {
    return MainActor.assumeIsolated {
      var rep = view.value
      _installDynamicProperties(&rep, inputs: inputs)
      let host = inputs.base.context.store(inputs.base.path + "#nsvc") { _PlatformViewBox() }
      let coordinator: Coordinator
      if let c = host.coordinator as? Coordinator {
        coordinator = c
      } else {
        coordinator = rep.makeCoordinator()
        host.coordinator = coordinator
      }
      let context = Context(coordinator: coordinator, transaction: Transaction(), environment: inputs.environment)
      let vc: NSViewControllerType
      if let c = host.controller as? NSViewControllerType {
        vc = c
      } else {
        vc = rep.makeNSViewController(context: context)
        host.controller = vc
        host.dismantle = { Self.dismantleNSViewController(vc, coordinator: coordinator) }
      }
      _PlatformViewBox.track(host, key: inputs.base.path + "#nsvc", context: inputs.base.context)
      rep.updateNSViewController(vc, context: context)
      let sizer: (ProposedViewSize) -> CGSize? = { p in rep.sizeThatFits(p, nsViewController: vc, context: context) }
      return _ViewOutputs(_PlatformViewNode(view: vc.view, context: inputs.base.context, sizer: sizer,
                                            environment: inputs.environment))
    }
  }
  nonisolated public static func _makeViewList(view: _GraphValue<Self>, inputs: _ViewListInputs) -> _ViewListOutputs {
    return _ViewListOutputs([_makeView(view: view, inputs: inputs.base).node])
  }
}
extension NSViewControllerRepresentable where Coordinator == () {
  public func makeCoordinator() -> () { return () }
}

/// The AppKit view (and its coordinator) behind a representable, kept
/// across rebuilds.
final class _PlatformViewBox {
  var view: NSView?
  var controller: NSViewController?
  var coordinator: Any?
  /// The representable's dismantle call, made once when the view leaves
  /// the tree or its host goes.
  var dismantle: (() -> Void)?
  func dismantleNow() {
    guard let d = dismantle else { return }
    dismantle = nil
    MainActor.assumeIsolated { d() }
  }
  /// Watches the box at `key`: once the view is gone from a build, it is
  /// dismantled and forgotten, so a later one starts afresh.
  static func track(_ box: _PlatformViewBox, key: String, context: _RenderContext) {
    let life = key + "-life"
    context.lifecycle(life, appear: nil, disappear: { [weak context, weak box] in
      guard let context = context, let box = box, !context.isLive(life),
            context.storage[key] === box else { return }
      context.storage[key] = nil
      box.dismantleNow()
      MainActor.assumeIsolated { box.view?.removeFromSuperview() }
    })
  }
}

private typealias _DrawInFn = @convention(c) (AnyObject, Selector, CGContext, ObjCBool) -> Void
/// Draws an AppKit view (and its subviews) into `context`, whose space is
/// its (flipped) superview's.
@MainActor internal func _drawAppKitView(_ v: NSView, _ context: CGContext) {
  let sel = NSSelectorFromString("_bn_drawIn:parentFlipped:")
  guard let m = class_getMethodImplementation(object_getClass(v), sel) else { return }
  unsafeBitCast(m, to: _DrawInFn.self)(v, sel, context, ObjCBool(true))
}

/// The view, or the first view inside it, that takes first responder.
@MainActor func _firstAcceptingResponder(_ v: NSView) -> NSView? {
  if v.acceptsFirstResponder { return v }
  for s in v.subviews where !s.isHidden { if let t = _firstAcceptingResponder(s) { return t } }
  return nil
}

/// An AppKit view placed as a subview of the hosting view.
internal final class _PlatformViewNode: _ViewNode {
  let view: NSView
  weak var context: _RenderContext?
  let sizer: (ProposedViewSize) -> CGSize?
  init(view: NSView, context: _RenderContext, sizer: @escaping (ProposedViewSize) -> CGSize?, environment: EnvironmentValues) {
    self.view = view
    self.context = context
    self.sizer = sizer
    super.init(environment: environment)
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    if let s = MainActor.assumeIsolated({ sizer(proposal) }) { return s }
    return proposal.replacingUnspecifiedDimensions(by: CGSize(width: 100, height: 22))
  }
  override func place(in rect: CGRect) {
    frame = rect
    let v = view
    MainActor.assumeIsolated {
      if let host = context?.hostView, v.superview !== host { host.addSubview(v) }
      v.frame = NSMakeRect(rect._minX, rect._minY, rect._width, rect._height)
      // Placed while the host draws, after the window's layout pass: lay the
      // view out now, as AppKit would have before drawing it at this size.
      v._bn_layoutSubtree()
    }
    context?.livePlatformViews.insert(ObjectIdentifier(v))
    // Focus given to this view (.focused) makes it the window's first
    // responder, or the first view inside it that can be, as SwiftUI does.
    if let focus = environment._focus, MainActor.assumeIsolated({ focus.isFocusedGet() }) {
      DispatchQueue.main.async { [weak v] in
        MainActor.assumeIsolated {
          guard let v = v, let window = v.window else { return }
          if let current = window.firstResponder as? NSView, current === v || current.isDescendant(of: v) { return }
          if let target = _firstAcceptingResponder(v) { _ = window.makeFirstResponder(target) }
        }
      }
    }
  }
  override func collectPlatformViews(_ into: inout [NSView]) { into.append(view) }
  override func hitsContent(_ point: CGPoint) -> Bool { return frame._contains(point) }
  /// The AppKit view takes the click where it is on top and its own hit
  /// testing finds something (the hosting view then hands it the event).
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    let v = view
    let found = MainActor.assumeIsolated { () -> Bool in
      !v.isHidden && v.hitTest(NSMakePoint(point.x, point.y)) != nil
    }
    return found ? self : nil
  }
  /// Drawn here, in SwiftUI's order, rather than after all of the host's
  /// own drawing (see NSHostingView._bn_drawsOwnSubviews).
  override func draw(_ context: CGContext) {
    let v = view
    MainActor.assumeIsolated { _drawAppKitView(v, context) }
  }
}
