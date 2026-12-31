// View traits, and id(_:).

public protocol _ViewTraitKey {
  associatedtype Value
  static var defaultValue: Value { get }
}

@frozen
public struct _TraitWritingModifier<Trait: _ViewTraitKey>: ViewModifier {
  public let value: Trait.Value
  @inlinable public init(value: Trait.Value) { self.value = value }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let value = modifier.value.value
    var inputs = inputs
    if let tag = (value as? _TagValue)?._tag { inputs.environment._enterRow(tag, isTag: true) }
    let content = body(_Graph(), inputs).node
    return _ViewOutputs(_TraitNode(key: ObjectIdentifier(Trait.self), value: value, content: content,
                                   environment: inputs.environment))
  }
  /// Each element of the content gets the trait (a tag on a ForEach tags
  /// every row), as in SwiftUI.
  public static func _makeViewList(modifier: _GraphValue<Self>, inputs: _ViewListInputs,
                                   body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs {
    let value = modifier.value.value
    var inputs = inputs
    if let tag = (value as? _TagValue)?._tag { inputs.base.environment._enterRow(tag, isTag: true) }
    let nodes = body(_Graph(), inputs).nodes.map { n -> _ViewNode in
      _TraitNode(key: ObjectIdentifier(Trait.self), value: value, content: n, environment: inputs.base.environment)
    }
    return _ViewListOutputs(nodes)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

internal final class _TraitNode: _ViewNode {
  let key: ObjectIdentifier
  let value: Any
  init(key: ObjectIdentifier, value: Any, content: _ViewNode, environment: EnvironmentValues) {
    self.key = key
    self.value = value
    super.init(environment: environment, children: [content])
  }
  override var layoutPriority: Double {
    if key == ObjectIdentifier(LayoutPriorityTraitKey.self), let p = value as? Double { return p }
    return children[0].layoutPriority
  }
  override var layoutValues: [ObjectIdentifier: Any] {
    var v = children[0].layoutValues
    v[key] = value
    return v
  }
}

public struct LayoutPriorityTraitKey: _ViewTraitKey { public static let defaultValue: Double = 0 }
public struct ZIndexTraitKey: _ViewTraitKey { public static let defaultValue: Double = 0 }
public struct TagValueTraitKey<V: Hashable>: _ViewTraitKey {
  public enum Value { case untagged, tagged(V) }
  public static var defaultValue: Value { return .untagged }
}
public struct IsAuxiliaryContentTraitKey: _ViewTraitKey { public static let defaultValue = false }
public struct ListRowInsetsTraitKey: _ViewTraitKey { public static let defaultValue: EdgeInsets? = nil }
public struct ListRowBackgroundTraitKey: _ViewTraitKey { public static let defaultValue: AnyView? = nil }
public struct TransitionTraitKey: _ViewTraitKey { public static let defaultValue = AnyTransition.opacity }

/// `tag(_:includeOptional:)`: the tag, also as the Optional it may be
/// selected through.
@frozen
public struct _TagTraitWritingModifier<Tag: Hashable>: ViewModifier {
  public var tag: Tag
  public var includeOptional: Bool
  @inlinable public init(tag: Tag, includeOptional: Bool) {
    self.tag = tag
    self.includeOptional = includeOptional
  }
  private var value: _TraitWritingModifier<TagValueTraitKey<Tag>> { return .init(value: .tagged(tag)) }
  private var optional: _TraitWritingModifier<TagValueTraitKey<Tag?>> { return .init(value: includeOptional ? .tagged(tag) : .untagged) }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    return _TraitWritingModifier._makeView(modifier: _GraphValue({ m.optional }), inputs: inputs) { _, i in
      _TraitWritingModifier._makeView(modifier: _GraphValue({ m.value }), inputs: i, body: body)
    }
  }
  public static func _makeViewList(modifier: _GraphValue<Self>, inputs: _ViewListInputs,
                                   body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs {
    let m = modifier.value
    return _TraitWritingModifier._makeViewList(modifier: _GraphValue({ m.optional }), inputs: inputs) { _, i in
      _TraitWritingModifier._makeViewList(modifier: _GraphValue({ m.value }), inputs: i, body: body)
    }
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

extension View {
  @inlinable public func _trait<K: _ViewTraitKey>(_ key: K.Type, _ value: K.Value) -> some View {
    return modifier(_TraitWritingModifier<K>(value: value))
  }
  public func layoutPriority(_ value: Double) -> some View { return _trait(LayoutPriorityTraitKey.self, value) }
  public func zIndex(_ value: Double) -> some View { return _trait(ZIndexTraitKey.self, value) }
  /// The tag, also as the Optional it may be selected through (macOS 14
  /// and later: a Picker or List with an optional selection matches it).
  public func tag<V: Hashable>(_ tag: V) -> some View { return self.tag(tag, includeOptional: true) }
  public func tag<V: Hashable>(_ tag: V, includeOptional: Bool) -> some View {
    return _trait(TagValueTraitKey<V>.self, .tagged(tag))
      ._trait(TagValueTraitKey<V?>.self, includeOptional ? .tagged(tag) : .untagged)
  }
  public func listRowInsets(_ insets: EdgeInsets?) -> some View { return _trait(ListRowInsetsTraitKey.self, insets) }
  public func listRowBackground<V: View>(_ view: V?) -> some View {
    return _trait(ListRowBackgroundTraitKey.self, view.map { AnyView($0) })
  }
  public func transition(_ t: AnyTransition) -> some View { return _trait(TransitionTraitKey.self, t) }
  public func transition<T: Transition>(_ t: T) -> some View { return _trait(TransitionTraitKey.self, AnyTransition(t)) }
}

/// `.id(_:)`: a new identity is a new view (its state starts over).
@frozen
public struct IDView<Content: View, ID: Hashable>: View {
  public var content: Content
  public var id: ID
  @inlinable public init(_ content: Content, id: ID) {
    self.content = content
    self.id = id
  }
  public typealias Body = Never
  public var body: Never { fatalError("IDView has no body") }
  public static func _makeView(view: _GraphValue<IDView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let out = Content._makeView(view: _GraphValue({ v.content }), inputs: inputs.named("id:\(v.id.hashValue)"))
    out.node.identify(_Identity(place: inputs.base.path + "#id", id: AnyHashable(v.id), index: nil))
    return out
  }
  /// In a container the content's elements stay elements, under the new
  /// identity.
  public static func _makeViewList(view: _GraphValue<IDView>, inputs: _ViewListInputs) -> _ViewListOutputs {
    let v = view.value
    let out = Content._makeViewList(view: _GraphValue({ v.content }),
                                    inputs: _ViewListInputs(inputs.base.named("id:\(v.id.hashValue)")))
    for n in out.nodes { n.identify(_Identity(place: inputs.base.base.path + "#id", id: AnyHashable(v.id), index: nil)) }
    return out
  }
}
extension View {
  @inlinable public func id<ID: Hashable>(_ id: ID) -> some View { return IDView(self, id: id) }
}
