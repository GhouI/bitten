// NavigationSplitView: a sidebar, a detail and maybe a column between them,
// with dividers to drag and columns that can be hidden; and the titles
// views give their window.

import AppKit
import CoreGraphics
import Foundation

public struct NavigationSplitViewVisibility: Equatable, Codable, Sendable {
  private enum Kind: Int, Codable { case automatic, all, doubleColumn, detailOnly }
  private let kind: Kind
  private init(_ kind: Kind) { self.kind = kind }
  /// (On macOS, all the columns.)
  public static var automatic: NavigationSplitViewVisibility { return .init(.automatic) }
  public static var all: NavigationSplitViewVisibility { return .init(.all) }
  /// The two last columns of three; both of two.
  public static var doubleColumn: NavigationSplitViewVisibility { return .init(.doubleColumn) }
  public static var detailOnly: NavigationSplitViewVisibility { return .init(.detailOnly) }
}
public struct NavigationSplitViewColumn: Hashable, Sendable {
  let id: Int
  public static var sidebar: NavigationSplitViewColumn { return .init(id: 0) }
  public static var content: NavigationSplitViewColumn { return .init(id: 1) }
  public static var detail: NavigationSplitViewColumn { return .init(id: 2) }
}

public struct NavigationSplitView<Sidebar: View, Content: View, Detail: View>: View {
  let visibility: Binding<NavigationSplitViewVisibility>?
  let sidebar: Sidebar, content: Content, detail: Detail
  public typealias Body = Never
  public var body: Never { return fatalError("NavigationSplitView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<NavigationSplitView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let context = inputs.base.context
    let own = context.store(inputs.base.path + "#visibility") { _Box(NavigationSplitViewVisibility.automatic) }
    let three = Content.self != EmptyView.self
    let shown = v.visibility?.wrappedValue ?? own.value
    let hasSidebar = shown == .automatic || shown == .all || (shown == .doubleColumn && !three)
    var columns: [_ViewNode] = []
    if hasSidebar { columns.append(_column(v.sidebar, "sidebar", _ColumnWidth(min: 180, ideal: 220, max: 400), inputs)) }
    if three && shown != .detailOnly { columns.append(_column(v.content, "content", _ColumnWidth(min: 180, ideal: 260, max: nil), inputs)) }
    columns.append(_column(v.detail, "detail", nil, inputs))
    let sizes = context.store(inputs.base.path + "#split\(columns.count)") { _SplitSizes() }
    let split = _SplitNode(axis: .horizontal, sizes: sizes, environment: inputs.environment, children: columns)
    split.changed = { [weak context] in context?.invalidate() }
    let binding = v.visibility
    return _ViewOutputs(_SidebarNode(content: split, environment: inputs.environment) { [weak context] in
      let next: NavigationSplitViewVisibility = hasSidebar ? (three ? .doubleColumn : .detailOnly) : .all
      own.value = next
      binding?.wrappedValue = next
      context?.invalidate()
    })
  }
  /// A column's content in a frame of the width it asks for, or the usual one.
  private static func _column<V: View>(_ view: V, _ name: String, _ usual: _ColumnWidth?, _ inputs: _ViewInputs) -> _ViewNode {
    var inside = inputs.named(name)
    inside.environment._inSidebar = name == "sidebar"
    let node = _makeNode(view, inputs: inside)
    let w = _columnWidth(node) ?? usual
    return _FrameNode(minW: w?.min, idealW: w?.ideal, maxW: w?.max ?? .infinity, minH: nil, idealH: nil, maxH: .infinity,
                      alignment: name == "detail" ? .center : .topLeading, environment: inputs.environment, children: [node])
  }
}
extension NavigationSplitView {
  public init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder content: () -> Content, @ViewBuilder detail: () -> Detail) {
    visibility = nil
    self.sidebar = sidebar()
    self.content = content()
    self.detail = detail()
  }
  public init(columnVisibility: Binding<NavigationSplitViewVisibility>, @ViewBuilder sidebar: () -> Sidebar,
              @ViewBuilder content: () -> Content, @ViewBuilder detail: () -> Detail) {
    visibility = columnVisibility
    self.sidebar = sidebar()
    self.content = content()
    self.detail = detail()
  }
  public init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) where Content == EmptyView {
    self.init(sidebar: sidebar, content: { EmptyView() }, detail: detail)
  }
  public init(columnVisibility: Binding<NavigationSplitViewVisibility>, @ViewBuilder sidebar: () -> Sidebar,
              @ViewBuilder detail: () -> Detail) where Content == EmptyView {
    self.init(columnVisibility: columnVisibility, sidebar: sidebar, content: { EmptyView() }, detail: detail)
  }
  // The compact column is for windows too narrow for two: macOS has none.
  public init(preferredCompactColumn: Binding<NavigationSplitViewColumn>, @ViewBuilder sidebar: () -> Sidebar,
              @ViewBuilder content: () -> Content, @ViewBuilder detail: () -> Detail) {
    self.init(sidebar: sidebar, content: content, detail: detail)
  }
  public init(columnVisibility: Binding<NavigationSplitViewVisibility>, preferredCompactColumn: Binding<NavigationSplitViewColumn>,
              @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder content: () -> Content, @ViewBuilder detail: () -> Detail) {
    self.init(columnVisibility: columnVisibility, sidebar: sidebar, content: content, detail: detail)
  }
  public init(preferredCompactColumn: Binding<NavigationSplitViewColumn>, @ViewBuilder sidebar: () -> Sidebar,
              @ViewBuilder detail: () -> Detail) where Content == EmptyView {
    self.init(sidebar: sidebar, detail: detail)
  }
  public init(columnVisibility: Binding<NavigationSplitViewVisibility>, preferredCompactColumn: Binding<NavigationSplitViewColumn>,
              @ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) where Content == EmptyView {
    self.init(columnVisibility: columnVisibility, sidebar: sidebar, detail: detail)
  }
}

