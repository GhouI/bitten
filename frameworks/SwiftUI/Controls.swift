// Toggle, Slider and Stepper.

import CoreGraphics

/// A node that handles clicks itself (with the click point).
internal class _ControlNode: _ViewNode {
  var onTap: ((CGPoint) -> Void)?
  var onDrag: ((CGPoint, CGPoint, Bool) -> Void)?
  override var handlesTaps: Bool { return environment.isEnabled && (onTap != nil || onDrag != nil) }
  /// Controls and gestures inside take the click first, as in SwiftUI (a
  /// container's tap gesture does not swallow its buttons' clicks).
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    if let inner = super.hit(point), inner !== self { return inner }
    guard handlesTaps else { return nil }
    // A control drawing itself takes its frame; a gesture on content takes
    // only the points where that content draws (or has a content shape).
    if children.isEmpty { return self }
    return children.contains { $0.hitsContent(point) } ? self : nil
  }
  var tapPoint = CGPoint(x: 0, y: 0)
  override func tap() { onTap?(tapPoint) }
  override func press(at p: CGPoint) { tapPoint = p }
  override func drag(from start: CGPoint, to p: CGPoint, ended: Bool) -> Bool {
    guard let d = onDrag else { return false }
    d(start, p, ended)
    return true
  }
}

