// TabView: views one of which is shown at a time, chosen by the tabs over
// them, written as views with tabItem or as Tabs.

import CoreGraphics
import Foundation

// MARK: - tab items

/// A view that is a tab's content, with the tab's label.
public struct _TabItemView<Content: View, Label: View>: View {
  let content: Content
  let label: Label
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public static func _makeView(view: _GraphValue<_TabItemView>, inputs: _ViewInputs) -> _ViewOutputs {
    return Content._makeView(view: _GraphValue({ view.value.content }), inputs: inputs)
  }
  /// In a tab view it is one tab, whose content is built when it is shown.
  public static func _makeViewList(view: _GraphValue<_TabItemView>, inputs: _ViewListInputs) -> _ViewListOutputs {
    let v = view.value, base = inputs.base
    guard base.environment._inTabView else { return Content._makeViewList(view: _GraphValue({ v.content }), inputs: inputs) }
    let node = _TabNode(environment: base.environment, label: AnyView(v.label), traits: _traits(of: v.content)) {
      _makeNode(v.content, inputs: $0)
    }
    return _ViewListOutputs([node])
  }
}

/// One tab, its content not yet built.
internal final class _TabNode: _ViewNode {
  let label: AnyView
  let traits: [ObjectIdentifier: Any]
  let make: (_ViewInputs) -> _ViewNode
  init(environment: EnvironmentValues, label: AnyView, traits: [ObjectIdentifier: Any], make: @escaping (_ViewInputs) -> _ViewNode) {
    self.label = label
    self.traits = traits
    self.make = make
    super.init(environment: environment)
  }
  override var layoutValues: [ObjectIdentifier: Any] { return traits }
}

extension _ViewNode {
  /// The tab a listed view is, looking through its traits.
  fileprivate var _tab: _TabNode? { return self as? _TabNode ?? (self as? _TraitNode)?.children[0]._tab }
}

/// A modified view, taken apart to find the traits (tags) inside a tabItem
/// without building the view.
private protocol _ModifiedView { var _parts: (any View, Any) { get } }
extension ModifiedContent: _ModifiedView where Content: View, Modifier: ViewModifier {
  var _parts: (any View, Any) { return (content, modifier) }
}
private protocol _TraitModifier { var _trait: (ObjectIdentifier, Any) { get } }
extension _TraitWritingModifier: _TraitModifier {
  var _trait: (ObjectIdentifier, Any) { return (ObjectIdentifier(Trait.self), value) }
}
private func _traits(of view: any View) -> [ObjectIdentifier: Any] {
  guard let m = view as? any _ModifiedView else { return [:] }
  let (inner, modifier) = m._parts
  var out = _traits(of: inner)
  if let t = (modifier as? any _TraitModifier)?._trait { out[t.0] = t.1 }
  return out
}

struct _InTabViewKey: EnvironmentKey { static let defaultValue = false }
struct _SettingsWindowKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
  /// Set for the views that are a tab view's tabs.
  internal var _inTabView: Bool {
    get { return self[_InTabViewKey.self] }
    set { self[_InTabViewKey.self] = newValue }
  }
  /// Set for the top of a settings window, whose tabs show their icons.
  internal var _settingsWindow: Bool {
    get { return self[_SettingsWindowKey.self] }
    set { self[_SettingsWindowKey.self] = newValue }
  }
}

extension View {
  public func tabItem<V: View>(@ViewBuilder _ label: () -> V) -> some View { return _TabItemView(content: self, label: label()) }
}

// MARK: - TabView

