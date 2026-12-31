// Label, LabeledContent, GroupBox, Form, ControlGroup and
// ContentUnavailableView, with their styles.

public struct Label<Title: View, Icon: View>: View {
  let title: Title, icon: Icon
  public init(@ViewBuilder title: () -> Title, @ViewBuilder icon: () -> Icon) {
    self.title = title()
    self.icon = icon()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("Label has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Label>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    if let o = inputs._styled(LabelStyleConfiguration(title: .init(make: _part(v.title)), icon: .init(make: _part(v.icon)))) { return o }
    let style = inputs.environment._labelStyle
    if style == .stacked {
      var icon = inputs
      icon.environment.font = .system(size: 40)
      icon.environment._foregroundStyle = AnyShapeStyle(HierarchicalShapeStyle.secondary)
      var title = inputs
      title.environment._labelStyle = .titleAndIcon
      return _ViewOutputs(_StackNode(axis: .vertical, alignment: .center, spacing: 10, environment: inputs.environment,
                                     children: [_makeNode(v.icon, inputs: icon.named("icon")),
                                                _makeNode(v.title, inputs: title.named("title"))]))
    }
    var children: [_ViewNode] = []
    if style != .titleOnly { children.append(_makeNode(v.icon, inputs: inputs.named("icon"))) }
    if style != .iconOnly { children.append(_makeNode(v.title, inputs: inputs.named("title"))) }
    return _ViewOutputs(_StackNode(axis: .horizontal, alignment: .center, spacing: 6, environment: inputs.environment,
                                   children: children))
  }
}
extension Label where Title == Text, Icon == Image {
  public init(_ titleKey: LocalizedStringKey, systemImage name: String) {
    self.init(title: { Text(titleKey) }, icon: { Image(systemName: name) })
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, systemImage name: String) {
    self.init(title: { Text(title) }, icon: { Image(systemName: name) })
  }
  public init(_ titleKey: LocalizedStringKey, image name: String) {
    self.init(title: { Text(titleKey) }, icon: { Image(name) })
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, image name: String) {
    self.init(title: { Text(title) }, icon: { Image(name) })
  }
}

/// (`stacked`: the icon large above the title, as ContentUnavailableView
/// shows its label.)
internal enum _LabelAppearance { case titleAndIcon, iconOnly, titleOnly, stacked }
struct _LabelsHiddenKey: EnvironmentKey { static let defaultValue = false }
struct _FormGroupedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
  internal var _formGrouped: Bool {
    get { return self[_FormGroupedKey.self] }
    set { self[_FormGroupedKey.self] = newValue }
  }
}
extension EnvironmentValues {
  internal var _labelsHidden: Bool {
    get { return self[_LabelsHiddenKey.self] }
    set { self[_LabelsHiddenKey.self] = newValue }
  }
}
struct _LabelStyleKey: EnvironmentKey { static let defaultValue = _LabelAppearance.titleAndIcon }
extension EnvironmentValues {
  internal var _labelStyle: _LabelAppearance {
    get { return self[_LabelStyleKey.self] }
    set { self[_LabelStyleKey.self] = newValue }
  }
}
extension View {
  /// Controls inside leave out their labels (the label still names them).
  public func labelsHidden() -> some View { return environment(\._labelsHidden, true) }
}

public struct LabeledContent<Label, Content> {
  let label: Label, content: Content
}
extension LabeledContent: View where Label: View, Content: View {
  public typealias Body = Never
  public var body: Never { return fatalError("LabeledContent has no body") }
  nonisolated public static func _makeView(view: _GraphValue<LabeledContent>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    if let o = inputs._styled(LabeledContentStyleConfiguration(label: .init(make: _part(v.label)), content: .init(make: _part(v.content)))) { return o }
    var secondary = inputs
    secondary.environment._foregroundStyle = AnyShapeStyle(HierarchicalShapeStyle.secondary)
    if inputs.environment._labelsHidden { return _ViewOutputs(_makeNode(v.content, inputs: inputs.named("content"))) }
    return _ViewOutputs(_StackNode(axis: .horizontal, alignment: .center, spacing: 8, environment: inputs.environment,
                                   children: [_makeNode(v.label, inputs: inputs.named("label")),
                                              _SpacerNode(minLength: 8, environment: inputs.environment),
                                              _makeNode(v.content, inputs: secondary.named("content"))]))
  }
}
extension LabeledContent where Label: View, Content: View {
  public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.label = label()
    self.content = content()
  }
}
extension LabeledContent where Label == Text, Content: View {
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
    label = Text(titleKey)
    self.content = content()
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
    label = Text(title)
    self.content = content()
  }
}
extension LabeledContent where Label == Text, Content == Text {
  @_disfavoredOverload
  public init<S1: StringProtocol, S2: StringProtocol>(_ title: S1, value: S2) {
    label = Text(title)
    content = Text(value)
  }
  public init<F: FormatStyle>(_ titleKey: LocalizedStringKey, value: F.FormatInput, format: F)
  where F.FormatInput: Equatable, F.FormatOutput == String {
    label = Text(titleKey)
    content = Text(value, format: format)
  }
  @_disfavoredOverload
  public init<S: StringProtocol, F: FormatStyle>(_ title: S, value: F.FormatInput, format: F)
  where F.FormatInput: Equatable, F.FormatOutput == String {
    label = Text(title)
    content = Text(value, format: format)
  }
  public init<S: StringProtocol>(_ titleKey: LocalizedStringKey, value: S) {
    label = Text(titleKey)
    content = Text(value)
  }
}

