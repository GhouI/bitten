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
    var inside = inputs.named("content")
    let nested = inputs.environment._scrollIndicators.nested(in: v.axes)
    if nested != inputs.environment._scrollIndicators { inside.environment._scrollIndicators = nested }
    let content = _makeNode(v.content, inputs: inside)
    return _ViewOutputs(_ScrollNode(axes: v.axes, key: inputs.base.path + "#scroll", context: inputs.base.context,
                                    content: content, environment: inputs.environment, showsIndicators: v.showsIndicators))
  }
}

/// Scroll offsets survive rebuilds, by position.
final class _ScrollState: _PrunableState {
  var offset = CGPoint(x: 0, y: 0)
  /// The content and frame sizes at the last placement (nil before the first).
  var placed: (content: CGSize, frame: CGSize)? = nil
  func clamp() {
    guard let (content, frame) = placed else { return }
    offset.x = max(0, min(offset.x, content.width - frame.width))
    offset.y = max(0, min(offset.y, content.height - frame.height))
  }
  /// A page keeps a little of the last one in sight, as NSScrollView's does.
  static func page(_ shown: CGFloat) -> CGFloat { return max(min(10, shown), shown - 10) }
}

/// Content laid out at its ideal size along the scrolling axes, clipped to
/// the frame and moved by the offset; the wheel scrolls it.
internal final class _ScrollNode: _ViewNode {
  let axes: Axis.Set
  let state: _ScrollState
  weak var context: _RenderContext?
  let bars: _ScrollBars
  let showsIndicators: Bool
  /// The frame, without the room that legacy scroll bars take.
  var shown = CGRect(x: 0, y: 0, width: 0, height: 0)
  /// The scroll bars there are now, over the content.
  var barNodes: [_PlatformViewNode] = []
  init(axes: Axis.Set, key: String, context: _RenderContext, content: _ViewNode, environment: EnvironmentValues,
       showsIndicators: Bool = true) {
    self.axes = axes
    self.context = context
    self.showsIndicators = showsIndicators
    let state = context.store(key) { _ScrollState() }
    self.state = state
    let name = key + "-bars"
    bars = context.store(name) { _ScrollBars(state: state, context: context) }
    super.init(environment: environment, children: [content])
    context.lifecycle(name, appear: nil, disappear: { [weak context, weak bars] in
      guard let context = context, let bars = bars, !context.isLive(name), context.storage[name] === bars else { return }
      context.storage[name] = nil
      MainActor.assumeIsolated { bars.remove() }
    })
  }
  /// Whether there is a bar along `axis` when there is more to see. As on
  /// macOS, only `never` takes away the bars that a user has to have: the
  /// legacy ones.
  func wantsBar(_ axis: Axis, _ style: NSScrollerStyle) -> Bool {
    guard axes.contains(axis == .vertical ? .vertical : .horizontal), context?.hostView != nil else { return false }
    var v = axis == .vertical ? environment._scrollIndicators.vertical : environment._scrollIndicators.horizontal
    if v == .automatic && !showsIndicators { v = .hidden }
    return v == .hidden ? style == .legacy : v != .never
  }
  func placeBars(_ style: NSScrollerStyle, _ vertical: Bool, _ horizontal: Bool) {
    barNodes = []
    guard let context = context else { return }
    MainActor.assumeIsolated {
      if !vertical { bars.vertical?.isHidden = true }
      if !horizontal { bars.horizontal?.isHidden = true }
      let m = environment._scrollIndicators.margins, both = vertical && horizontal
      let w = NSScroller.scrollerWidth(for: .regular, scrollerStyle: style)
      @MainActor func add(_ axis: Axis, _ value: CGFloat, _ part: CGFloat, _ rect: CGRect) {
        let s = bars.scroller(axis)
        s.isHidden = false
        s.scrollerStyle = style
        s.knobProportion = part
        s.doubleValue = Double(value)
        let node = _PlatformViewNode(view: s, context: context, sizer: { _ in nil }, environment: EnvironmentValues())
        node.place(in: rect)
        barNodes.append(node)
      }
      if vertical {
        let room = contentSize.height - shown._height
        add(.vertical, room > 0 ? state.offset.y / room : 0, shown._height / max(contentSize.height, 1),
            CGRect(x: frame._maxX - w - m.trailing, y: frame._minY + m.top, width: w,
                   height: max(0, frame._height - (both ? w : 0) - m.top - m.bottom)))
      }
      if horizontal {
        let room = contentSize.width - shown._width
        add(.horizontal, room > 0 ? state.offset.x / room : 0, shown._width / max(contentSize.width, 1),
            CGRect(x: frame._minX + m.leading, y: frame._maxY - w - m.bottom,
                   width: max(0, frame._width - (both ? w : 0) - m.leading - m.trailing), height: w))
      }
      bars.revealWhenNew(environment._scrollIndicators)
    }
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
    let whole = rect, style = NSScroller.preferredScrollerStyle
    let mayV = wantsBar(.vertical, style), mayH = wantsBar(.horizontal, style)
    var rect = rect
    var s = children[0].measure(contentProposal(rect.size))
    var tall = mayV && s.height > rect._height + 0.01, wide = mayH && s.width > rect._width + 0.01
    if style == .legacy {
      // One bar's room may leave too little for the content the other way.
      let w = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
      for _ in 0..<2 where tall || wide {
        rect.size = CGSize(width: max(0, whole._width - (tall ? w : 0)), height: max(0, whole._height - (wide ? w : 0)))
        s = children[0].measure(contentProposal(rect.size))
        tall = tall || (mayV && s.height > rect._height + 0.01)
        wide = wide || (mayH && s.width > rect._width + 0.01)
      }
      rect.size = CGSize(width: max(0, whole._width - (tall ? w : 0)), height: max(0, whole._height - (wide ? w : 0)))
    }
    shown = rect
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
    state.clamp()
    // Content shorter than the view sits where the alignment anchor says.
    var origin = CGPoint(x: rect._minX - state.offset.x, y: rect._minY - state.offset.y)
    if let a = anchors.alignment {
      if axes.contains(.vertical) && contentSize.height < rect._height { origin.y += (rect._height - contentSize.height) * a.y }
    }
    children[0].place(in: CGRect(origin: origin, size: CGSize(width: max(contentSize.width, rect._width), height: contentSize.height)))
    placeBars(style, tall, wide)
  }
  override func draw(_ context: CGContext) {
    CGContextSaveGState(context)
    CGContextClipToRect(context, shown)
    let saved = _bn_drawVisible
    _bn_drawVisible = saved.map { $0.intersection(shown) } ?? shown
    children[0].draw(context)
    _bn_drawVisible = saved
    CGContextRestoreGState(context)
    for b in barNodes { b.draw(context) }
  }
  override func collectPlatformViews(_ into: inout [NSView]) {
    super.collectPlatformViews(&into)
    for b in barNodes { b.collectPlatformViews(&into) }
  }
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    for b in barNodes { if let h = b.hit(point) { return h } }
    return shown._contains(point) ? children[0].hit(point) : nil
  }
  /// Hover inside the scrolled content: only where the view shows it (the
  /// content's frames already carry the scroll offset; what is scrolled
  /// out of view is clipped, so the pointer is not over it).
  override func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode, CGPoint)]) {
    guard shown._contains(point) else { return }
    super.collectHover(point, path: path, into: &into)
  }
  override func scroll(at point: CGPoint, dx: CGFloat, dy: CGFloat) -> Bool {
    guard frame._contains(point) else { return false }
    if children[0].scroll(at: point, dx: dx, dy: dy) { return true }
    return move(axes.contains(.horizontal) ? -dx : 0, axes.contains(.vertical) ? -dy : 0)
  }
  /// By the user; true when it went anywhere.
  func move(_ dx: CGFloat, _ dy: CGFloat) -> Bool {
    let before = state.offset
    state.offset.x += dx
    state.offset.y += dy
    state.clamp()
    guard before.x != state.offset.x || before.y != state.offset.y else { return false }
    context?.lastScrolled = state
    MainActor.assumeIsolated { bars.reveal() }
    return true
  }
  /// Page Up, Page Down, Home and End, for the scroll view used last.
  override func key(_ characters: String, keyCode: UInt16) -> Bool {
    if super.key(characters, keyCode: keyCode) { return true }
    guard axes.contains(.vertical), contentSize.height > shown._height, _KeyboardFocus.modifiers.isEmpty,
          context?.lastScrolled == nil || context?.lastScrolled === state else { return false }
    let page = _ScrollState.page(shown._height)
    switch keyCode {
    case 116: _ = move(0, -page)
    case 121: _ = move(0, page)
    case 115: _ = move(0, -contentSize.height)
    case 119: _ = move(0, contentSize.height)
    default: return false
    }
    MainActor.assumeIsolated { (context?.hostView as? _HostingViewBase)?._bn_scrolled() }
    return true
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