public struct TabView<SelectionValue: Hashable, Content: View>: View {
  let selection: Binding<SelectionValue>?
  let content: Content
  public init(selection: Binding<SelectionValue>?, @ViewBuilder content: () -> Content) {
    self.selection = selection
    self.content = content()
  }
  public init<C: TabContent>(selection: Binding<SelectionValue>, @TabContentBuilder<SelectionValue> content: () -> C)
  where Content == TabContentBuilder<SelectionValue>.Content<C>, C.TabValue == SelectionValue {
    self.selection = selection
    self.content = TabContentBuilder<SelectionValue>.Content(content: content())
  }
  public typealias Body = Never
  public var body: Never { return fatalError("TabView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<TabView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let context = inputs.base.context
    var listing = inputs.named("tabs")
    listing.environment._inTabView = true
    let tabs = _makeNodes(v.content, inputs: listing)
    let own = context.store(inputs.base.path + "#tab") { _Box(0) }
    // A tab without a tag stands for its place, when places can be selected.
    let values = tabs.enumerated().map { i, n -> SelectionValue? in
      if case .tagged(let t)? = n.layoutValues[ObjectIdentifier(TagValueTraitKey<SelectionValue>.self)] as? TagValueTraitKey<SelectionValue>.Value {
        return t
      }
      return i as? SelectionValue
    }
    let shown = v.selection.flatMap { s in values.firstIndex { $0 == s.wrappedValue } } ?? (own.value < tabs.count ? own.value : 0)
    let binding = v.selection
    let choose: (Int) -> Void = { [weak context] i in
      own.value = i
      if let b = binding, let value = values[i] { b.wrappedValue = value }
      context?.invalidate()
    }
    let icons = inputs.environment._settingsWindow
    var content = inputs.named("tab\(shown)")
    content.environment._inTabView = false
    content.environment._settingsWindow = false
    var strip = content.named("strip")
    strip.base.context = context
    let labels = tabs.enumerated().map { i, n -> _TabLabel in
      let label = n._tab.map { _makeNode($0.label, inputs: strip.named("label\(i)")) }
      return _TabLabel(title: label?.menuTitle ?? "", symbol: label?.menuSymbol)
    }
    guard !tabs.isEmpty else { return _ViewOutputs(_EmptyNode(environment: inputs.environment)) }
    let page = tabs[shown]._tab?.make(content) ?? tabs[shown]
    let fill = _FrameNode(minW: nil, idealW: nil, maxW: .infinity, minH: nil, idealH: nil, maxH: .infinity, alignment: .center,
                          environment: inputs.environment, children: [page])
    let bar = _makeNode(_TabStrip(labels: labels, shown: shown, icons: icons, choose: choose), inputs: strip)
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: .center, spacing: 0, environment: inputs.environment, children: [bar, fill]))
  }
}
extension TabView where SelectionValue == Int {
  public init(@ViewBuilder content: () -> Content) {
    selection = nil
    self.content = content()
  }
}
extension TabView where SelectionValue == Never {
  public init<C: TabContent>(@TabContentBuilder<Never> content: () -> C) where Content == TabContentBuilder<Never>.Content<C>, C.TabValue == Never {
    selection = nil
    self.content = TabContentBuilder<Never>.Content(content: content())
  }
}

