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
public struct TitleAndIconLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return EmptyView() }
}
public struct IconOnlyLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return EmptyView() }
}
public struct TitleOnlyLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return EmptyView() }
}
public struct DefaultLabelStyle: LabelStyle {
  public init() {}
  public func makeBody(configuration: Configuration) -> some View { return EmptyView() }
}
extension LabelStyle where Self == TitleAndIconLabelStyle { public static var titleAndIcon: TitleAndIconLabelStyle { return .init() } }
extension LabelStyle where Self == IconOnlyLabelStyle { public static var iconOnly: IconOnlyLabelStyle { return .init() } }
extension LabelStyle where Self == TitleOnlyLabelStyle { public static var titleOnly: TitleOnlyLabelStyle { return .init() } }
extension LabelStyle where Self == DefaultLabelStyle { public static var automatic: DefaultLabelStyle { return .init() } }
extension View {
  public func labelStyle<S: LabelStyle>(_ style: S) -> some View {
    let a: _LabelAppearance = style is IconOnlyLabelStyle ? .iconOnly : style is TitleOnlyLabelStyle ? .titleOnly : .titleAndIcon
    return environment(\._labelStyle, a)
  }
  /// Controls inside leave out their labels (the label still names them).
  public func labelsHidden() -> some View { return environment(\._labelsHidden, true) }
  public func labeledContentStyle<S: LabeledContentStyle>(_ style: S) -> some View { return self }
}

public struct LabeledContent<Label, Content> {
  let label: Label, content: Content
}
extension LabeledContent: View where Label: View, Content: View {
  public typealias Body = Never
  public var body: Never { return fatalError("LabeledContent has no body") }
  nonisolated public static func _makeView(view: _GraphValue<LabeledContent>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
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
