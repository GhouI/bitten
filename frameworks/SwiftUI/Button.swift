// Button and its styles, and keyboard shortcuts.

import CoreGraphics

public struct KeyEquivalent: Hashable, Sendable, ExpressibleByExtendedGraphemeClusterLiteral {
  public var character: Character
  public init(_ character: Character) { self.character = character }
  public init(extendedGraphemeClusterLiteral: Character) { character = extendedGraphemeClusterLiteral }
  public static let upArrow = KeyEquivalent("\u{F700}")
  public static let downArrow = KeyEquivalent("\u{F701}")
  public static let leftArrow = KeyEquivalent("\u{F702}")
  public static let rightArrow = KeyEquivalent("\u{F703}")
  public static let escape = KeyEquivalent("\u{1B}")
  public static let delete = KeyEquivalent("\u{8}")
  public static let deleteForward = KeyEquivalent("\u{F728}")
  public static let home = KeyEquivalent("\u{F729}")
  public static let end = KeyEquivalent("\u{F72B}")
  public static let pageUp = KeyEquivalent("\u{F72C}")
  public static let pageDown = KeyEquivalent("\u{F72D}")
  public static let clear = KeyEquivalent("\u{F739}")
  public static let tab = KeyEquivalent("\t")
  public static let space = KeyEquivalent(" ")
  public static let `return` = KeyEquivalent("\r")
}

@frozen
public struct EventModifiers: OptionSet, Hashable, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let capsLock = EventModifiers(rawValue: 1)
  public static let shift = EventModifiers(rawValue: 2)
  public static let control = EventModifiers(rawValue: 4)
  public static let option = EventModifiers(rawValue: 8)
  public static let command = EventModifiers(rawValue: 16)
  public static let numericPad = EventModifiers(rawValue: 32)
  public static let function = EventModifiers(rawValue: 64)
  public static let all = EventModifiers(rawValue: 127)
}

public struct KeyboardShortcut: Hashable, Sendable {
  public var key: KeyEquivalent
  public var modifiers: EventModifiers
  public var localization: Localization
  public init(_ key: KeyEquivalent, modifiers: EventModifiers = .command) {
    self.key = key
    self.modifiers = modifiers
    localization = .automatic
  }
  public init(_ key: KeyEquivalent, modifiers: EventModifiers = .command, localization: Localization) {
    self.key = key
    self.modifiers = modifiers
    self.localization = localization
  }
  public struct Localization: Hashable, Sendable {
    let id: Int
    public static let automatic = Localization(id: 0)
    public static let withoutMirroring = Localization(id: 1)
    public static let custom = Localization(id: 2)
  }
  public static let defaultAction = KeyboardShortcut(.return, modifiers: [])
  public static let cancelAction = KeyboardShortcut(.escape, modifiers: [])
}

struct _KeyboardShortcutKey: EnvironmentKey { static let defaultValue: KeyboardShortcut? = nil }
extension EnvironmentValues {
  internal var _keyboardShortcut: KeyboardShortcut? {
    get { return self[_KeyboardShortcutKey.self] }
    set { self[_KeyboardShortcutKey.self] = newValue }
  }
}

extension View {
  public func keyboardShortcut(_ key: KeyEquivalent, modifiers: EventModifiers = .command) -> some View {
    return environment(\._keyboardShortcut, KeyboardShortcut(key, modifiers: modifiers))
  }
  public func keyboardShortcut(_ shortcut: KeyboardShortcut) -> some View {
    return environment(\._keyboardShortcut, shortcut)
  }
  public func keyboardShortcut(_ shortcut: KeyboardShortcut?) -> some View {
    return environment(\._keyboardShortcut, shortcut)
  }
}

// MARK: - Button

public struct ButtonRole: Equatable, Sendable {
  let id: Int
  public static let destructive = ButtonRole(id: 0)
  public static let cancel = ButtonRole(id: 1)
  public static let confirm = ButtonRole(id: 2)
  public static let close = ButtonRole(id: 3)
}