public struct Toggle<Label: View>: View {
  let isOn: Binding<Bool>
  let label: Label
  public init(isOn: Binding<Bool>, @ViewBuilder label: () -> Label) {
    self.isOn = isOn
    self.label = label()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("Toggle has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Toggle>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    if let o = inputs._styled(ToggleStyleConfiguration(label: .init(make: _part(v.label)), isOn: v.isOn, isMixed: false)) { return o }
    let on = v.isOn.wrappedValue
    if inputs.environment._toggleStyle == .button {
      let binding = v.isOn
      var label = inputs.named("label")
      if on { label.environment._foregroundStyle = AnyShapeStyle(Color.white) }
      let button = _ButtonNode(label: _makeLabelNode(v.label, inputs: label), action: { binding.wrappedValue.toggle() },
                               style: on ? .prominent : .bordered, environment: inputs.environment)
      button.menuItems = { [unowned button] in _toggleItems(button, binding) }
      return _ViewOutputs(button)
    }
    let isSwitch = inputs.environment._toggleStyle == .switch
    let mark = _ControlNode(environment: inputs.environment, children: [
      _ToggleMarkNode(on: on, isSwitch: isSwitch, environment: inputs.environment),
    ])
    let sized = _FrameNode(minW: isSwitch ? 32 : 14, idealW: isSwitch ? 32 : 14, maxW: isSwitch ? 32 : 14,
                           minH: isSwitch ? 16 : 14, idealH: isSwitch ? 16 : 14, maxH: isSwitch ? 16 : 14, alignment: .center, environment: inputs.environment, children: [mark])
    let binding = v.isOn
    let row = _ControlNode(environment: inputs.environment, children: [
      _StackNode(axis: .horizontal, alignment: .center, spacing: 6, environment: inputs.environment,
                 children: inputs.environment._labelsHidden ? [sized]
                   : isSwitch ? [_makeNode(v.label, inputs: inputs.named("label")),
                                 _SpacerNode(minLength: 8, environment: inputs.environment), sized]
                              : [sized, _makeNode(v.label, inputs: inputs.named("label"))]),
    ])
    row.onTap = { _ in binding.wrappedValue.toggle() }
    row.menuItems = { [unowned row] in _toggleItems(row, binding) }
    return _ViewOutputs(row)
  }
}
/// A toggle in a menu.
private func _toggleItems(_ node: _ViewNode, _ isOn: Binding<Bool>) -> [_MenuItemEntry] {
  var e = _MenuItemEntry(title: node.menuTitle, action: { isOn.wrappedValue.toggle() }, shortcut: node.environment._keyboardShortcut)
  e.on = isOn.wrappedValue
  e.enabled = node.environment.isEnabled
  e.systemImage = node.menuSymbol
  return [e]
}
extension Toggle where Label == Text {
  public init(_ titleKey: LocalizedStringKey, isOn: Binding<Bool>) {
    self.init(isOn: isOn) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, isOn: Binding<Bool>) {
    self.init(isOn: isOn) { Text(title) }
  }
}
/// One toggle for several values: on when they all are, and it sets them all.
extension Toggle {
  public init<C: RandomAccessCollection>(sources: C, isOn: KeyPath<C.Element, Binding<Bool>>, @ViewBuilder label: () -> Label) {
    let all = sources.map { $0[keyPath: isOn] }
    self.init(isOn: Binding(get: { !all.isEmpty && all.allSatisfy { $0.wrappedValue } }, set: { on in all.forEach { $0.wrappedValue = on } }),
              label: label)
  }
}
extension Toggle where Label == Text {
  public init<C: RandomAccessCollection>(_ titleKey: LocalizedStringKey, sources: C, isOn: KeyPath<C.Element, Binding<Bool>>) {
    self.init(sources: sources, isOn: isOn) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol, C: RandomAccessCollection>(_ title: S, sources: C, isOn: KeyPath<C.Element, Binding<Bool>>) {
    self.init(sources: sources, isOn: isOn) { Text(title) }
  }
}
/// A toggle's mark as macOS draws it: a switch is a track with a white
/// knob at the end it is set to; a checkbox is a box with a check when on.
internal final class _ToggleMarkNode: _ViewNode {
  let on: Bool, isSwitch: Bool
  init(on: Bool, isSwitch: Bool, environment: EnvironmentValues) {
    self.on = on
    self.isSwitch = isSwitch
    super.init(environment: environment)
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    return CGSize(width: proposal.width ?? (isSwitch ? 32 : 14), height: proposal.height ?? (isSwitch ? 16 : 14))
  }
  /// The switch or box it draws is what a click lands on.
  override func hitsContent(_ point: CGPoint) -> Bool { return frame._contains(point) }
  override func draw(_ context: CGContext) {
    let f = frame
    let accent = (environment.tintColor ?? .accentColor).resolve(in: environment).paint
    // Off: a grey track (switch) or a light box (checkbox), each with a
    // thin edge, as AppKit draws them in light and dark appearances.
    let dark = environment.colorScheme == .dark
    let off = dark ? _Paint(r: 0.32, g: 0.32, b: 0.33, a: 1) : _Paint(r: 0.82, g: 0.82, b: 0.83, a: 1)
    let edge = dark ? _Paint(r: 1, g: 1, b: 1, a: 0.12) : _Paint(r: 0, g: 0, b: 0, a: 0.14)
    if isSwitch {
      let r = f._height / 2
      (on ? accent : off).fill(CGPathCreateWithRoundedRect(f, r, r, nil), in: context)
      if !on { edge.stroke(CGPathCreateWithRoundedRect(f, r, r, nil), in: context, width: 0.5) }
      let d = f._height - 2
      let knob = CGRect(_x: on ? f._maxX - d - 1 : f._minX + 1, y: f._minY + 1, width: d, height: d)
      _Paint(r: 1, g: 1, b: 1, a: 1).fill(CGPathCreateWithEllipseInRect(knob, nil), in: context)
      _Paint(r: 0, g: 0, b: 0, a: 0.12).stroke(CGPathCreateWithEllipseInRect(knob, nil), in: context, width: 0.5)
    } else {
      let box = dark ? _Paint(r: 0.24, g: 0.24, b: 0.25, a: 1) : _Paint(r: 1, g: 1, b: 1, a: 1)
      (on ? accent : box).fill(CGPathCreateWithRoundedRect(f, 3, 3, nil), in: context)
      guard on else {
        let border = dark ? _Paint(r: 1, g: 1, b: 1, a: 0.25) : _Paint(r: 0, g: 0, b: 0, a: 0.28)
        border.stroke(CGPathCreateWithRoundedRect(f, 3, 3, nil), in: context, width: 0.75)
        return
      }
      let check = CGPathCreateMutable()
      CGPathMoveToPoint(check, nil, f._minX + f._width * 0.25, f._minY + f._height * 0.52)
      CGPathAddLineToPoint(check, nil, f._minX + f._width * 0.43, f._minY + f._height * 0.72)
      CGPathAddLineToPoint(check, nil, f._minX + f._width * 0.76, f._minY + f._height * 0.3)
      _Paint(r: 1, g: 1, b: 1, a: 1).stroke(check, in: context, width: 1.8)
    }
  }
}
public struct Slider<Label: View, ValueLabel: View>: View {
  let fraction: Double
  let set: (Double) -> Void
  let editing: (Bool) -> Void
  var label: Label?, minimum: ValueLabel?, maximum: ValueLabel?
  public typealias Body = Never
  public var body: Never { return fatalError("Slider has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Slider>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let node = _SliderNode(fraction: v.fraction, environment: inputs.environment)
    // (unowned: the node keeps these closures, which must not keep it)
    node.onDrag = { [unowned node] start, p, ended in
      let f = Double(max(0, min(1, (p.x - node.frame._minX) / max(1, node.frame._width))))
      if !ended { v.editing(true) }
      v.set(f)
      if ended { v.editing(false) }
    }
    node.onTap = { [unowned node] p in v.set(Double(max(0, min(1, (p.x - node.frame._minX) / max(1, node.frame._width))))) }
    // The label is before the track, with the ends' labels at the ends.
    var parts: [_ViewNode] = [node]
    func add<V: View>(_ view: V?, _ name: String, first: Bool) {
      guard let view, V.self != EmptyView.self else { return }
      parts.insert(_makeNode(view, inputs: inputs.named(name)), at: first ? 0 : parts.count)
    }
    add(v.minimum, "minimum", first: true)
    add(v.maximum, "maximum", first: false)
    if !inputs.environment._labelsHidden { add(v.label, "label", first: true) }
    if parts.count == 1 { return _ViewOutputs(node) }
    return _ViewOutputs(_StackNode(axis: .horizontal, alignment: .center, spacing: 8, environment: inputs.environment, children: parts))
  }
}
extension Slider {
  public init<V: BinaryFloatingPoint>(value: Binding<V>, in bounds: ClosedRange<V> = 0...1, step: V.Stride = 1,
                                      onEditingChanged: @escaping (Bool) -> Void = { _ in },
                                      minimumValueLabel: ValueLabel, maximumValueLabel: ValueLabel,
                                      @ViewBuilder label: () -> Label) where V.Stride: BinaryFloatingPoint {
    self.init(value: value, in: bounds, step: step, onEditingChanged: onEditingChanged)
    self.label = label()
    minimum = minimumValueLabel
    maximum = maximumValueLabel
  }
  public init<V: BinaryFloatingPoint>(value: Binding<V>, in bounds: ClosedRange<V> = 0...1, onEditingChanged: @escaping (Bool) -> Void = { _ in },
                                      minimumValueLabel: ValueLabel, maximumValueLabel: ValueLabel,
                                      @ViewBuilder label: () -> Label) where V.Stride: BinaryFloatingPoint {
    self.init(value: value, in: bounds, step: 0, onEditingChanged: onEditingChanged)
    self.label = label()
    minimum = minimumValueLabel
    maximum = maximumValueLabel
  }
  public init<V: BinaryFloatingPoint>(value: Binding<V>, in bounds: ClosedRange<V> = 0...1, step: V.Stride = 1,
                                      onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {
    let lo = Double(bounds.lowerBound), hi = Double(bounds.upperBound), st = Double(step)
    fraction = hi > lo ? (Double(value.wrappedValue) - lo) / (hi - lo) : 0
    set = { f in
      var x = lo + f * (hi - lo)
      if st > 0 { x = lo + ((x - lo) / st).rounded() * st }
      value.wrappedValue = V(x)
    }
    editing = onEditingChanged
  }
}
extension Slider where ValueLabel == EmptyView {
  public init<V: BinaryFloatingPoint>(value: Binding<V>, in bounds: ClosedRange<V> = 0...1, step: V.Stride = 1,
                                      onEditingChanged: @escaping (Bool) -> Void = { _ in },
                                      @ViewBuilder label: () -> Label) where V.Stride: BinaryFloatingPoint {
    self.init(value: value, in: bounds, step: step, onEditingChanged: onEditingChanged)
    self.label = label()
  }
  public init<V: BinaryFloatingPoint>(value: Binding<V>, in bounds: ClosedRange<V> = 0...1,
                                      onEditingChanged: @escaping (Bool) -> Void = { _ in },
                                      @ViewBuilder label: () -> Label) where V.Stride: BinaryFloatingPoint {
    self.init(value: value, in: bounds, onEditingChanged: onEditingChanged)
    self.label = label()
  }
  public init<V: BinaryFloatingPoint>(value: Binding<V>, in bounds: ClosedRange<V> = 0...1,
                                      onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {
    let lo = Double(bounds.lowerBound), hi = Double(bounds.upperBound)
    fraction = hi > lo ? (Double(value.wrappedValue) - lo) / (hi - lo) : 0
    set = { f in value.wrappedValue = V(lo + f * (hi - lo)) }
    editing = onEditingChanged
  }
}
extension Slider where Label == EmptyView, ValueLabel == EmptyView {
  public init<V: BinaryFloatingPoint>(value: Binding<V>, in bounds: ClosedRange<V> = 0...1,
                                      onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {
    self.init(value: value, in: bounds, onEditingChanged: onEditingChanged, label: { EmptyView() })
  }
  public init<V: BinaryFloatingPoint>(value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1,
                                      onEditingChanged: @escaping (Bool) -> Void = { _ in }) where V.Stride: BinaryFloatingPoint {
    self.init(value: value, in: bounds, step: step, onEditingChanged: onEditingChanged, label: { EmptyView() })
  }
}
internal final class _SliderNode: _ControlNode {
  let fraction: Double
  init(fraction: Double, environment: EnvironmentValues) {
    self.fraction = max(0, min(1, fraction))
    super.init(environment: environment)
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    return CGSize(width: proposal.width ?? 120, height: 20)
  }
  override func draw(_ context: CGContext) {
    let track = CGRect(_x: frame._minX, y: frame._minY + 8, width: frame._width, height: 4)
    _Paint(r: 0.8, g: 0.8, b: 0.8, a: 1).fill(CGPathCreateWithRoundedRect(track, 2, 2, nil), in: context)
    let done = CGRect(_x: frame._minX, y: frame._minY + 8, width: frame._width * CGFloat(fraction), height: 4)
    (environment.tintColor ?? .accentColor).resolve(in: environment).paint.fill(CGPathCreateWithRoundedRect(done, 2, 2, nil), in: context)
    let knob = CGRect(_x: frame._minX + frame._width * CGFloat(fraction) - 8, y: frame._minY + 2, width: 16, height: 16)
    _Paint(r: 1, g: 1, b: 1, a: 1).fill(CGPathCreateWithEllipseInRect(knob, nil), in: context)
    _Paint(r: 0, g: 0, b: 0, a: 0.25).stroke(CGPathCreateWithEllipseInRect(knob, nil), in: context, width: 1)
  }
}

public struct Stepper<Label: View>: View {
  let label: Label
  let increment: (() -> Void)?, decrement: (() -> Void)?
  public init(@ViewBuilder label: () -> Label, onIncrement: (() -> Void)?, onDecrement: (() -> Void)?,
              onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
    self.label = label()
    increment = onIncrement
    decrement = onDecrement
  }
  public typealias Body = Never
  public var body: Never { return fatalError("Stepper has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Stepper>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    func button(_ s: String, _ a: (() -> Void)?) -> _ViewNode {
      let b = _ButtonNode(label: _TextNode(string: s, font: .body, paint: ForegroundStyle()._paint(in: inputs.environment),
                                           environment: inputs.environment),
                          action: { a?() }, style: .bordered, environment: inputs.environment)
      return b
    }
    return _ViewOutputs(_StackNode(axis: .horizontal, alignment: .center, spacing: 4, environment: inputs.environment,
                                   children: (inputs.environment._labelsHidden ? [] : [_makeNode(v.label, inputs: inputs.named("label"))]) +
                                             [button("−", v.decrement), button("+", v.increment)]))
  }
}
extension Stepper {
  public init(onIncrement: (() -> Void)?, onDecrement: (() -> Void)?, onEditingChanged: @escaping (Bool) -> Void = { _ in },
              @ViewBuilder label: () -> Label) {
    self.init(label: label, onIncrement: onIncrement, onDecrement: onDecrement, onEditingChanged: onEditingChanged)
  }
}
extension Stepper where Label == Text {
  public init<S: StringProtocol>(_ title: S, onIncrement: (() -> Void)?, onDecrement: (() -> Void)?,
                                 onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
    self.init(label: { Text(title) }, onIncrement: onIncrement, onDecrement: onDecrement, onEditingChanged: onEditingChanged)
  }
  public init<V: Strideable>(_ titleKey: LocalizedStringKey, value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1,
                             onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
    self.init(value: value, in: bounds, step: step, onEditingChanged: onEditingChanged) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V: Strideable>(_ title: S, value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1,
                                                onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
    self.init(value: value, in: bounds, step: step, onEditingChanged: onEditingChanged) { Text(title) }
  }
  public init<V: Strideable>(_ titleKey: LocalizedStringKey, value: Binding<V>, step: V.Stride = 1,
                             onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
    self.init(value: value, step: step, onEditingChanged: onEditingChanged) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V: Strideable>(_ title: S, value: Binding<V>, step: V.Stride = 1,
                                                onEditingChanged: @escaping (Bool) -> Void = { _ in }) {
    self.init(value: value, step: step, onEditingChanged: onEditingChanged) { Text(title) }
  }
}
extension Stepper {
  /// Steps that would leave the range do nothing.
  private init<V: Strideable>(_ value: Binding<V>, _ bounds: ClosedRange<V>?, _ step: V.Stride, _ changed: @escaping (Bool) -> Void, _ label: Label) {
    func by(_ n: V.Stride) -> () -> Void {
      return {
        let next = value.wrappedValue.advanced(by: n)
        if let b = bounds, !b.contains(next) { return }
        changed(true)
        value.wrappedValue = next
        changed(false)
      }
    }
    self.init(label: { label }, onIncrement: by(step), onDecrement: by(-step), onEditingChanged: changed)
  }
  public init<V: Strideable>(value: Binding<V>, step: V.Stride = 1, onEditingChanged: @escaping (Bool) -> Void = { _ in },
                             @ViewBuilder label: () -> Label) {
    self.init(value, nil, step, onEditingChanged, label())
  }
  public init<V: Strideable>(value: Binding<V>, in bounds: ClosedRange<V>, step: V.Stride = 1,
                             onEditingChanged: @escaping (Bool) -> Void = { _ in }, @ViewBuilder label: () -> Label) {
    self.init(value, bounds, step, onEditingChanged, label())
  }
}
