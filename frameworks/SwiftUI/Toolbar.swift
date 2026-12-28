// Toolbars: their content, builder and placement.

internal struct _ToolbarModifier<Content: ToolbarContent>: ViewModifier {
  var content: Content
  typealias Body = Never
  func body(content: Self.Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let main = body(_Graph(), inputs).node
    var list = _ToolbarItemList()
    let tc = modifier.value.content
    Content._makeContent(content: _GraphValue({ tc }), inputs: inputs.base, resolved: &list)
    guard !list.items.isEmpty else { return _ViewOutputs(main) }
    let items = list.items.enumerated().map { i, e in _makeNode(e.make(), inputs: inputs.named("toolbar\(i)")) }
    var bar: [_ViewNode] = [_SpacerNode(minLength: 0, environment: inputs.environment)]
    bar += items
    let row = _PaddingNode(insets: EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8), environment: inputs.environment,
                           children: [_StackNode(axis: .horizontal, alignment: .center, spacing: 8,
                                                 environment: inputs.environment, children: bar)])
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: .center, spacing: 0, environment: inputs.environment,
                                   children: [row, _DividerNode(environment: inputs.environment), main]))
  }
}
extension View {
  public func toolbar<C: ToolbarContent>(@ToolbarContentBuilder content: () -> C) -> some View {
    return modifier(_ToolbarModifier(content: content()))
  }
  public func toolbar<C: View>(@ViewBuilder content: () -> C) -> some View {
    let c = content()
    return modifier(_ToolbarModifier(content: ToolbarItem(placement: .automatic) { c }))
  }
}

// MARK: - toolbar content

public struct _ToolbarItemList {
  internal var items: [_ToolbarEntry] = []
  internal init() {}
}
internal struct _ToolbarEntry {
  var id: String?
  var placement: ToolbarItemPlacement
  var make: () -> AnyView
}
public struct _ToolbarInputs {
  internal var base: _GraphInputs
  internal var list: _Box<_ToolbarItemList>
}
public struct _ToolbarOutputs {
  internal init() {}
}

public protocol ToolbarContent {
  associatedtype Body: ToolbarContent
  @ToolbarContentBuilder var body: Self.Body { get }
  static func _makeToolbar(content: _GraphValue<Self>, inputs: _ToolbarInputs) -> _ToolbarOutputs
  static func _makeContent(content: _GraphValue<Self>, inputs: _GraphInputs, resolved: inout _ToolbarItemList)
}
public protocol CustomizableToolbarContent: ToolbarContent where Body: CustomizableToolbarContent {}

extension ToolbarContent {
  public static func _makeToolbar(content: _GraphValue<Self>, inputs: _ToolbarInputs) -> _ToolbarOutputs {
    _makeContent(content: content, inputs: inputs.base, resolved: &inputs.list.value)
    return _ToolbarOutputs()
  }
  public static func _makeContent(content: _GraphValue<Self>, inputs: _GraphInputs, resolved: inout _ToolbarItemList) {
    if Body.self == Never.self { return }
    let body = content.value.body
    Body._makeContent(content: _GraphValue({ body }), inputs: inputs, resolved: &resolved)
  }
}

extension Never: ToolbarContent, CustomizableToolbarContent {}

public struct ToolbarItemPlacement: Sendable {
  let id: Int
  public static let automatic = ToolbarItemPlacement(id: 0)
  public static let principal = ToolbarItemPlacement(id: 1)
  public static let navigation = ToolbarItemPlacement(id: 2)
  public static let primaryAction = ToolbarItemPlacement(id: 3)
  public static let secondaryAction = ToolbarItemPlacement(id: 4)
  public static let status = ToolbarItemPlacement(id: 5)
  public static let confirmationAction = ToolbarItemPlacement(id: 6)
  public static let cancellationAction = ToolbarItemPlacement(id: 7)
  public static let destructiveAction = ToolbarItemPlacement(id: 8)
}