@MainActor @preconcurrency
public struct Button<Label: View>: View {
  let action: () -> Void
  let label: Label
  let role: ButtonRole?
  public init(action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> Label) {
    self.action = action
    self.label = label()
    role = nil
  }
  public init(role: ButtonRole?, action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> Label) {
    self.action = action
    self.label = label()
    self.role = role
  }
  public typealias Body = Never
  public var body: Never { fatalError("Button has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Button>, inputs: _ViewInputs) -> _ViewOutputs {
    return MainActor.assumeIsolated {
      let b = view.value
      if let custom = inputs.environment._customButtonStyle {
        // The style's body, built where the style no longer applies (a
        // primitive style's own Button(configuration) gets the default).
        var inner = inputs.named("style")
        inner.environment._customButtonStyle = nil
        inner.environment._buttonStyle = .bordered
        let action = b.action
        let label = b.label
        let press = inputs.base.context.store(inputs.base.path + "#press") { _PressState() }
        let body = custom.make({ _makeLabelNode(label, inputs: $0.named("label")) }, b.role,
                               { MainActor.assumeIsolated { action() } }, inner, isPressed: press.isPressed)
        if custom.primitive { return _ViewOutputs(body) }
        let node = _ButtonNode(label: body, action: b.action, style: .plain, environment: inputs.environment)
        let context = inputs.base.context
        node.pressChanged = { [weak context] down in
          if press.isPressed == down { return }
          press.isPressed = down
          context?.invalidate()
        }
        node.role = b.role
        return _ViewOutputs(node)
      }
      var style = inputs.environment._buttonStyle
      // The button Return presses stands out.
      if style == .bordered && inputs.environment._keyboardShortcut == .defaultAction { style = .prominent }
      var labelInputs = inputs.named("label")
      if style == .prominent { labelInputs.environment._foregroundStyle = AnyShapeStyle(Color.white) }
      let labelNode = _makeLabelNode(b.label, inputs: labelInputs)
      let node = _ButtonNode(label: labelNode, action: b.action, style: style, environment: inputs.environment)
      node.role = b.role
      return _ViewOutputs(node)
    }
  }
}

/// A button's label: several views are beside each other.
internal func _makeLabelNode<V: View>(_ label: V, inputs: _ViewInputs) -> _ViewNode {
  let nodes = _makeNodes(label, inputs: inputs)
  if nodes.count == 1 { return nodes[0] }
  return _StackNode(axis: .horizontal, alignment: .center, spacing: 8, environment: inputs.environment, children: nodes)
}

extension Button where Label == Text {
  public init(_ titleKey: LocalizedStringKey, action: @escaping @MainActor () -> Void) {
    self.init(action: action) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, action: @escaping @MainActor () -> Void) {
    self.init(action: action) { Text(title) }
  }
  public init(_ titleKey: LocalizedStringKey, role: ButtonRole?, action: @escaping @MainActor () -> Void) {
    self.init(role: role, action: action) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, role: ButtonRole?, action: @escaping @MainActor () -> Void) {
    self.init(role: role, action: action) { Text(title) }
  }
}

internal enum _ButtonAppearance {
  case bordered, prominent, borderless, plain, link
  var hasBezel: Bool { return self == .bordered || self == .prominent }
}
struct _ButtonStyleKey: EnvironmentKey { static let defaultValue = _ButtonAppearance.bordered }
/// A program's own ButtonStyle or PrimitiveButtonStyle: makes the
/// button's node from its label, role and action.
internal struct _CustomButtonStyle: Equatable {
  let primitive: Bool
  let box: _AnyButtonStyleBox
  func make(_ label: @escaping (_ViewInputs) -> _ViewNode, _ role: ButtonRole?, _ action: @escaping () -> Void,
            _ inputs: _ViewInputs, isPressed: Bool) -> _ViewNode {
    return box.make(label, role, action, inputs, isPressed: isPressed)
  }
  /// The same style: of one type, equal or with identical bytes (a style
  /// set again by a rebuild leaves the environment unchanged).
  static func == (a: _CustomButtonStyle, b: _CustomButtonStyle) -> Bool {
    return a.primitive == b.primitive && (a.box === b.box || a.box.isEqual(to: b.box))
  }
}
internal class _AnyButtonStyleBox {
  func make(_ label: @escaping (_ViewInputs) -> _ViewNode, _ role: ButtonRole?, _ action: @escaping () -> Void,
            _ inputs: _ViewInputs, isPressed: Bool) -> _ViewNode { fatalError("abstract") }
  func isEqual(to other: _AnyButtonStyleBox) -> Bool { return false }
}
/// A program's ButtonStyle: it draws the button around its label; taps
/// stay the button's.
internal final class _ButtonStyleBox<S: ButtonStyle>: _AnyButtonStyleBox {
  let style: S
  init(_ style: S) { self.style = style }
  override func make(_ label: @escaping (_ViewInputs) -> _ViewNode, _ role: ButtonRole?, _ action: @escaping () -> Void,
                     _ inputs: _ViewInputs, isPressed: Bool) -> _ViewNode {
    let configuration = ButtonStyleConfiguration(role: role, label: .init(make: label), isPressed: isPressed)
    // The style's own @Environment and @State properties, as for views.
    var installed = style
    _installDynamicProperties(&installed, inputs: inputs)
    let body = MainActor.assumeIsolated { installed.makeBody(configuration: configuration) }
    return _makeNode(body, inputs: inputs)
  }
  override func isEqual(to other: _AnyButtonStyleBox) -> Bool {
    if other === self { return true }
    guard let o = other as? _ButtonStyleBox<S> else { return false }
    if let e = style as? any Equatable { return e._bn_isEqual(to: o.style) }
    return _bn_identicalValues(style, o.style)
  }
}
/// A program's PrimitiveButtonStyle: its body is the button.
internal final class _PrimitiveButtonStyleBox<S: PrimitiveButtonStyle>: _AnyButtonStyleBox {
  let style: S
  init(_ style: S) { self.style = style }
  override func make(_ label: @escaping (_ViewInputs) -> _ViewNode, _ role: ButtonRole?, _ action: @escaping () -> Void,
                     _ inputs: _ViewInputs, isPressed: Bool) -> _ViewNode {
    let configuration = PrimitiveButtonStyleConfiguration(role: role, label: .init(make: label), action: action)
    var installed = style
    _installDynamicProperties(&installed, inputs: inputs)
    let body = MainActor.assumeIsolated { installed.makeBody(configuration: configuration) }
    return _makeNode(body, inputs: inputs)
  }
  override func isEqual(to other: _AnyButtonStyleBox) -> Bool {
    if other === self { return true }
    guard let o = other as? _PrimitiveButtonStyleBox<S> else { return false }
    if let e = style as? any Equatable { return e._bn_isEqual(to: o.style) }
    return _bn_identicalValues(style, o.style)
  }
}
/// `.buttonStyle(...)`: the appearance and the program's style, if any, set
/// together (as a value, so a rebuild setting the same style again leaves
/// the environment as it was).
internal struct _ButtonStyleModifier: _EnvironmentModifier {
  let appearance: _ButtonAppearance?
  let custom: _CustomButtonStyle?
  typealias Body = Never
  func _modify(_ environment: inout EnvironmentValues) {
    if let a = appearance { environment._buttonStyle = a }
    environment._customButtonStyle = custom
  }
}
struct _CustomButtonStyleKey: EnvironmentKey { static let defaultValue: _CustomButtonStyle? = nil }
extension EnvironmentValues {
  internal var _customButtonStyle: _CustomButtonStyle? {
    get { return self[_CustomButtonStyleKey.self] }
    set { self[_CustomButtonStyleKey.self] = newValue }
  }
  internal var _buttonStyle: _ButtonAppearance {
    get { return self[_ButtonStyleKey.self] }
    set { self[_ButtonStyleKey.self] = newValue }
  }
}

private final class _PressState: _PrunableState { var isPressed = false }

internal final class _ButtonNode: _ViewNode {
  /// The mouse went down on it (true) or up.
  var pressChanged: ((Bool) -> Void)?
  override func press(at point: CGPoint) { pressChanged?(true) }
  override func released() { pressChanged?(false) }
  let action: () -> Void
  var role: ButtonRole?
  /// A Menu's items: in a menu built from views, it is a submenu.
  var menuEntries: [_MenuItemEntry]? = nil
  /// The label's text, for menus.
  var title: String {
    var out = ""
    func walk(_ n: _ViewNode) {
      if let t = n as? _TextNode { out += t._words; return }
      for c in n.children { walk(c) }
    }
    walk(self)
    return out
  }
  let style: _ButtonAppearance
  init(label: _ViewNode, action: @escaping () -> Void, style: _ButtonAppearance, environment: EnvironmentValues) {
    self.action = action
    self.style = style
    super.init(environment: environment, children: [label])
  }
  var insets: EdgeInsets {
    return style.hasBezel ? EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8) : EdgeInsets()
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    let i = insets
    // A bordered button keeps its bezel's height; other styles are their
    // label, which takes the height offered as it takes the width.
    let height = style.hasBezel ? nil : proposal.height.map { max(0, $0 - i.top - i.bottom) }
    let inner = ProposedViewSize(width: proposal.width.map { max(0, $0 - i.leading - i.trailing) }, height: height)
    let s = children[0].measure(inner)
    let own = s.width + i.leading + i.trailing
    let width = environment.buttonSizing == .flexible ? proposal.width.flatMap { $0.isFinite ? Swift.max(own, $0) : nil } ?? own : own
    return CGSize(width: width, height: max(s.height + i.top + i.bottom, style.hasBezel ? 22 : 0))
  }
  private func labelFrame(in rect: CGRect) -> CGRect {
    let i = insets
    let inner = CGRect(_x: rect._minX + i.leading, y: rect._minY + i.top, width: max(0, rect._width - i.leading - i.trailing),
                       height: max(0, rect._height - i.top - i.bottom))
    let s = children[0].measure(ProposedViewSize(inner.size))
    return CGRect(origin: Alignment.center.origin(of: s, in: inner), size: s)
  }
  override func explicitGuide(_ key: AlignmentKey, in size: CGSize) -> CGFloat? {
    return combinedGuide(key, [labelFrame(in: CGRect(origin: CGPoint(x: 0, y: 0), size: size))])
  }
  override func place(in rect: CGRect) {
    frame = rect
    children[0].place(in: labelFrame(in: rect))
  }
  override func draw(_ context: CGContext) {
    if style.hasBezel {
      let path = CGPathCreateWithRoundedRect(frame, 5, 5, nil)
      let face = style == .prominent ? environment.tintColor ?? .accentColor : Color._controlBackground
      face.resolve(in: environment).paint.fill(path, in: context)
      _Paint(r: 0, g: 0, b: 0, a: 0.15).stroke(CGPathCreateWithRoundedRect(frame._insetBy(0.5), 5, 5, nil), in: context, width: 1)
    }
    super.draw(context)
  }
  override var handlesTaps: Bool { return environment.isEnabled }
  override func tap() {
    if getenv("BITTEN_EVENT_DEBUG") != nil { _dbg("bitten: button tapped: \(title)") }
    let a = action
    let after = environment._afterButtonTap
    MainActor.assumeIsolated { a() }
    after?()
  }
  override func hit(_ point: CGPoint) -> _ViewNode? {
    return frame._contains(point) && handlesTaps ? self : nil
  }
}

