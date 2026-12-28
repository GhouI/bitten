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
  override func hitsContent(_ point: CGPoint) -> Bool { return frame._contains(point) }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    // In a vertical stack a divider is offered a width; in a horizontal
    // one, a height.
    if let w = proposal.width, proposal.height == nil { return CGSize(width: w, height: 1) }
    if let h = proposal.height, proposal.width == nil { return CGSize(width: 1, height: h) }
    return CGSize(width: proposal.width ?? 1, height: 1)
  }
  override func draw(_ context: CGContext) {
    _Paint(r: 0, g: 0, b: 0, a: 0.1).fill(CGPathCreateWithRect(frame, nil), in: context)
  }
}