public struct ToolbarItem<ID, Content: View>: ToolbarContent {
  let id: String?
  let placement: ToolbarItemPlacement
  let content: Content
  public typealias Body = Never
  public var body: Never { return fatalError("ToolbarItem has no body") }
  public static func _makeContent(content: _GraphValue<ToolbarItem>, inputs: _GraphInputs, resolved: inout _ToolbarItemList) {
    let item = content.value
    let c = item.content
    resolved.items.append(_ToolbarEntry(id: item.id, placement: item.placement, make: { AnyView(c) }))
  }
}
extension ToolbarItem: CustomizableToolbarContent where ID == String {}
extension ToolbarItem where ID == () {
  public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
    id = nil
    self.placement = placement
    self.content = content()
  }
}
extension ToolbarItem where ID == String {
  public init(id: String, placement: ToolbarItemPlacement = .automatic, showsByDefault: Bool = true,
              @ViewBuilder content: () -> Content) {
    self.id = id
    self.placement = placement
    self.content = content()
  }
  public init(id: String, placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
    self.init(id: id, placement: placement, showsByDefault: true, content: content)
  }
}

public struct ToolbarItemGroup<Content: View>: ToolbarContent {
  let placement: ToolbarItemPlacement
  let content: Content
  public init(placement: ToolbarItemPlacement = .automatic, @ViewBuilder content: () -> Content) {
    self.placement = placement
    self.content = content()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("ToolbarItemGroup has no body") }
  public static func _makeContent(content: _GraphValue<ToolbarItemGroup>, inputs: _GraphInputs,
                                  resolved: inout _ToolbarItemList) {
    let g = content.value
    let c = g.content
    resolved.items.append(_ToolbarEntry(id: nil, placement: g.placement, make: { AnyView(c) }))
  }
}

@frozen
public struct TupleToolbarContent<T>: ToolbarContent {
  public var value: T
  public init(_ value: T) { self.value = value }
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public static func _makeContent(content: _GraphValue<TupleToolbarContent>, inputs: _GraphInputs,
                                  resolved: inout _ToolbarItemList) {
    var r = resolved
    _forEachTupleElement(content.value.value) { (c: Any) in
      if let t = c as? any ToolbarContent { t._makeContentAny(inputs: inputs, resolved: &r) }
    }
    resolved = r
  }
}
extension TupleToolbarContent: CustomizableToolbarContent {}
extension ToolbarContent {
  fileprivate func _makeContentAny(inputs: _GraphInputs, resolved: inout _ToolbarItemList) {
    let me = self
    Self._makeContent(content: _GraphValue({ me }), inputs: inputs, resolved: &resolved)
  }
}
extension Optional: ToolbarContent where Wrapped: ToolbarContent {
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public static func _makeContent(content: _GraphValue<Optional>, inputs: _GraphInputs, resolved: inout _ToolbarItemList) {
    if let w = content.value { w._makeContentAny(inputs: inputs, resolved: &resolved) }
  }
}
extension Optional: CustomizableToolbarContent where Wrapped: CustomizableToolbarContent {}

@resultBuilder
public struct ToolbarContentBuilder {
  @_alwaysEmitIntoClient public static func buildExpression<C: ToolbarContent>(_ content: C) -> C { content }
  @_alwaysEmitIntoClient public static func buildBlock<C: ToolbarContent>(_ content: C) -> C { content }
  @_alwaysEmitIntoClient
  public static func buildBlock<each Content: ToolbarContent>(_ content: repeat each Content) -> some ToolbarContent {
    return TupleToolbarContent((repeat each content))
  }
  @_alwaysEmitIntoClient
  public static func buildBlock<each Content: CustomizableToolbarContent>(_ content: repeat each Content)
    -> some CustomizableToolbarContent {
    return TupleToolbarContent((repeat each content))
  }
  @_alwaysEmitIntoClient public static func buildIf<C: ToolbarContent>(_ c: C?) -> C? { c }
  /// Views inside a toolbar are automatic items.
  @_alwaysEmitIntoClient
  public static func buildExpression<V: View>(_ content: V) -> ToolbarItem<(), V> {
    return ToolbarItem(placement: .automatic) { content }
  }
}

public struct ToolbarPlacement: Sendable {
  let id: Int
  public static let automatic = ToolbarPlacement(id: 0)
  public static let windowToolbar = ToolbarPlacement(id: 1)
}

public struct ToolbarDefaultItemKind: Sendable {
  let id: Int
  public static let sidebarToggle = ToolbarDefaultItemKind(id: 0)
  public static let title = ToolbarDefaultItemKind(id: 1)
}