public protocol PrimitiveButtonStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Self.Configuration) -> Self.Body
  typealias Configuration = PrimitiveButtonStyleConfiguration
}
public struct PrimitiveButtonStyleConfiguration {
  public struct Label: View {
    /// Built where the style places it, so the style's environment
    /// (foreground, font) reaches the label.
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs {
      return _ViewOutputs(view.value.make(inputs))
    }
  }
  public let role: ButtonRole?
  public let label: Label
  let action: () -> Void
  public func trigger() { action() }
}
extension Button where Label == PrimitiveButtonStyleConfiguration.Label {
  /// The button a primitive style's body wraps its configuration in.
  public init(_ configuration: PrimitiveButtonStyleConfiguration) {
    let trigger = configuration.action
    self.init(role: configuration.role, action: { trigger() }) { configuration.label }
  }
}

public protocol ButtonStyle {
  associatedtype Body: View
  @ViewBuilder @MainActor func makeBody(configuration: Self.Configuration) -> Self.Body
  typealias Configuration = ButtonStyleConfiguration
}
public struct ButtonStyleConfiguration {
  public struct Label: View {
    /// Built where the style places it, so the style's environment
    /// (foreground, font) reaches the label.
    let make: (_ViewInputs) -> _ViewNode
    public typealias Body = Never
    public var body: Never { fatalError("no body") }
    public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs {
      return _ViewOutputs(view.value.make(inputs))
    }
  }
  public let role: ButtonRole?
  public let label: Label
  public let isPressed: Bool
}

