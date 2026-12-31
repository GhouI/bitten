// HSplitView and VSplitView: panes beside each other, with a divider between
// each two that the user can drag.

import AppKit
import CoreGraphics

public struct HSplitView<Content: View>: View {
  let content: Content
  public init(@ViewBuilder content: () -> Content) { self.content = content() }
  public typealias Body = Never
  public var body: Never { return fatalError("HSplitView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<HSplitView>, inputs: _ViewInputs) -> _ViewOutputs {
    return _ViewOutputs(_makeSplit(view.value.content, axis: .horizontal, inputs: inputs))
  }
}

public struct VSplitView<Content: View>: View {
  let content: Content
  public init(@ViewBuilder content: () -> Content) { self.content = content() }
  public typealias Body = Never
  public var body: Never { return fatalError("VSplitView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<VSplitView>, inputs: _ViewInputs) -> _ViewOutputs {
    return _ViewOutputs(_makeSplit(view.value.content, axis: .vertical, inputs: inputs))
  }
}

private func _makeSplit<V: View>(_ content: V, axis: Axis, inputs: _ViewInputs) -> _ViewNode {
  let context = inputs.base.context
  let sizes = context.store(inputs.base.path + "#split") { _SplitSizes() }
  let split = _SplitNode(axis: axis, sizes: sizes, environment: inputs.environment,
                         children: _makeNodes(content, inputs: inputs.named("panes")))
  split.changed = { [weak context] in context?.invalidate() }
  return split
}

/// The panes' lengths as the user left them; none until a divider is dragged.
internal final class _SplitSizes: _PrunableState {
  var lengths: [CGFloat] = []
}

internal final class _SplitNode: _ViewNode {
  let axis: Axis
  let sizes: _SplitSizes
  var changed: () -> Void = {}
  /// The divider under the press, and the lengths before it moved.
  private var dragged: (divider: Int, lengths: [CGFloat])?
  private static let thickness: CGFloat = 1
  /// How far from its line a divider is still taken.
  private static let reach: CGFloat = 3

  init(axis: Axis, sizes: _SplitSizes, environment: EnvironmentValues, children: [_ViewNode]) {
    self.axis = axis
    self.sizes = sizes
    super.init(environment: environment, children: children)
  }

  private func main(_ s: CGSize) -> CGFloat { return axis == .horizontal ? s.width : s.height }
  private func cross(_ s: CGSize) -> CGFloat { return axis == .horizontal ? s.height : s.width }
  private func size(_ m: CGFloat, _ c: CGFloat) -> CGSize {
    return axis == .horizontal ? CGSize(width: m, height: c) : CGSize(width: c, height: m)
  }
  private func offer(_ m: CGFloat?, _ c: CGFloat?) -> ProposedViewSize {
    return axis == .horizontal ? ProposedViewSize(width: m, height: c) : ProposedViewSize(width: c, height: m)
  }
  private var dividers: CGFloat { return _SplitNode.thickness * CGFloat(max(0, children.count - 1)) }

  /// The panes' lengths in `total`: the user's, or else each pane's ideal,
  /// within what the panes accept, with what is over or short made up by
  /// the panes that can, the last first.
  private func lengths(in total: CGFloat, cross c: CGFloat) -> [CGFloat] {
    let room = max(0, total - dividers)
    let least = children.map { main($0.measure(offer(0, c))) }
    let most = children.map { main($0.measure(offer(1e6, c))) }
    var out = sizes.lengths.count == children.count ? sizes.lengths : children.map { main($0.measure(offer(nil, c))) }
    for i in out.indices { out[i] = min(max(out[i], least[i]), max(least[i], most[i])) }
    var over = room - out.reduce(0, +)
    for i in out.indices.reversed() where over != 0 {
      let new = min(max(out[i] + over, least[i]), max(least[i], most[i]))
      over -= new - out[i]
      out[i] = new
    }
    return out
  }