public struct GroupBox<Label: View, Content: View>: View {
  let label: Label, content: Content
  public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.label = label()
    self.content = content()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("GroupBox has no body") }
  nonisolated public static func _makeView(view: _GraphValue<GroupBox>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    if let o = inputs._styled(GroupBoxStyleConfiguration(label: .init(make: _part(v.label)), content: .init(make: _part(v.content)))) { return o }
    let box = _PaddingNode(insets: EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8), environment: inputs.environment,
                           children: [_makeNode(v.content, inputs: inputs.named("content"))])
    let bg = _ShapeNode(shape: RoundedRectangle(cornerRadius: 6), paint: _Paint(r: 0, g: 0, b: 0, a: 0.05), eoFill: false,
                        stroke: nil, environment: inputs.environment)
    var children: [_ViewNode] = []
    if Label.self != EmptyView.self { children.append(_makeNode(v.label, inputs: inputs.named("label"))) }
    children.append(_LayeredNode(primary: box, layer: bg, alignment: .center, behind: true, environment: inputs.environment))
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: Alignment(horizontal: .leading, vertical: .center),
                                   spacing: 4, environment: inputs.environment, children: children))
  }
}
extension GroupBox {
  public init(label: Label, @ViewBuilder content: () -> Content) { self.init(content: content, label: { label }) }
}
extension GroupBox where Label == Text {
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
    self.init(content: content, label: { Text(titleKey) })
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
    self.init(content: content, label: { Text(title) })
  }
}
extension GroupBox where Label == EmptyView {
  public init(@ViewBuilder content: () -> Content) { self.init(content: content, label: { EmptyView() }) }
}

public struct Form<Content: View>: View {
  let content: Content
  public init(@ViewBuilder content: () -> Content) { self.content = content() }
  public typealias Body = Never
  public var body: Never { return fatalError("Form has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Form>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let stack = _StackNode(axis: .vertical, alignment: Alignment(horizontal: .leading, vertical: .center), spacing: 12,
                           environment: inputs.environment, children: _makeNodes(v.content, inputs: inputs.named("content")))
    let padded = _PaddingNode(insets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
                              environment: inputs.environment, children: [stack])
    // As on macOS, a form scrolls vertically, filling its space with its
    // rows from the top and as wide as the form.
    return _ViewOutputs(_ScrollNode(axes: .vertical, key: inputs.base.path + "#form", context: inputs.base.context,
                                    content: _FillWidthNode(content: padded, environment: inputs.environment),
                                    environment: inputs.environment))
  }
}
public protocol FormStyle {}
public struct GroupedFormStyle: FormStyle { public init() {} }
public struct ColumnsFormStyle: FormStyle { public init() {} }
extension FormStyle where Self == GroupedFormStyle { public static var grouped: GroupedFormStyle { return .init() } }
extension FormStyle where Self == ColumnsFormStyle { public static var columns: ColumnsFormStyle { return .init() } }
extension View {
  /// Grouped forms put each control row's label on the left and the
  /// control on the right, as macOS settings do.
  public func formStyle<S: FormStyle>(_ style: S) -> some View {
    return environment(\._formGrouped, style is GroupedFormStyle)
  }
}

