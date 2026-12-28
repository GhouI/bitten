// List, ScrollView and ScrollViewReader.

import CoreGraphics

public struct List<SelectionValue: Hashable, Content: View>: View {
  let content: Content
  public typealias Body = Never
  public var body: Never { return fatalError("List has no body") }
  nonisolated public static func _makeView(view: _GraphValue<List>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let rows = _makeNodes(v.content, inputs: inputs.named("rows"))
    var children: [_ViewNode] = []
    for (i, r) in rows.enumerated() {
      if i > 0 { children.append(_DividerNode(environment: inputs.environment)) }
      children.append(_PaddingNode(insets: EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8),
                                   environment: inputs.environment, children: [r]))
    }
    let stack = _StackNode(axis: .vertical, alignment: Alignment(horizontal: .leading, vertical: .center), spacing: 0,
                           environment: inputs.environment, children: children)
    return _ViewOutputs(_ScrollNode(axes: .vertical, key: inputs.base.path + "#scroll", context: inputs.base.context,
                                    content: _FillWidthNode(content: stack, environment: inputs.environment),
                                    environment: inputs.environment))
  }
}
extension List where SelectionValue == Never {
  public init(@ViewBuilder content: () -> Content) { self.content = content() }
}
extension List {
  public init(selection: Binding<SelectionValue?>?, @ViewBuilder content: () -> Content) { self.content = content() }
  public init(selection: Binding<Set<SelectionValue>>?, @ViewBuilder content: () -> Content) { self.content = content() }
}

/// Lays its content out at its own width (proposed), leading-aligned.
internal final class _FillWidthNode: _ViewNode {
  init(content: _ViewNode, environment: EnvironmentValues) { super.init(environment: environment, children: [content]) }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    let s = children[0].measure(ProposedViewSize(width: proposal.width, height: nil))
    return CGSize(width: proposal.width ?? s.width, height: s.height)
  }
  override func place(in rect: CGRect) {
    frame = rect
    let s = children[0].measure(ProposedViewSize(width: rect._width, height: nil))
    children[0].place(in: CGRect(origin: rect.origin, size: CGSize(width: rect._width, height: s.height)))
  }
}

public struct ScrollView<Content: View>: View {
  public var content: Content
  public var axes: Axis.Set
  public var showsIndicators: Bool
  public init(_ axes: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> Content) {
    self.axes = axes
    self.showsIndicators = showsIndicators
    self.content = content()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("ScrollView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ScrollView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let content = _makeNode(v.content, inputs: inputs.named("content"))
    return _ViewOutputs(_ScrollNode(axes: v.axes, key: inputs.base.path + "#scroll", context: inputs.base.context,
                                    content: content, environment: inputs.environment))
  }
}

/// Scroll offsets survive rebuilds, by position.
final class _ScrollState: _PrunableState {
  var offset = CGPoint(x: 0, y: 0)
  /// The content and frame sizes at the last placement (nil before the first).
  var placed: (content: CGSize, frame: CGSize)? = nil
}

/// Content laid out at its ideal size along the scrolling axes, clipped to
/// the frame and moved by the offset; the wheel scrolls it.
internal final class _ScrollNode: _ViewNode {
  let axes: Axis.Set
  let state: _ScrollState
  init(axes: Axis.Set, key: String, context: _RenderContext, content: _ViewNode, environment: EnvironmentValues) {
    self.axes = axes
    state = context.store(key) { _ScrollState() }
    super.init(environment: environment, children: [content])
  }
  var contentSize = CGSize(width: 0, height: 0)
  func contentProposal(_ size: CGSize) -> ProposedViewSize {
    return ProposedViewSize(width: axes.contains(.horizontal) ? nil : size.width,
                            height: axes.contains(.vertical) ? nil : size.height)
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    let s = children[0].measure(contentProposal(proposal.replacingUnspecifiedDimensions()))
    return CGSize(width: proposal.width ?? s.width, height: proposal.height ?? s.height)
  }
  override func place(in rect: CGRect) {
    frame = rect
    let s = children[0].measure(contentProposal(rect.size))
    contentSize = CGSize(width: max(s.width, axes.contains(.horizontal) ? 0 : rect._width), height: s.height)
    let anchors = environment._scrollAnchors
    let room = CGSize(width: max(0, contentSize.width - rect._width), height: max(0, contentSize.height - rect._height))
    func anchored(_ a: UnitPoint) -> CGPoint { return CGPoint(x: room.width * a.x, y: room.height * a.y) }
    if let last = state.placed {
      // Content that grows (or a frame that changes) keeps a view that was
      // at its anchor there: a log scrolled to the bottom follows new lines.
      if let a = anchors.sizeChanges, last.content != contentSize || last.frame != rect.size {
        let lastRoom = CGSize(width: max(0, last.content.width - last.frame.width),
                              height: max(0, last.content.height - last.frame.height))
        let was = CGPoint(x: lastRoom.width * a.x, y: lastRoom.height * a.y)
        let now = anchored(a)
        if abs(state.offset.x - was.x) < 1 { state.offset.x = now.x }
        if abs(state.offset.y - was.y) < 1 { state.offset.y = now.y }
      }
    } else if let a = anchors.initial {
      state.offset = anchored(a)
    }
    state.placed = (contentSize, rect.size)
    clamp()
    // Content shorter than the view sits where the alignment anchor says.
    var origin = CGPoint(x: rect._minX - state.offset.x, y: rect._minY - state.offset.y)
    if let a = anchors.alignment {
      if axes.contains(.vertical) && contentSize.height < rect._height { origin.y += (rect._height - contentSize.height) * a.y }
    }
    children[0].place(in: CGRect(origin: origin, size: CGSize(width: max(contentSize.width, rect._width), height: contentSize.height)))
  }
  func clamp() {
    state.offset.x = max(0, min(state.offset.x, contentSize.width - frame._width))
    state.offset.y = max(0, min(state.offset.y, contentSize.height - frame._height))
  }
  override func draw(_ context: CGContext) {
    CGContextSaveGState(context)
    CGContextClipToRect(context, frame)
    let saved = _bn_drawVisible
    _bn_drawVisible = saved.map { $0.intersection(frame) } ?? frame
    children[0].draw(context)
    _bn_drawVisible = saved
    CGContextRestoreGState(context)
  }
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    return children[0].hit(point)
  }
  /// Hover inside the scrolled content: only where the view shows it (the
  /// content's frames already carry the scroll offset; what is scrolled
  /// out of view is clipped, so the pointer is not over it).
  override func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode, CGPoint)]) {
    guard frame._contains(point) else { return }
    super.collectHover(point, path: path, into: &into)
  }
  override func scroll(at point: CGPoint, dx: CGFloat, dy: CGFloat) -> Bool {
    guard frame._contains(point) else { return false }
    if children[0].scroll(at: point, dx: dx, dy: dy) { return true }
    let before = state.offset
    if axes.contains(.vertical) { state.offset.y -= dy }
    if axes.contains(.horizontal) { state.offset.x -= dx }
    clamp()
    return before.x != state.offset.x || before.y != state.offset.y
  }
}

public struct ScrollViewProxy {
  public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {}
}
@frozen
public struct ScrollViewReader<Content: View>: View {
  public var content: (ScrollViewProxy) -> Content
  public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) { self.content = content }
  public typealias Body = Never
  public var body: Never { return fatalError("ScrollViewReader has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ScrollViewReader>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return _ViewOutputs(_makeNode(v.content(ScrollViewProxy()), inputs: inputs.named("reader")))
  }
}