/// A split view whose sidebar `toggleSidebar(_:)` shows and hides.
internal final class _SidebarNode: _ViewNode {
  let toggle: () -> Void
  init(content: _ViewNode, environment: EnvironmentValues, toggle: @escaping () -> Void) {
    self.toggle = toggle
    super.init(environment: environment, children: [content])
  }
}

struct _ColumnWidth {
  var min: CGFloat?, ideal: CGFloat, max: CGFloat?
}
struct _ColumnWidthKey: _ViewTraitKey { static var defaultValue: _ColumnWidth? { return nil } }
/// The width a column's content asks for, looking through what wraps it.
private func _columnWidth(_ node: _ViewNode) -> _ColumnWidth? {
  if let w = node.layoutValues[ObjectIdentifier(_ColumnWidthKey.self)] as? _ColumnWidth { return w }
  return node.children.count == 1 ? _columnWidth(node.children[0]) : nil
}

public protocol NavigationSplitViewStyle {}
public struct AutomaticNavigationSplitViewStyle: NavigationSplitViewStyle { public init() {} }
public struct BalancedNavigationSplitViewStyle: NavigationSplitViewStyle { public init() {} }
public struct ProminentDetailNavigationSplitViewStyle: NavigationSplitViewStyle { public init() {} }
extension NavigationSplitViewStyle where Self == AutomaticNavigationSplitViewStyle {
  public static var automatic: AutomaticNavigationSplitViewStyle { return .init() }
}
extension NavigationSplitViewStyle where Self == BalancedNavigationSplitViewStyle {
  public static var balanced: BalancedNavigationSplitViewStyle { return .init() }
}
extension NavigationSplitViewStyle where Self == ProminentDetailNavigationSplitViewStyle {
  public static var prominentDetail: ProminentDetailNavigationSplitViewStyle { return .init() }
}

extension View {
  /// (On macOS the styles look the same: columns beside each other.)
  public func navigationSplitViewStyle<S: NavigationSplitViewStyle>(_ style: S) -> some View { return self }
  public func navigationSplitViewColumnWidth(_ width: CGFloat) -> some View {
    return _trait(_ColumnWidthKey.self, _ColumnWidth(min: width, ideal: width, max: width))
  }
  public func navigationSplitViewColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View {
    return _trait(_ColumnWidthKey.self, _ColumnWidth(min: min, ideal: ideal, max: max))
  }
}

// MARK: - titles

/// Names the window that shows it, in its title or its subtitle.
internal final class _TitleNode: _ViewNode {
  let title: String?, subtitle: String?
  init(title: String?, subtitle: String?, content: _ViewNode, environment: EnvironmentValues) {
    self.title = title
    self.subtitle = subtitle
    super.init(environment: environment, children: [content])
  }
}
private struct _TitleModifier: ViewModifier {
  var title: Text?, subtitle: Text?
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    return _ViewOutputs(_TitleNode(title: m.title?._string, subtitle: m.subtitle?._string, content: body(_Graph(), inputs).node,
                                   environment: inputs.environment))
  }
}
extension View {
  public func navigationTitle(_ title: Text) -> some View { return modifier(_TitleModifier(title: title)) }
  public func navigationTitle(_ titleKey: LocalizedStringKey) -> some View { return navigationTitle(Text(titleKey)) }
  @_disfavoredOverload
  public func navigationTitle<S: StringProtocol>(_ title: S) -> some View { return navigationTitle(Text(title)) }
  public func navigationTitle(_ title: Binding<String>) -> some View { return navigationTitle(Text(title.wrappedValue)) }
  public func navigationSubtitle(_ subtitle: Text) -> some View { return modifier(_TitleModifier(subtitle: subtitle)) }
  public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View { return navigationSubtitle(Text(subtitleKey)) }
  @_disfavoredOverload
  public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View { return navigationSubtitle(Text(subtitle)) }
}

/// What a hosting view passes on to its window.
public struct NSHostingSceneBridgingOptions: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static var title: NSHostingSceneBridgingOptions { return .init(rawValue: 1 << 0) }
  public static var toolbars: NSHostingSceneBridgingOptions { return .init(rawValue: 1 << 1) }
  public static var all: NSHostingSceneBridgingOptions { return [.title, .toolbars] }
}

extension _HostingViewBase {
  /// Gives the window the titles in the tree: the last column's, and in it
  /// the innermost. Without any it has its own again.
  func _bridgeTitles(_ root: _ViewNode) {
    guard _bridging.contains(.title), let w = window else { return }
    var title: String?, subtitle: String?
    func find(_ n: _ViewNode) {
      if let t = n as? _TitleNode {
        if let s = t.title { title = s }
        if let s = t.subtitle { subtitle = s }
      }
      for c in n.children { find(c) }
    }
    find(root)
    if title != nil && _ownTitle == nil { _ownTitle = w.title }
    if let t = title ?? _ownTitle, t != w.title { w.title = t }
    if title == nil { _ownTitle = nil }
    if subtitle != nil || _bridgedSubtitle { w.subtitle = subtitle ?? "" }
    _bridgedSubtitle = subtitle != nil
  }
  func _sidebar(_ node: _ViewNode) -> _SidebarNode? {
    if let s = node as? _SidebarNode { return s }
    for c in node.children { if let s = _sidebar(c) { return s } }
    return nil
  }
}
