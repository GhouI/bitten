// Divider.

import CoreGraphics

public struct Divider: View {
  public init() {}
  public typealias Body = Never
  public var body: Never { fatalError("Divider has no body") }
  public static func _makeView(view: _GraphValue<Divider>, inputs: _ViewInputs) -> _ViewOutputs {
    return _ViewOutputs(_DividerNode(environment: inputs.environment))
  }
}

/// A one-point line across the stack it is in (either direction).
internal final class _DividerNode: _ViewNode {
  /// Across a horizontal stack: the line is upright.
  var isUpright = false
  /// Turns the dividers directly in a horizontal stack, or in what modifiers
  /// wrap around them there; those in a container of their own are not its.
  static func turn(_ nodes: [_ViewNode]) {
    for n in nodes {
      if let d = n as? _DividerNode { d.isUpright = true } else if !(n is _StackNode || n is _ScrollNode) { turn(n.children) }
    }
  }
  override func hitsContent(_ point: CGPoint) -> Bool { return frame._contains(point) }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    if isUpright { return CGSize(width: 1, height: proposal.height ?? 1) }
    return CGSize(width: proposal.width ?? 1, height: 1)
  }
  override func draw(_ context: CGContext) {
    _Paint(r: 0, g: 0, b: 0, a: 0.1).fill(CGPathCreateWithRect(frame, nil), in: context)
  }
}
