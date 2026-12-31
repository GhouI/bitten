// ProgressView.

import CoreGraphics
import Foundation

public struct ProgressView<Label: View, CurrentValueLabel: View>: View {
  let fraction: Double?
  let label: Label?
  let current: CurrentValueLabel?
  /// What it follows, instead of a fraction.
  var progress: Progress?
  internal init(fraction: Double?, label: Label? = nil, current: CurrentValueLabel? = nil) {
    self.fraction = fraction
    self.label = label
    self.current = current
  }
  public typealias Body = Never
  public var body: Never { return fatalError("ProgressView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ProgressView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    var fraction = v.fraction
    if let p = v.progress {
      inputs.base.context.store(inputs.base.path + "#progress") { _ProgressFollower() }.follow(p, inputs.base.context)
      fraction = p.isIndeterminate ? nil : p.fractionCompleted
    }
    if let o = inputs._styled(ProgressViewStyleConfiguration(fractionCompleted: fraction, label: v.label.map { .init(make: _part($0)) },
                                                             currentValueLabel: v.current.map { .init(make: _part($0)) })) { return o }
    let look = inputs.environment._progressStyle
    let bar = look == .linear || (look == .automatic && fraction != nil)
    let progress = _ProgressNode(fraction: fraction, isBar: bar, environment: inputs.environment)
    if inputs.environment._labelsHidden { return _ViewOutputs(progress) }
    // The label is over a bar, and under a spinner; the current value is last.
    let text = v.label.map { [_makeNode($0, inputs: inputs.named("label"))] } ?? []
    var small = inputs.named("current")
    small.environment.font = .caption
    small.environment._foregroundStyle = AnyShapeStyle(HierarchicalShapeStyle.secondary)
    let now = v.current.map { [_makeNode($0, inputs: small)] } ?? []
    if text.isEmpty && now.isEmpty { return _ViewOutputs(progress) }
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: bar ? .leading : .center, spacing: 4, environment: inputs.environment,
                                   children: (bar ? text + [progress] : [progress] + text) + now))
  }
}
/// Has the view built again as a Progress goes on.
private final class _ProgressFollower: _PrunableState {
  private var progress: Progress?
  private var watch: [NSKeyValueObservation] = []
  func follow(_ p: Progress, _ context: _RenderContext) {
    if p === progress { return }
    progress = p
    let changed: @Sendable () -> Void = { [weak context] in context?.invalidate() }
    watch = [p.observe(\.fractionCompleted) { _, _ in changed() }, p.observe(\.isIndeterminate) { _, _ in changed() }]
  }
}
extension ProgressView where CurrentValueLabel == EmptyView {
  public init() where Label == EmptyView { self.init(fraction: nil) }
  public init(@ViewBuilder label: () -> Label) { self.init(fraction: nil, label: label()) }
  public init(_ titleKey: LocalizedStringKey) where Label == Text { self.init(fraction: nil, label: Text(titleKey)) }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S) where Label == Text { self.init(fraction: nil, label: Text(title)) }
}
private func _fraction<V: BinaryFloatingPoint>(_ value: V?, _ total: V) -> Double? { return value.map { total > 0 ? Double($0 / total) : 0 } }
extension ProgressView {
  public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0) where Label == EmptyView, CurrentValueLabel == EmptyView {
    self.init(fraction: _fraction(value, total))
  }
  public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0, @ViewBuilder label: () -> Label) where CurrentValueLabel == EmptyView {
    self.init(fraction: _fraction(value, total), label: label())
  }
  public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0, @ViewBuilder label: () -> Label,
                                      @ViewBuilder currentValueLabel: () -> CurrentValueLabel) {
    self.init(fraction: _fraction(value, total), label: label(), current: currentValueLabel())
  }
  public init<V: BinaryFloatingPoint>(_ titleKey: LocalizedStringKey, value: V?, total: V = 1.0) where Label == Text, CurrentValueLabel == EmptyView {
    self.init(fraction: _fraction(value, total), label: Text(titleKey))
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V: BinaryFloatingPoint>(_ title: S, value: V?, total: V = 1.0) where Label == Text, CurrentValueLabel == EmptyView {
    self.init(fraction: _fraction(value, total), label: Text(title))
  }
  public init(_ progress: Progress) where Label == EmptyView, CurrentValueLabel == EmptyView {
    self.init(fraction: nil)
    self.progress = progress
  }
}
internal final class _ProgressNode: _ViewNode {
  let fraction: Double?, isBar: Bool
  init(fraction: Double?, isBar: Bool, environment: EnvironmentValues) {
    self.fraction = fraction.map { max(0, min(1, $0)) }
    self.isBar = isBar
    super.init(environment: environment)
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    return isBar ? CGSize(width: proposal.width ?? 160, height: 6) : CGSize(width: 20, height: 20)
  }
  override func draw(_ context: CGContext) {
    let accent = (environment.tintColor ?? .accentColor).resolve(in: environment).paint, rest = Color.primary.opacity(0.1).resolve(in: environment).paint
    if isBar {
      rest.fill(CGPathCreateWithRoundedRect(frame, 3, 3, nil), in: context)
      guard let f = fraction else { return }
      let done = CGRect(_x: frame._minX, y: frame._minY, width: frame._width * CGFloat(f), height: frame._height)
      accent.fill(CGPathCreateWithRoundedRect(done, 3, 3, nil), in: context)
    } else if let f = fraction {
      rest.stroke(CGPathCreateWithEllipseInRect(frame._insetBy(3), nil), in: context, width: 3)
      let arc = CGPathCreateMutable()
      CGPathAddArc(arc, nil, frame._midX, frame._midY, frame._width / 2 - 3, -.pi / 2, -.pi / 2 + 2 * .pi * CGFloat(f), false)
      accent.stroke(arc, in: context, width: 3)
    } else {
      Color.primary.opacity(0.3).resolve(in: environment).paint.stroke(CGPathCreateWithEllipseInRect(frame._insetBy(3), nil), in: context, width: 2)
    }
  }
}
