// Views made from collections whose rows a list can move, delete and insert
// into: DynamicViewContent, its actions and swipe actions.

import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

/// A view that shows the elements of a collection.
public protocol DynamicViewContent: View {
  associatedtype Data: Collection
  var data: Data { get }
}
extension ForEach: DynamicViewContent where Content: View {}
extension ModifiedContent: DynamicViewContent where Content: DynamicViewContent, Modifier: ViewModifier {
  public var data: Content.Data { return content.data }
}

// Programs write some of these traits themselves (the modifiers are inlined
// into them), so the values have the types they have on macOS.
public struct OnDeleteTraitKey: _ViewTraitKey {
  public static var defaultValue: ((IndexSet) -> Void)? { return nil }
}
public struct OnMoveTraitKey: _ViewTraitKey {
  public static var defaultValue: ((IndexSet, Int) -> Void)? { return nil }
}
public struct OnInsertTraitKey: _ViewTraitKey {
  public static var defaultValue: OnInsertConfiguration? { return nil }
}
public struct OnInsertConfiguration {
  let types: [String]
  let action: (Int, [NSItemProvider]) -> Void
}
public struct IsDeleteDisabledTraitKey: _ViewTraitKey { public static let defaultValue = false }
public struct IsMoveDisabledTraitKey: _ViewTraitKey { public static let defaultValue = false }

extension DynamicViewContent {
  /// Rows can be swiped away, or deleted with the Edit menu's Delete.
  public func onDelete(perform action: ((IndexSet) -> Void)?) -> some DynamicViewContent {
    return modifier(_TraitWritingModifier<OnDeleteTraitKey>(value: action))
  }
  /// Rows can be dragged to another place among them.
  public func onMove(perform action: ((IndexSet, Int) -> Void)?) -> some DynamicViewContent {
    return modifier(_TraitWritingModifier<OnMoveTraitKey>(value: action))
  }
  /// What is dropped between two rows goes to `action` with its place.
  public func onInsert(of supportedContentTypes: [UTType], perform action: @escaping (Int, [NSItemProvider]) -> Void)
    -> some DynamicViewContent {
    return onInsert(of: supportedContentTypes.map { $0.identifier }, perform: action)
  }
  public func onInsert(of acceptedTypeIdentifiers: [String], perform action: @escaping (Int, [NSItemProvider]) -> Void)
    -> some DynamicViewContent {
    return modifier(_OnInsertModifier(value: OnInsertConfiguration(types: acceptedTypeIdentifiers, action: action)))
  }
}
extension View {
  public func deleteDisabled(_ isDisabled: Bool) -> some View { return _trait(IsDeleteDisabledTraitKey.self, isDisabled) }
  public func moveDisabled(_ isDisabled: Bool) -> some View { return _trait(IsMoveDisabledTraitKey.self, isDisabled) }
  /// Buttons a swipe from `edge` shows beside the row.
  public func swipeActions<T: View>(edge: HorizontalEdge = .trailing, allowsFullSwipe: Bool = true,
                                    @ViewBuilder content: () -> T) -> some View {
    return modifier(_SwipeActionsModifier(edge: edge, full: allowsFullSwipe, actions: content()))
  }
}

/// The insertion trait; with no elements, a mark of where they would be.
private struct _OnInsertModifier: ViewModifier {
  let value: OnInsertConfiguration
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return body(_Graph(), inputs)
  }
  static func _makeViewList(modifier: _GraphValue<Self>, inputs: _ViewListInputs,
                            body: @escaping (_Graph, _ViewListInputs) -> _ViewListOutputs) -> _ViewListOutputs {
    let value = modifier.value.value, env = inputs.base.environment
    let nodes = body(_Graph(), inputs).nodes
    func trait(_ n: _ViewNode) -> _ViewNode {
      return _TraitNode(key: ObjectIdentifier(OnInsertTraitKey.self), value: value, content: n, environment: env)
    }
    if nodes.isEmpty && env._listStyle != nil { return _ViewListOutputs([trait(_NoRowsNode(environment: env))]) }
    return _ViewListOutputs(nodes.map(trait))
  }
}
/// Stands in a list for a collection with no elements that takes drops.
internal final class _NoRowsNode: _ViewNode {
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { return ._zero }
}

private struct _SwipeActionsModifier<Actions: View>: ViewModifier {
  let edge: HorizontalEdge, full: Bool, actions: Actions
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value, content = body(_Graph(), inputs).node
    guard inputs.environment._listStyle != nil else { return _ViewOutputs(content) }
    var buttons: [_ButtonNode] = []
    func find(_ n: _ViewNode) {
      if let b = n as? _ButtonNode { buttons.append(b) } else { n.children.forEach(find) }
    }
    _makeNodes(m.actions, inputs: inputs.named("swipe\(m.edge)")).forEach(find)
    return _ViewOutputs(_SwipeActionsNode(edge: m.edge, full: m.full, buttons: buttons, content: content,
                                          environment: inputs.environment))
  }
}
internal final class _SwipeActionsNode: _ViewNode {
  let edge: HorizontalEdge, full: Bool, buttons: [_ButtonNode]
  init(edge: HorizontalEdge, full: Bool, buttons: [_ButtonNode], content: _ViewNode, environment: EnvironmentValues) {
    self.edge = edge
    self.full = full
    self.buttons = buttons
    super.init(environment: environment, children: [content])
  }
}

