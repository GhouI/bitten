// Styles a program writes itself for its controls, and what each control
// hands to its style. (Buttons have their own, in Button.swift.)

import CoreGraphics

/// A program's own style for controls that hand over a `Configuration`.
internal class _StyleBox<Configuration> {
  func make(_ configuration: Configuration, _ inputs: _ViewInputs) -> _ViewNode { fatalError("abstract") }
  func isEqual(to other: _StyleBox<Configuration>) -> Bool { return self === other }
}
internal final class _ProgramStyle<Configuration, Style, Body: View>: _StyleBox<Configuration> {
  let style: Style
  let body: @MainActor (Style, Configuration) -> Body
  init(_ style: Style, _ body: @escaping @MainActor (Style, Configuration) -> Body) {
    self.style = style
    self.body = body
  }
  override func make(_ configuration: Configuration, _ inputs: _ViewInputs) -> _ViewNode {
    // The style's own @Environment and @State properties, as for views.
    var installed = style
    _installDynamicProperties(&installed, inputs: inputs)
    let view = MainActor.assumeIsolated { _UncheckedSendable(body(installed, configuration)) }.value
    return _makeNode(view, inputs: inputs)
  }
  /// The same style set again by a rebuild leaves the environment as it was.
  override func isEqual(to other: _StyleBox<Configuration>) -> Bool {
    if other === self { return true }
    guard let o = other as? _ProgramStyle else { return false }
    if let e = style as? any Equatable { return e._bn_isEqual(to: o.style) }
    return _bn_identicalValues(style, o.style)
  }
}
/// The program's styles around a place, the nearest last. A style's body can
/// hold the control again: that one gets the next style out.
internal struct _StyleStack<Configuration>: EnvironmentKey, Equatable {
  var boxes: [_StyleBox<Configuration>] = []
  static var defaultValue: _StyleStack { return _StyleStack() }
  static func == (a: _StyleStack, b: _StyleStack) -> Bool {
    return a.boxes.count == b.boxes.count && zip(a.boxes, b.boxes).allSatisfy { $0.isEqual(to: $1) }
  }
}
extension _ViewInputs {
  /// The control as the program's nearest style shows it, if there is one.
  func _styled<C>(_ configuration: @autoclosure () -> C) -> _ViewOutputs? {
    guard let box = environment[_StyleStack<C>.self].boxes.last else { return nil }
    var inner = named("style")
    inner.environment[_StyleStack<C>.self].boxes.removeLast()
    return _ViewOutputs(box.make(configuration(), inner))
  }
}
/// Sets a program's style, or one of SwiftUI's own, which ends the program's.
internal struct _ControlStyleModifier<Configuration>: _EnvironmentModifier {
  typealias Body = Never
  var box: _StyleBox<Configuration>?
  var change: ((inout EnvironmentValues) -> Void)?
  init(_ change: @escaping (inout EnvironmentValues) -> Void) { self.change = change }
  init<S, B: View>(_ style: S, _ body: @escaping @MainActor (S, Configuration) -> B) { box = _ProgramStyle(style, body) }
  func _modify(_ environment: inout EnvironmentValues) {
    if let b = box { environment[_StyleStack<Configuration>.self].boxes.append(b) } else { environment[_StyleStack<Configuration>.self] = _StyleStack() }
    change?(&environment)
  }
}
/// A control whose usual form is made of other views.
internal struct _Styled<Configuration, Usual: View>: View {
  let configuration: Configuration
  let usual: Usual
  typealias Body = Never
  var body: Never { fatalError("no body") }
  static func _makeView(view: _GraphValue<_Styled>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return inputs._styled(v.configuration) ?? _ViewOutputs(_makeNode(v.usual, inputs: inputs))
  }
}
/// Builds a part of a control where its style places it, so that the style's
/// environment (foreground, font) reaches it.
internal func _part<V: View>(_ view: V) -> (_ViewInputs) -> _ViewNode { return { _makeNode(view, inputs: $0) } }

// MARK: - Label

