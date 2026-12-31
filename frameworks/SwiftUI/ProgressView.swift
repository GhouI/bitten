// ProgressView and its styles.

import CoreGraphics

public struct ProgressView<Label: View, CurrentValueLabel: View>: View {
  let fraction: Double?
  let label: Label?
  internal init(fraction: Double?, label: Label? = nil) {
    self.fraction = fraction
    self.label = label
  }
  public typealias Body = Never
  public var body: Never { return fatalError("ProgressView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ProgressView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let progress = _ProgressNode(fraction: v.fraction, environment: inputs.environment)
    guard let label = v.label, !inputs.environment._labelsHidden else { return _ViewOutputs(progress) }
    // The label is over a bar, and under a spinner.
    let text = _makeNode(label, inputs: inputs.named("label"))
    let bar = v.fraction != nil
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: bar ? .leading : .center, spacing: 4, environment: inputs.environment,
                                   children: bar ? [text, progress] : [progress, text]))
  }
}
extension ProgressView where CurrentValueLabel == EmptyView {
  public init() where Label == EmptyView { self.init(fraction: nil) }
  public init(@ViewBuilder label: () -> Label) { self.init(fraction: nil, label: label()) }
  public init(_ titleKey: LocalizedStringKey) where Label == Text { self.init(fraction: nil, label: Text(titleKey)) }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S) where Label == Text { self.init(fraction: nil, label: Text(title)) }
}
extension ProgressView {
  public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0, @ViewBuilder label: () -> Label) where CurrentValueLabel == EmptyView {
    self.init(fraction: value.map { total > 0 ? Double($0 / total) : 0 }, label: label())
  }
  public init<S: StringProtocol, V: BinaryFloatingPoint>(_ title: S, value: V?, total: V = 1.0) where Label == Text, CurrentValueLabel == EmptyView {
    self.init(value: value, total: total) { Text(title) }
  }
  public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0) where Label == EmptyView, CurrentValueLabel == EmptyView {
    self.init(fraction: value.map { total > 0 ? Double($0 / total) : 0 })
  }
}
internal final class _ProgressNode: _ViewNode {
  let fraction: Double?
  init(fraction: Double?, environment: EnvironmentValues) {
    self.fraction = fraction
    super.init(environment: environment)
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    return fraction == nil ? CGSize(width: 20, height: 20) : CGSize(width: proposal.width ?? 160, height: 6)
  }
  override func draw(_ context: CGContext) {
    if let f = fraction {
      _Paint(r: 0, g: 0, b: 0, a: 0.1).fill(CGPathCreateWithRoundedRect(frame, 3, 3, nil), in: context)
      let done = CGRect(_x: frame._minX, y: frame._minY, width: frame._width * CGFloat(max(0, min(1, f))), height: frame._height)
      Color.accentColor.resolve(in: environment).paint.fill(CGPathCreateWithRoundedRect(done, 3, 3, nil), in: context)
    } else {
      _Paint(r: 0, g: 0, b: 0, a: 0.3).stroke(CGPathCreateWithEllipseInRect(frame._insetBy(3), nil), in: context, width: 2)
    }
  }
}
public struct CircularProgressViewStyle: ProgressViewStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return EmptyView() }
}
public struct LinearProgressViewStyle: ProgressViewStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return EmptyView() }
}
extension ProgressViewStyle where Self == CircularProgressViewStyle {
  public static var circular: CircularProgressViewStyle { return .init() }
}
extension ProgressViewStyle where Self == LinearProgressViewStyle { public static var linear: LinearProgressViewStyle { return .init() } }
extension View {
  public func progressViewStyle<S: ProgressViewStyle>(_ style: S) -> some View { return self }
}