struct _TabLabel {
  let title: String
  let symbol: String?
}
/// The tabs, as macOS draws them: joined segments, or in a settings window
/// icons over their titles.
struct _TabStrip: View {
  let labels: [_TabLabel]
  let shown: Int
  let icons: Bool
  let choose: (Int) -> Void
  var body: some View {
    HStack(spacing: icons ? 4 : 1) {
      ForEach(labels.indices, id: \.self) { i in
        Button(action: { choose(i) }) {
          VStack(spacing: 2) {
            if icons, let name = labels[i].symbol { Image(systemName: name).font(.system(size: 18)) }
            Text(verbatim: labels[i].title).font(icons ? .caption : .body).lineLimit(1)
          }
          .foregroundStyle(i == shown && icons ? Color.accentColor : Color.primary)
          .padding(.horizontal, 10).padding(.vertical, icons ? 5 : 3)
          .background(RoundedRectangle(cornerRadius: 5).fill(i == shown ? Color.primary.opacity(icons ? 0.08 : 0.14) : Color.primary.opacity(icons ? 0 : 0.04)))
          .contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }
    .padding(6)
  }
}

// MARK: - Tab

public struct TabRole: Hashable, Sendable {
  let id: Int
  public static var search: TabRole { return TabRole(id: 0) }
}

@MainActor @preconcurrency
public protocol TabContent<TabValue> {
  associatedtype TabValue: Hashable
  associatedtype _IdentifiedView: View
  associatedtype Body: TabContent
  /// The tabs, as the views a tab view lists.
  @ViewBuilder var _identifiedView: _IdentifiedView { get }
  @TabContentBuilder<TabValue> var body: Body { get }
}
extension TabContent where _IdentifiedView == Body._IdentifiedView {
  public var _identifiedView: Body._IdentifiedView { return body._identifiedView }
}
extension Never: TabContent {
  public typealias TabValue = Never
  public var _identifiedView: Never { fatalError("no tabs") }
}

public struct Tab<Value: Hashable, Content, Label> {
  let value: Value?
  let content: Content
  let label: Label
}
extension Tab: TabContent where Content: View, Label: View {
  public typealias TabValue = Value
  public var body: Never { return fatalError("Tab has no body") }
  @ViewBuilder public var _identifiedView: some View {
    if let v = value {
      _TabItemView(content: content, label: label).tag(v)
    } else {
      _TabItemView(content: content, label: label)
    }
  }
}
extension Tab where Value == Never, Content: View, Label: View {
  public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    value = nil
    self.content = content()
    self.label = label()
  }
  public init(role: TabRole?, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) { self.init(content: content, label: label) }
}
extension Tab where Content: View, Label: View {
  public init(value: Value, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.value = value
    self.content = content()
    self.label = label()
  }
  public init(value: Value, role: TabRole?, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.init(value: value, content: content, label: label)
  }
}
extension Tab where Value == Never, Content: View, Label == DefaultTabLabel {
  public init(_ titleKey: LocalizedStringKey, systemImage: String, role: TabRole? = nil, @ViewBuilder content: () -> Content) {
    self.init(content: content, label: { DefaultTabLabel(title: Text(titleKey), image: Image(systemName: systemImage)) })
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, systemImage: String, role: TabRole? = nil, @ViewBuilder content: () -> Content) {
    self.init(content: content, label: { DefaultTabLabel(title: Text(title), image: Image(systemName: systemImage)) })
  }
  public init(_ titleKey: LocalizedStringKey, image: String, role: TabRole? = nil, @ViewBuilder content: () -> Content) {
    self.init(content: content, label: { DefaultTabLabel(title: Text(titleKey), image: Image(image)) })
  }
}
extension Tab where Content: View, Label == DefaultTabLabel {
  public init(_ titleKey: LocalizedStringKey, systemImage: String, value: Value, role: TabRole? = nil, @ViewBuilder content: () -> Content) {
    self.init(value: value, content: content, label: { DefaultTabLabel(title: Text(titleKey), image: Image(systemName: systemImage)) })
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, systemImage: String, value: Value, role: TabRole? = nil, @ViewBuilder content: () -> Content) {
    self.init(value: value, content: content, label: { DefaultTabLabel(title: Text(title), image: Image(systemName: systemImage)) })
  }
  public init(_ titleKey: LocalizedStringKey, image: String, value: Value, role: TabRole? = nil, @ViewBuilder content: () -> Content) {
    self.init(value: value, content: content, label: { DefaultTabLabel(title: Text(titleKey), image: Image(image)) })
  }
}
public struct DefaultTabLabel: View {
  let title: Text
  let image: Image
  public var body: some View {
    image
    title
  }
}

/// Tabs under a heading, here among the others.
public struct TabSection<Header, Content, Footer, SelectionValue: Hashable> {
  let header: Header
  let content: Content
}
extension TabSection: TabContent where Header: View, Content: TabContent, Footer: View, Content.TabValue == SelectionValue {
  public typealias TabValue = SelectionValue
  public var body: Never { return fatalError("TabSection has no body") }
  public var _identifiedView: some View { return content._identifiedView }
}
extension TabSection where Header: View, Content: TabContent, Footer == EmptyView, Content.TabValue == SelectionValue {
  public init(@TabContentBuilder<SelectionValue> content: () -> Content, @ViewBuilder header: () -> Header) {
    self.content = content()
    self.header = header()
  }
}
extension TabSection where Header == Text, Content: TabContent, Footer == EmptyView, Content.TabValue == SelectionValue {
  public init(_ titleKey: LocalizedStringKey, @TabContentBuilder<SelectionValue> content: () -> Content) {
    self.init(content: content, header: { Text(titleKey) })
  }
}

public struct _TupleTabContent<TabValue: Hashable, T>: TabContent {
  let value: T
  let tabs: [AnyView]
  public var body: Never { return fatalError("no body") }
  public var _identifiedView: some View { return ForEach(tabs.indices, id: \.self) { tabs[$0] } }
}
extension Optional: TabContent where Wrapped: TabContent {
  public typealias TabValue = Wrapped.TabValue
  public var body: Never { return fatalError("no body") }
  @ViewBuilder public var _identifiedView: some View { if let tabs = self { tabs._identifiedView } }
}

@resultBuilder
public struct TabContentBuilder<TabValue: Hashable> {
  /// The view a tab view keeps: its tabs.
  public struct Content<C: TabContent>: View {
    let content: C
    public var body: some View { return content._identifiedView }
  }
  public static func buildExpression<C: TabContent>(_ content: C) -> C where C.TabValue == TabValue { return content }
  public static func buildBlock<C: TabContent>(_ content: C) -> C where C.TabValue == TabValue { return content }
  public static func buildIf<C: TabContent>(_ content: C?) -> C? where C.TabValue == TabValue { return content }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent>(_ c0: C0, _ c1: C1) -> _TupleTabContent<TabValue, (C0, C1)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView)])
  }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2) -> _TupleTabContent<TabValue, (C0, C1, C2)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue, C2.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1, c2), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView), AnyView(c2._identifiedView)])
  }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3) -> _TupleTabContent<TabValue, (C0, C1, C2, C3)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue, C2.TabValue == TabValue, C3.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1, c2, c3), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView), AnyView(c2._identifiedView), AnyView(c3._identifiedView)])
  }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent, C4: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4) -> _TupleTabContent<TabValue, (C0, C1, C2, C3, C4)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue, C2.TabValue == TabValue, C3.TabValue == TabValue, C4.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1, c2, c3, c4), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView), AnyView(c2._identifiedView), AnyView(c3._identifiedView), AnyView(c4._identifiedView)])
  }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent, C4: TabContent, C5: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5) -> _TupleTabContent<TabValue, (C0, C1, C2, C3, C4, C5)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue, C2.TabValue == TabValue, C3.TabValue == TabValue, C4.TabValue == TabValue, C5.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1, c2, c3, c4, c5), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView), AnyView(c2._identifiedView), AnyView(c3._identifiedView), AnyView(c4._identifiedView), AnyView(c5._identifiedView)])
  }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent, C4: TabContent, C5: TabContent, C6: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6) -> _TupleTabContent<TabValue, (C0, C1, C2, C3, C4, C5, C6)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue, C2.TabValue == TabValue, C3.TabValue == TabValue, C4.TabValue == TabValue, C5.TabValue == TabValue, C6.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1, c2, c3, c4, c5, c6), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView), AnyView(c2._identifiedView), AnyView(c3._identifiedView), AnyView(c4._identifiedView), AnyView(c5._identifiedView), AnyView(c6._identifiedView)])
  }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent, C4: TabContent, C5: TabContent, C6: TabContent, C7: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7) -> _TupleTabContent<TabValue, (C0, C1, C2, C3, C4, C5, C6, C7)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue, C2.TabValue == TabValue, C3.TabValue == TabValue, C4.TabValue == TabValue, C5.TabValue == TabValue, C6.TabValue == TabValue, C7.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1, c2, c3, c4, c5, c6, c7), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView), AnyView(c2._identifiedView), AnyView(c3._identifiedView), AnyView(c4._identifiedView), AnyView(c5._identifiedView), AnyView(c6._identifiedView), AnyView(c7._identifiedView)])
  }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent, C4: TabContent, C5: TabContent, C6: TabContent, C7: TabContent, C8: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8) -> _TupleTabContent<TabValue, (C0, C1, C2, C3, C4, C5, C6, C7, C8)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue, C2.TabValue == TabValue, C3.TabValue == TabValue, C4.TabValue == TabValue, C5.TabValue == TabValue, C6.TabValue == TabValue, C7.TabValue == TabValue, C8.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1, c2, c3, c4, c5, c6, c7, c8), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView), AnyView(c2._identifiedView), AnyView(c3._identifiedView), AnyView(c4._identifiedView), AnyView(c5._identifiedView), AnyView(c6._identifiedView), AnyView(c7._identifiedView), AnyView(c8._identifiedView)])
  }
  @MainActor public static func buildBlock<C0: TabContent, C1: TabContent, C2: TabContent, C3: TabContent, C4: TabContent, C5: TabContent, C6: TabContent, C7: TabContent, C8: TabContent, C9: TabContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8, _ c9: C9) -> _TupleTabContent<TabValue, (C0, C1, C2, C3, C4, C5, C6, C7, C8, C9)>
  where C0.TabValue == TabValue, C1.TabValue == TabValue, C2.TabValue == TabValue, C3.TabValue == TabValue, C4.TabValue == TabValue, C5.TabValue == TabValue, C6.TabValue == TabValue, C7.TabValue == TabValue, C8.TabValue == TabValue, C9.TabValue == TabValue {
    return _TupleTabContent(value: (c0, c1, c2, c3, c4, c5, c6, c7, c8, c9), tabs: [AnyView(c0._identifiedView), AnyView(c1._identifiedView), AnyView(c2._identifiedView), AnyView(c3._identifiedView), AnyView(c4._identifiedView), AnyView(c5._identifiedView), AnyView(c6._identifiedView), AnyView(c7._identifiedView), AnyView(c8._identifiedView), AnyView(c9._identifiedView)])
  }
}

public protocol TabViewStyle {}
public struct DefaultTabViewStyle: TabViewStyle { public init() {} }
public struct TabBarOnlyTabViewStyle: TabViewStyle { public init() {} }
public struct SidebarAdaptableTabViewStyle: TabViewStyle { public init() {} }
public struct GroupedTabViewStyle: TabViewStyle { public init() {} }
extension TabViewStyle where Self == DefaultTabViewStyle { public static var automatic: DefaultTabViewStyle { return .init() } }
extension TabViewStyle where Self == TabBarOnlyTabViewStyle { public static var tabBarOnly: TabBarOnlyTabViewStyle { return .init() } }
extension TabViewStyle where Self == SidebarAdaptableTabViewStyle {
  public static var sidebarAdaptable: SidebarAdaptableTabViewStyle { return .init() }
}
extension TabViewStyle where Self == GroupedTabViewStyle { public static var grouped: GroupedTabViewStyle { return .init() } }
extension View {
  /// (Every style shows its tabs over the content.)
  public func tabViewStyle<S: TabViewStyle>(_ style: S) -> some View { return self }
}