public struct LabelStyleConfiguration {
  public struct Title: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Title>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public struct Icon: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Icon>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public let title: Title
  public let icon: Icon
}
public protocol LabelStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = LabelStyleConfiguration
}
extension Label where Title == LabelStyleConfiguration.Title, Icon == LabelStyleConfiguration.Icon {
  public init(_ configuration: LabelStyleConfiguration) { self.init(title: { configuration.title }, icon: { configuration.icon }) }
}
public struct TitleAndIconLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Label(configuration).labelStyle(self) }
}
extension LabelStyle where Self == TitleAndIconLabelStyle { public static var titleAndIcon: TitleAndIconLabelStyle { return .init() } }
public struct IconOnlyLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Label(configuration).labelStyle(self) }
}
extension LabelStyle where Self == IconOnlyLabelStyle { public static var iconOnly: IconOnlyLabelStyle { return .init() } }
public struct TitleOnlyLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Label(configuration).labelStyle(self) }
}
extension LabelStyle where Self == TitleOnlyLabelStyle { public static var titleOnly: TitleOnlyLabelStyle { return .init() } }
public struct DefaultLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Label(configuration).labelStyle(self) }
}
extension LabelStyle where Self == DefaultLabelStyle { public static var automatic: DefaultLabelStyle { return .init() } }
extension View {
  public func labelStyle<S: LabelStyle>(_ style: S) -> some View {
    let a: _LabelAppearance
    switch style {
    case is IconOnlyLabelStyle: a = .iconOnly
    case is TitleOnlyLabelStyle: a = .titleOnly
    case is TitleAndIconLabelStyle, is DefaultLabelStyle: a = .titleAndIcon
    default: return modifier(_ControlStyleModifier<LabelStyleConfiguration>(style) { $0.makeBody(configuration: $1) })
    }
    return modifier(_ControlStyleModifier<LabelStyleConfiguration> { $0._labelStyle = a })
  }
}

// MARK: - LabeledContent

public struct LabeledContentStyleConfiguration {
  public struct Label: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public struct Content: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Content>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public let label: Label
  public let content: Content
}
public protocol LabeledContentStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = LabeledContentStyleConfiguration
}
public struct AutomaticLabeledContentStyle: LabeledContentStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return LabeledContent(configuration).labeledContentStyle(self) }
}
extension LabeledContentStyle where Self == AutomaticLabeledContentStyle {
  public static var automatic: AutomaticLabeledContentStyle { return .init() }
}
extension LabeledContent where Label == LabeledContentStyleConfiguration.Label, Content == LabeledContentStyleConfiguration.Content {
  public init(_ configuration: LabeledContentStyleConfiguration) { self.init(content: { configuration.content }, label: { configuration.label }) }
}
extension View {
  public func labeledContentStyle<S: LabeledContentStyle>(_ style: S) -> some View {
    if style is AutomaticLabeledContentStyle { return modifier(_ControlStyleModifier<LabeledContentStyleConfiguration> { _ in }) }
    return modifier(_ControlStyleModifier<LabeledContentStyleConfiguration>(style) { $0.makeBody(configuration: $1) })
  }
}

// MARK: - ProgressView

public struct ProgressViewStyleConfiguration {
  public struct Label: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public struct CurrentValueLabel: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<CurrentValueLabel>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public let fractionCompleted: Double?
  public var label: Label?
  public var currentValueLabel: CurrentValueLabel?
}
public protocol ProgressViewStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = ProgressViewStyleConfiguration
}
/// (Automatic: a bar for a known fraction, else a spinner.)
internal enum _ProgressAppearance { case automatic, linear, circular }
struct _ProgressStyleKey: EnvironmentKey { static let defaultValue = _ProgressAppearance.automatic }
extension EnvironmentValues {
  internal var _progressStyle: _ProgressAppearance {
    get { return self[_ProgressStyleKey.self] }
    set { self[_ProgressStyleKey.self] = newValue }
  }
}
extension ProgressView where Label == ProgressViewStyleConfiguration.Label, CurrentValueLabel == ProgressViewStyleConfiguration.CurrentValueLabel {
  public init(_ configuration: ProgressViewStyleConfiguration) {
    self.init(fraction: configuration.fractionCompleted, label: configuration.label, current: configuration.currentValueLabel)
  }
}
public struct DefaultProgressViewStyle: ProgressViewStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return ProgressView(configuration).progressViewStyle(self) }
}
public struct CircularProgressViewStyle: ProgressViewStyle {
  let tint: Color?
  public init() { tint = nil }
  public init(tint: Color) { self.tint = tint }
  public func makeBody(configuration: Configuration) -> some View { return ProgressView(configuration).progressViewStyle(self) }
}
extension ProgressViewStyle where Self == CircularProgressViewStyle { public static var circular: CircularProgressViewStyle { return .init() } }
public struct LinearProgressViewStyle: ProgressViewStyle {
  let tint: Color?
  public init() { tint = nil }
  public init(tint: Color) { self.tint = tint }
  public func makeBody(configuration: Configuration) -> some View { return ProgressView(configuration).progressViewStyle(self) }
}
extension ProgressViewStyle where Self == LinearProgressViewStyle { public static var linear: LinearProgressViewStyle { return .init() } }
extension ProgressViewStyle where Self == DefaultProgressViewStyle { public static var automatic: DefaultProgressViewStyle { return .init() } }
extension View {
  public func progressViewStyle<S: ProgressViewStyle>(_ style: S) -> some View {
    let look: _ProgressAppearance, tint: Color?
    switch style {
    case let s as CircularProgressViewStyle: (look, tint) = (.circular, s.tint)
    case let s as LinearProgressViewStyle: (look, tint) = (.linear, s.tint)
    case is DefaultProgressViewStyle: (look, tint) = (.automatic, nil)
    default: return modifier(_ControlStyleModifier<ProgressViewStyleConfiguration>(style) { $0.makeBody(configuration: $1) })
    }
    return modifier(_ControlStyleModifier<ProgressViewStyleConfiguration> {
      $0._progressStyle = look
      if let t = tint { $0.tintColor = t }
    })
  }
}