// MARK: - which element a node shows

/// The place in the tree of a ForEach (or `.id(_:)`), and the identity it
/// gave a node; `index` is the element's in a ForEach's data.
internal struct _Identity {
  let place: String
  let id: AnyHashable
  let index: Int?
}
extension _ViewNode {
  /// (A node kept from the last build has this place's last answer.)
  func identify(_ identity: _Identity) {
    if let i = identities.firstIndex(where: { $0.place == identity.place }) { identities[i] = identity } else { identities.append(identity) }
  }
}

/// What a list needs to know of a row: read from what wraps its content.
internal struct _RowTraits {
  /// The elements the row belongs to, innermost first.
  var elements: [_Identity] = []
  var insets: EdgeInsets?
  var background: AnyView?
  var separators: [VerticalEdge.Set.RawValue: Visibility] = [:]
  var separatorColor: Color?
  var leading: [_SwipeActionsNode] = [], trailing: [_SwipeActionsNode] = []
  var link: _LinkNode?
  var badge: Text?
  var isMoveDisabled = false, isDeleteDisabled = false, isPlaceholder = false
  /// The actions, each with the element it is about.
  var move: (action: (IndexSet, Int) -> Void, element: _Identity)?
  var delete: (action: (IndexSet) -> Void, element: _Identity)?
  var insert: (configuration: OnInsertConfiguration, element: _Identity?)?

  init(_ row: _ViewNode) {
    var moves: ((IndexSet, Int) -> Void)?, deletes: ((IndexSet) -> Void)?, inserts: OnInsertConfiguration?
    var node = row
    while true {
      // An action is about the elements of the ForEach it was given to: the
      // outermost made inside it.
      if let e = node.identities.last(where: { $0.index != nil }) {
        if let a = moves, move == nil { move = (a, e) }
        if let a = deletes, delete == nil { delete = (a, e) }
        if let c = inserts, insert == nil { insert = (c, e) }
        moves = nil
        deletes = nil
        inserts = nil
      }
      elements.insert(contentsOf: node.identities.filter { $0.index != nil }, at: 0)
      if let t = node as? _TraitNode {
        switch t.key {
        case ObjectIdentifier(OnMoveTraitKey.self): moves = moves ?? (t.value as? OnMoveTraitKey.Value ?? nil)
        case ObjectIdentifier(OnDeleteTraitKey.self): deletes = deletes ?? (t.value as? OnDeleteTraitKey.Value ?? nil)
        case ObjectIdentifier(OnInsertTraitKey.self): inserts = inserts ?? (t.value as? OnInsertConfiguration)
        case ObjectIdentifier(IsMoveDisabledTraitKey.self): isMoveDisabled = isMoveDisabled || t.value as? Bool == true
        case ObjectIdentifier(IsDeleteDisabledTraitKey.self): isDeleteDisabled = isDeleteDisabled || t.value as? Bool == true
        case ObjectIdentifier(ListRowInsetsTraitKey.self): insets = insets ?? (t.value as? EdgeInsets)
        case ObjectIdentifier(_BadgeTraitKey.self): badge = badge ?? (t.value as? Text)
        case ObjectIdentifier(ListRowBackgroundTraitKey.self): background = background ?? (t.value as? AnyView)
        case ObjectIdentifier(_ListRowSeparatorTraitKey.self):
          if let s = t.value as? _ListRowSeparator {
            for e in [VerticalEdge.Set.top, .bottom] where s.edges.contains(e) {
              if let v = s.visibility, separators[e.rawValue] == nil { separators[e.rawValue] = v }
            }
            separatorColor = separatorColor ?? s.color
          }
        default: break
        }
      } else if let s = node as? _SwipeActionsNode {
        if s.edge == .leading { leading.append(s) } else { trailing.append(s) }
      } else if let l = node as? _LinkNode {
        link = link ?? l
      } else if node is _NoRowsNode {
        isPlaceholder = true
        if let c = inserts { insert = (c, nil) }
      }
      guard node.children.count == 1, !(node is _StackNode || node is _ScrollNode || node is _ButtonNode) else { break }
      node = node.children[0]
    }
    if link == nil { link = _RowTraits.link(in: row) }
  }
  private static func link(in node: _ViewNode) -> _LinkNode? {
    if let l = node as? _LinkNode { return l }
    for c in node.children { if let l = link(in: c) { return l } }
    return nil
  }
}

internal struct _ListRowSeparator { var edges: VerticalEdge.Set, visibility: Visibility?, color: Color? }
internal struct _ListRowSeparatorTraitKey: _ViewTraitKey { static var defaultValue: _ListRowSeparator? { return nil } }

/// A navigation link: clicked anywhere on it in a list, a row follows it, or
/// becomes the selection when its value can be one.
internal final class _LinkNode: _ViewNode {
  let value: AnyHashable?
  let follow: () -> Void
  init(value: AnyHashable?, follow: @escaping () -> Void, content: _ViewNode, environment: EnvironmentValues) {
    self.value = value
    self.follow = follow
    super.init(environment: environment, children: [content])
  }
}
internal struct _LinkModifier: ViewModifier {
  let value: AnyHashable?
  let follow: () -> Void
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    return _ViewOutputs(_LinkNode(value: m.value, follow: m.follow, content: body(_Graph(), inputs).node,
                                  environment: inputs.environment))
  }
}