// A program's own style can hand its button to one of these.
public struct BorderedButtonStyle: PrimitiveButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Button(configuration).buttonStyle(.bordered) }
}
public struct BorderedProminentButtonStyle: PrimitiveButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Button(configuration).buttonStyle(.borderedProminent) }
}
public struct BorderlessButtonStyle: PrimitiveButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Button(configuration).buttonStyle(.borderless) }
}
public struct PlainButtonStyle: PrimitiveButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Button(configuration).buttonStyle(.plain) }
}
public struct LinkButtonStyle: PrimitiveButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Button(configuration).buttonStyle(.link) }
}
public struct DefaultButtonStyle: PrimitiveButtonStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return Button(configuration).buttonStyle(.automatic) }
}

extension PrimitiveButtonStyle where Self == BorderedButtonStyle { public static var bordered: BorderedButtonStyle { return .init() } }
extension PrimitiveButtonStyle where Self == BorderedProminentButtonStyle {
  public static var borderedProminent: BorderedProminentButtonStyle { return .init() }
}
extension PrimitiveButtonStyle where Self == BorderlessButtonStyle { public static var borderless: BorderlessButtonStyle { return .init() } }
extension PrimitiveButtonStyle where Self == PlainButtonStyle { public static var plain: PlainButtonStyle { return .init() } }
extension PrimitiveButtonStyle where Self == LinkButtonStyle { public static var link: LinkButtonStyle { return .init() } }
extension PrimitiveButtonStyle where Self == DefaultButtonStyle { public static var automatic: DefaultButtonStyle { return .init() } }

extension View {
  public func buttonStyle<S: PrimitiveButtonStyle>(_ style: S) -> some View {
    let a: _ButtonAppearance
    switch style {
    case is BorderlessButtonStyle: a = .borderless
    case is PlainButtonStyle: a = .plain
    case is LinkButtonStyle: a = .link
    case is BorderedProminentButtonStyle: a = .prominent
    case is BorderedButtonStyle, is DefaultButtonStyle: a = .bordered
    default:
      // A program's own primitive style: its body is the button.
      let custom = _CustomButtonStyle(primitive: true, box: _PrimitiveButtonStyleBox(style))
      return modifier(_ButtonStyleModifier(appearance: nil, custom: custom))
    }
    return modifier(_ButtonStyleModifier(appearance: a, custom: nil))
  }
  public func buttonStyle<S: ButtonStyle>(_ style: S) -> some View {
    return modifier(_ButtonStyleModifier(appearance: nil, custom: _CustomButtonStyle(primitive: false, box: _ButtonStyleBox(style))))
  }
}