// MARK: - Toggle

public struct ToggleStyleConfiguration {
  public struct Label: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public let label: Label
  @Binding public var isOn: Bool
  public var isMixed: Bool
}
public protocol ToggleStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = ToggleStyleConfiguration
}
extension Toggle where Label == ToggleStyleConfiguration.Label {
  public init(_ configuration: ToggleStyleConfiguration) { self.init(isOn: configuration.$isOn) { configuration.label } }
}
internal enum _ToggleAppearance { case automatic, `switch`, checkbox, button }
struct _ToggleStyleKey: EnvironmentKey { static let defaultValue = _ToggleAppearance.automatic }
extension EnvironmentValues {
  internal var _toggleStyle: _ToggleAppearance {
    get { return self[_ToggleStyleKey.self] }
    set { self[_ToggleStyleKey.self] = newValue }
  }
}
public struct SwitchToggleStyle: ToggleStyle {
  let tint: Color?
  public init() { tint = nil }
  public init(tint: Color) { self.tint = tint }
  public func makeBody(configuration: Configuration) -> some View { return Toggle(configuration).toggleStyle(self) }
}
extension ToggleStyle where Self == SwitchToggleStyle { public static var `switch`: SwitchToggleStyle { return .init() } }
public struct CheckboxToggleStyle: ToggleStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Toggle(configuration).toggleStyle(self) }
}
extension ToggleStyle where Self == CheckboxToggleStyle { public static var checkbox: CheckboxToggleStyle { return .init() } }
public struct ButtonToggleStyle: ToggleStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Toggle(configuration).toggleStyle(self) }
}
extension ToggleStyle where Self == ButtonToggleStyle { public static var button: ButtonToggleStyle { return .init() } }
public struct DefaultToggleStyle: ToggleStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Toggle(configuration).toggleStyle(self) }
}
extension ToggleStyle where Self == DefaultToggleStyle { public static var automatic: DefaultToggleStyle { return .init() } }
extension View {
  public func toggleStyle<S: ToggleStyle>(_ style: S) -> some View {
    let look: _ToggleAppearance
    switch style {
    case is SwitchToggleStyle: look = .switch
    case is CheckboxToggleStyle: look = .checkbox
    case is ButtonToggleStyle: look = .button
    case is DefaultToggleStyle: look = .automatic
    default: return modifier(_ControlStyleModifier<ToggleStyleConfiguration>(style) { $0.makeBody(configuration: $1) })
    }
    let tint = (style as? SwitchToggleStyle)?.tint
    return modifier(_ControlStyleModifier<ToggleStyleConfiguration> {
      $0._toggleStyle = look
      if let t = tint { $0.tintColor = t }
    })
  }
}

// MARK: - GroupBox

public struct GroupBoxStyleConfiguration {
  public struct Label: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public struct Content: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Content>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public let label: Label
  public let content: Content
}
public protocol GroupBoxStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = GroupBoxStyleConfiguration
}
public struct DefaultGroupBoxStyle: GroupBoxStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return GroupBox(configuration).groupBoxStyle(self) }
}
extension GroupBoxStyle where Self == DefaultGroupBoxStyle { public static var automatic: DefaultGroupBoxStyle { return .init() } }
extension GroupBox where Label == GroupBoxStyleConfiguration.Label, Content == GroupBoxStyleConfiguration.Content {
  public init(_ configuration: GroupBoxStyleConfiguration) { self.init(content: { configuration.content }, label: { configuration.label }) }
}
extension View {
  public func groupBoxStyle<S: GroupBoxStyle>(_ style: S) -> some View {
    if style is DefaultGroupBoxStyle { return modifier(_ControlStyleModifier<GroupBoxStyleConfiguration> { _ in }) }
    return modifier(_ControlStyleModifier<GroupBoxStyleConfiguration>(style) { $0.makeBody(configuration: $1) })
  }
}

