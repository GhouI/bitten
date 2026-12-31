// ForEach, Group and Section. Generic parameters and where clauses follow
// Apple's here and in the files of the other containers and controls: they are
// part of the mangled names programs bind to. Frozen types keep Apple's layouts.

public struct ForEach<Data: RandomAccessCollection, ID: Hashable, Content> {
  public var data: Data
  public var content: (Data.Element) -> Content
  let idOf: (Data.Element) -> ID
  internal init(data: Data, id: @escaping (Data.Element) -> ID, content: @escaping (Data.Element) -> Content) {
    self.data = data
    self.content = content
    idOf = id
  }
}

extension ForEach: View where Content: View {
  public typealias Body = Never
  public var body: Never { return fatalError("ForEach has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ForEach>, inputs: _ViewInputs) -> _ViewOutputs {
    let nodes = _makeViewList(view: view, inputs: _ViewListInputs(inputs)).nodes
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: .center, spacing: nil, environment: inputs.environment,
                                   children: nodes))
  }
  nonisolated public static func _makeViewList(view: _GraphValue<ForEach>, inputs: _ViewListInputs) -> _ViewListOutputs {
    let v = view.value
    var nodes: [_ViewNode] = []
    let place = inputs.base.base.path + "#each"
    for (i, element) in v.data.enumerated() {
      let id = v.idOf(element)
      var row = inputs.base.named("each:\(id.hashValue)")
      row.environment._enterRow(AnyHashable(id), isTag: false)
      for n in _makeNodes(v.content(element), inputs: row) {
        n.identify(_Identity(place: place, id: AnyHashable(id), index: i))
        nodes.append(n)
      }
    }
    return _ViewListOutputs(nodes)
  }
}

extension ForEach where ID == Data.Element.ID, Content: View, Data.Element: Identifiable {
  public init(_ data: Data, @ViewBuilder content: @escaping (Data.Element) -> Content) {
    self.init(data: data, id: { $0.id }, content: content)
  }
}
extension ForEach where Content: View {
  public init(_ data: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder content: @escaping (Data.Element) -> Content) {
    self.init(data: data, id: { $0[keyPath: id] }, content: content)
  }
}
extension ForEach {
  /// Under the name it has as an extension from another module, which Apple's is.
  @_silgen_name("$s7SwiftUI7ForEachVAAE6create_2id7contentACyxq_q0_Gx_s7KeyPathCy7ElementQzq_Gq0_AKctFZ")
  public static func create(_ data: Data, id: KeyPath<Data.Element, ID>, content: @escaping (Data.Element) -> Content) -> ForEach {
    return ForEach(data: data, id: { $0[keyPath: id] }, content: content)
  }
}
extension ForEach where ID == Data.Element.ID, Data.Element: Identifiable {
  public static func create(_ data: Data, content: @escaping (Data.Element) -> Content) -> ForEach {
    return ForEach(data: data, id: { $0.id }, content: content)
  }
}
extension ForEach where Data == Range<Int>, ID == Int, Content: View {
  public init(_ data: Range<Int>, @ViewBuilder content: @escaping (Int) -> Content) {
    self.init(data: data, id: { $0 }, content: content)
  }
}