public struct ControlGroup<Content: View>: View {
  let content: Content
  public init(@ViewBuilder content: () -> Content) { self.content = content() }
  public typealias Body = Never
  public var body: Never { return fatalError("ControlGroup has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ControlGroup>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return _ViewOutputs(_StackNode(axis: .horizontal, alignment: .center, spacing: 2, environment: inputs.environment,
                                   children: _makeNodes(v.content, inputs: inputs.named("content"))))
  }
}
/// A control group's controls with the label it has in a menu.
public struct LabeledControlGroupContent<Content: View, Label: View>: View {
  let content: Content, label: Label
  public typealias Body = Never
  public var body: Never { return fatalError("LabeledControlGroupContent has no body") }
  nonisolated public static func _makeView(view: _GraphValue<LabeledControlGroupContent>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return Content._makeView(view: _GraphValue({ v.content }), inputs: inputs)
  }
  nonisolated public static func _makeViewList(view: _GraphValue<LabeledControlGroupContent>, inputs: _ViewListInputs) -> _ViewListOutputs {
    let v = view.value
    return Content._makeViewList(view: _GraphValue({ v.content }), inputs: inputs)
  }
}
extension ControlGroup {
  public init<C: View, L: View>(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L) where Content == LabeledControlGroupContent<C, L> {
    self.content = LabeledControlGroupContent(content: content(), label: label())
  }
  public init<C: View>(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> C) where Content == LabeledControlGroupContent<C, Text> {
    self.init(content: content, label: { Text(titleKey) })
  }
  @_disfavoredOverload
  public init<C: View, S: StringProtocol>(_ title: S, @ViewBuilder content: () -> C) where Content == LabeledControlGroupContent<C, Text> {
    self.init(content: content, label: { Text(title) })
  }
  public init<C: View>(_ titleKey: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> C)
  where Content == LabeledControlGroupContent<C, SwiftUI.Label<Text, Image>> {
    self.init(content: content, label: { SwiftUI.Label(titleKey, systemImage: systemImage) })
  }
  @_disfavoredOverload
  public init<C: View, S: StringProtocol>(_ title: S, systemImage: String, @ViewBuilder content: () -> C)
  where Content == LabeledControlGroupContent<C, SwiftUI.Label<Text, Image>> {
    self.init(content: content, label: { SwiftUI.Label(title, systemImage: systemImage) })
  }
}
public protocol ControlGroupStyle {}
public struct NavigationControlGroupStyle: ControlGroupStyle { public init() {} }
public struct AutomaticControlGroupStyle: ControlGroupStyle { public init() {} }
extension ControlGroupStyle where Self == NavigationControlGroupStyle {
  public static var navigation: NavigationControlGroupStyle { return .init() }
}
extension ControlGroupStyle where Self == AutomaticControlGroupStyle {
  public static var automatic: AutomaticControlGroupStyle { return .init() }
}
extension View {
  public func controlGroupStyle<S: ControlGroupStyle>(_ style: S) -> some View { return self }
}

public struct ContentUnavailableView<Label: View, Description: View, Actions: View>: View {
  let label: Label, description: Description, actions: Actions
  public init(@ViewBuilder label: () -> Label, @ViewBuilder description: () -> Description = { EmptyView() },
              @ViewBuilder actions: () -> Actions = { EmptyView() }) {
    self.label = label()
    self.description = description()
    self.actions = actions()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("ContentUnavailableView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ContentUnavailableView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    var title = inputs
    title.environment.font = .title2.bold()
    title.environment.multilineTextAlignment = .center
    // A Label shows its icon large above its title (unless a style says
    // otherwise).
    if title.environment._labelStyle == .titleAndIcon { title.environment._labelStyle = .stacked }
    var secondary = inputs
    secondary.environment._foregroundStyle = AnyShapeStyle(HierarchicalShapeStyle.secondary)
    // The description's lines are centred under the title, as on macOS.
    secondary.environment.multilineTextAlignment = .center
    let children = [_makeNode(v.label, inputs: title.named("label")),
                    _makeNode(v.description, inputs: secondary.named("description")),
                    _makeNode(v.actions, inputs: inputs.named("actions"))]
    // Centred in the space it is given, with a margin around it.
    let stack = _StackNode(axis: .vertical, alignment: .center, spacing: 8, environment: inputs.environment,
                           children: children)
    let padded = _PaddingNode(insets: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16),
                              environment: inputs.environment, children: [stack])
    return _ViewOutputs(_FrameNode(minW: nil, idealW: nil, maxW: .infinity, minH: nil, idealH: nil, maxH: .infinity,
                                   alignment: .center, environment: inputs.environment, children: [padded]))
  }
}
extension ContentUnavailableView where Label == SwiftUI.Label<Text, Image>, Description == Text?, Actions == EmptyView {
  public init(_ title: LocalizedStringKey, systemImage name: String, description: Text? = nil) {
    self.init(label: { SwiftUI.Label(title, systemImage: name) }, description: { description }, actions: { EmptyView() })
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, systemImage name: String, description: Text? = nil) {
    self.init(label: { SwiftUI.Label(title, systemImage: name) }, description: { description }, actions: { EmptyView() })
  }
}