  /// A split view takes all it is offered.
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    let m = axis == .horizontal ? proposal.width : proposal.height
    let c = axis == .horizontal ? proposal.height : proposal.width
    if let m = m, let c = c { return size(m, c) }
    let ideal = children.map { $0.measure(offer(nil, c)) }
    return size(m ?? ideal.reduce(dividers) { $0 + main($1) }, c ?? ideal.reduce(0) { max($0, cross($1)) })
  }

  override func place(in rect: CGRect) {
    frame = rect
    let c = cross(rect.size)
    var at: CGFloat = 0
    for (child, length) in zip(children, lengths(in: main(rect.size), cross: c)) {
      // Each pane has its length; what does not fill it is centred there.
      let want = child.measure(offer(length, c))
      let w = min(want.width, axis == .horizontal ? length : c), h = min(want.height, axis == .horizontal ? c : length)
      let pane = axis == .horizontal ? CGRect(_x: rect._minX + at, y: rect._minY, width: length, height: c)
                                     : CGRect(_x: rect._minX, y: rect._minY + at, width: c, height: length)
      child.place(in: CGRect(_x: pane._minX + (pane._width - w) / 2, y: pane._minY + (pane._height - h) / 2, width: w, height: h))
      at += length + _SplitNode.thickness
    }
  }

  /// Where each divider's line begins, along the axis from this view's edge.
  private func lines() -> [CGFloat] {
    var at: CGFloat = 0
    return lengths(in: main(frame.size), cross: cross(frame.size)).dropLast().map { length in
      at += length + _SplitNode.thickness
      return at - _SplitNode.thickness
    }
  }
  private func along(_ p: CGPoint) -> CGFloat { return axis == .horizontal ? p.x - frame._minX : p.y - frame._minY }
  private func divider(at p: CGPoint) -> Int? {
    let x = along(p)
    return lines().firstIndex { x >= $0 - _SplitNode.reach && x < $0 + _SplitNode.thickness + _SplitNode.reach }
  }

  override func draw(_ context: CGContext) {
    super.draw(context)
    for line in lines() {
      let r = axis == .horizontal ? CGRect(_x: frame._minX + line, y: frame._minY, width: _SplitNode.thickness, height: frame._height)
                                  : CGRect(_x: frame._minX, y: frame._minY + line, width: frame._width, height: _SplitNode.thickness)
      _Paint(r: 0, g: 0, b: 0, a: 0.1).fill(CGPathCreateWithRect(r, nil), in: context)
    }
  }

  /// The dividers take the mouse before the panes they touch.
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    return divider(at: point) != nil ? self : super.hit(point)
  }
  override func press(at point: CGPoint) {
    dragged = divider(at: point).map { ($0, lengths(in: main(frame.size), cross: cross(frame.size))) }
  }
  override func drag(from start: CGPoint, to point: CGPoint, ended: Bool) -> Bool {
    guard let (i, before) = dragged else { return false }
    let c = cross(frame.size)
    // What the panes on one side gain those on the other lose, the ones
    // nearest the divider first, each within what it accepts.
    let least = children.map { main($0.measure(offer(0, c))) }
    let most = children.map { main($0.measure(offer(1e6, c))) }
    let wanted = along(point) - along(start)
    func room(_ n: Int, _ grows: Bool) -> CGFloat { return max(0, grows ? most[n] - before[n] : before[n] - least[n]) }
    let left = Array((0...i).reversed()), right = Array((i + 1)..<before.count)
    var now = before
    let moved = min(Swift.abs(wanted), left.reduce(0) { $0 + room($1, wanted > 0) }, right.reduce(0) { $0 + room($1, wanted < 0) })
    for (panes, grows) in [(left, wanted > 0), (right, wanted < 0)] {
      var rest = moved
      for n in panes {
        let d = min(rest, room(n, grows))
        now[n] += grows ? d : -d
        rest -= d
      }
    }
    sizes.lengths = now
    place(in: frame)
    if ended { dragged = nil }
    changed()
    return true
  }
}