// MARK: - DisclosureGroup

public struct DisclosureGroupStyleConfiguration {
  public struct Label: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public struct Content: View {
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { return fatalError("no body") }
    public static func _makeView(view: _GraphValue<Content>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
  }
  public let label: Label
  public let content: Content
  @Binding public var isExpanded: Bool
}
public protocol DisclosureGroupStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Configuration) -> Body
  typealias Configuration = DisclosureGroupStyleConfiguration
}
public struct AutomaticDisclosureGroupStyle: DisclosureGroupStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View {
    return DisclosureGroup(isExpanded: configuration.$isExpanded, content: { configuration.content }, label: { configuration.label })
      .disclosureGroupStyle(self)
  }
}
extension DisclosureGroupStyle where Self == AutomaticDisclosureGroupStyle {
  public static var automatic: AutomaticDisclosureGroupStyle { return .init() }
}
extension View {
  public func disclosureGroupStyle<S: DisclosureGroupStyle>(_ style: S) -> some View {
    if style is AutomaticDisclosureGroupStyle { return modifier(_ControlStyleModifier<DisclosureGroupStyleConfiguration> { _ in }) }
    return modifier(_ControlStyleModifier<DisclosureGroupStyleConfiguration>(style) { $0.makeBody(configuration: $1) })
  }
}

// MARK: - TextField

/// The label of the text field a style is given.
public struct _TextFieldStyleLabel: View {
  let make: (_ViewInputs) -> _ViewNode
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public static func _makeView(view: _GraphValue<_TextFieldStyleLabel>, inputs: _ViewInputs) -> _ViewOutputs { return _ViewOutputs(view.value.make(inputs)) }
}
public protocol TextFieldStyle {
  associatedtype _Body: View
  @ViewBuilder @MainActor func _body(configuration: TextField<Self._Label>) -> _Body
  typealias _Label = _TextFieldStyleLabel
}
internal enum _FieldAppearance { case automatic, plain, bordered }
struct _FieldStyleKey: EnvironmentKey { static let defaultValue = _FieldAppearance.automatic }
extension EnvironmentValues {
  internal var _fieldStyle: _FieldAppearance {
    get { return self[_FieldStyleKey.self] }
    set { self[_FieldStyleKey.self] = newValue }
  }
}
public struct RoundedBorderTextFieldStyle: TextFieldStyle {
  public init() {}
  public func _body(configuration: TextField<_TextFieldStyleLabel>) -> some View { return configuration.textFieldStyle(self) }
}
extension TextFieldStyle where Self == RoundedBorderTextFieldStyle { public static var roundedBorder: RoundedBorderTextFieldStyle { return .init() } }
public struct SquareBorderTextFieldStyle: TextFieldStyle {
  public init() {}
  public func _body(configuration: TextField<_TextFieldStyleLabel>) -> some View { return configuration.textFieldStyle(self) }
}
extension TextFieldStyle where Self == SquareBorderTextFieldStyle { public static var squareBorder: SquareBorderTextFieldStyle { return .init() } }
public struct PlainTextFieldStyle: TextFieldStyle {
  public init() {}
  public func _body(configuration: TextField<_TextFieldStyleLabel>) -> some View { return configuration.textFieldStyle(self) }
}
extension TextFieldStyle where Self == PlainTextFieldStyle { public static var plain: PlainTextFieldStyle { return .init() } }
public struct DefaultTextFieldStyle: TextFieldStyle {
  public init() {}
  public func _body(configuration: TextField<_TextFieldStyleLabel>) -> some View { return configuration.textFieldStyle(self) }
}
extension TextFieldStyle where Self == DefaultTextFieldStyle { public static var automatic: DefaultTextFieldStyle { return .init() } }
extension View {
  public func textFieldStyle<S: TextFieldStyle>(_ style: S) -> some View {
    let look: _FieldAppearance
    switch style {
    case is PlainTextFieldStyle: look = .plain
    case is RoundedBorderTextFieldStyle, is SquareBorderTextFieldStyle: look = .bordered
    case is DefaultTextFieldStyle: look = .automatic
    default: return modifier(_ControlStyleModifier<TextField<_TextFieldStyleLabel>>(style) { $0._body(configuration: $1) })
    }
    return modifier(_ControlStyleModifier<TextField<_TextFieldStyleLabel>> { $0._fieldStyle = look })
  }
}