@frozen
public struct Group<Content> {
  public typealias Body = Never
  @usableFromInline internal var content: Content
}
extension Group: View where Content: View {
  @inlinable public init(@ViewBuilder content: () -> Content) { self.content = content() }
  public var body: Never { return fatalError("Group has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Group>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return Content._makeView(view: _GraphValue({ v.content }), inputs: inputs)
  }
  nonisolated public static func _makeViewList(view: _GraphValue<Group>, inputs: _ViewListInputs) -> _ViewListOutputs {
    let v = view.value
    return Content._makeViewList(view: _GraphValue({ v.content }), inputs: inputs)
  }
}

@frozen
public struct Section<Parent, Content, Footer> {
  @usableFromInline internal var header: Parent
  @usableFromInline internal var content: Content
  @usableFromInline internal var footer: Footer
  /// Collapsible sections' state (Apple's fourth stored property: the app's
  /// inlined initializers build all four and require this layout).
  @usableFromInline internal var isExpanded: Binding<Bool>?
  @inlinable internal init(header: Parent, content: Content, footer: Footer, isExpanded: Binding<Bool>? = nil) {
    self.header = header
    self.content = content
    self.footer = footer
    self.isExpanded = isExpanded
  }
  public static func create(isExpanded: Binding<Bool>?, content: Content, header: Parent, footer: Footer) -> Section {
    return Section(header: header, content: content, footer: footer, isExpanded: isExpanded)
  }
}
extension Section: View where Parent: View, Content: View, Footer: View {
  public typealias Body = Never
  public var body: Never { return fatalError("Section has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Section>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    var header = inputs
    header.environment.font = .headline
    if inputs.environment._listStyle != nil {
      header.environment.font = .system(size: 11, weight: .semibold)
      header.environment._foregroundStyle = AnyShapeStyle(HierarchicalShapeStyle.secondary)
    }
    var headerNode: _ViewNode?, footerNode: _ViewNode?
    var children: [_ViewNode] = []
    var items: [_ViewNode] = []
    if Parent.self != EmptyView.self {
      let n = _makeNode(v.header, inputs: header.named("header"))
      children.append(n)
      headerNode = n
    }
    // a collapsed section shows its header only
    if v.isExpanded?.wrappedValue ?? true {
      items = _makeNodes(v.content, inputs: inputs.named("content"))
      children += items
      if Footer.self != EmptyView.self {
        let n = _makeNode(v.footer, inputs: inputs.named("footer"))
        children.append(n)
        footerNode = n
      }
    }
    let stack = _StackNode(axis: .vertical, alignment: Alignment(horizontal: .leading, vertical: .center),
                           spacing: 6, environment: inputs.environment, children: children)
    stack.sectionItems = items
    stack.sectionHeader = headerNode
    stack.sectionFooter = footerNode
    stack.sectionExpansion = v.isExpanded
    return _ViewOutputs(stack)
  }
}
extension Section where Parent == EmptyView, Content: View, Footer == EmptyView {
  @inlinable public init(@ViewBuilder content: () -> Content) {
    self.init(header: EmptyView(), content: content(), footer: EmptyView())
  }
}
extension Section where Parent: View, Content: View, Footer: View {
  @inlinable public init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent, @ViewBuilder footer: () -> Footer) {
    self.init(header: header(), content: content(), footer: footer())
  }
}
extension Section where Parent: View, Content: View, Footer == EmptyView {
  @inlinable public init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) {
    self.init(header: header(), content: content(), footer: EmptyView())
  }
}
// (The older forms, with the header and footer as values.)
extension Section where Parent: View, Content: View, Footer: View {
  public init(header: Parent, footer: Footer, @ViewBuilder content: () -> Content) {
    self.init(header: header, content: content(), footer: footer)
  }
}
extension Section where Parent == EmptyView, Content: View, Footer: View {
  public init(footer: Footer, @ViewBuilder content: () -> Content) {
    self.init(header: EmptyView(), content: content(), footer: footer)
  }
}
extension Section where Parent: View, Content: View, Footer == EmptyView {
  public init(header: Parent, @ViewBuilder content: () -> Content) {
    self.init(header: header, content: content(), footer: EmptyView())
  }
}
extension Section where Parent: View, Content: View, Footer == EmptyView {
  /// A collapsible section, expanded while `isExpanded` is true.
  public init(isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content, @ViewBuilder header: () -> Parent) {
    self.init(header: header(), content: content(), footer: EmptyView(), isExpanded: isExpanded)
  }
}
extension Section where Parent == Text, Content: View, Footer == EmptyView {
  public init(_ titleKey: LocalizedStringKey, isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content) {
    self.init(header: Text(titleKey), content: content(), footer: EmptyView(), isExpanded: isExpanded)
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, isExpanded: Binding<Bool>, @ViewBuilder content: () -> Content) {
    self.init(header: Text(title), content: content(), footer: EmptyView(), isExpanded: isExpanded)
  }
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
    self.init(header: Text(titleKey), content: content(), footer: EmptyView())
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
    self.init(header: Text(title), content: content(), footer: EmptyView())
  }
}
