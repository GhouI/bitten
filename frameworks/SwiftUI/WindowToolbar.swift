// The window's toolbar: what the views in a window put in it, shown by an
// NSToolbar, and the row of buttons a sheet has instead.

import CoreGraphics
import Dispatch

struct _InSheetKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
  /// Set in a sheet, which shows toolbar content in a row at its bottom.
  internal var _inSheet: Bool {
    get { return self[_InSheetKey.self] }
    set { self[_InSheetKey.self] = newValue }
  }
}

/// Toolbar content where a view declares it; the host shows it in its
/// window's toolbar.
internal final class _ToolbarNode: _ViewNode {
  var entries: [_ToolbarEntry] = []
  /// The visibility asked for, and whether the sidebar's button is not wanted.
  var visibility = Visibility.automatic
  var removesSidebarToggle = false
  init(content: _ViewNode, environment: EnvironmentValues) { super.init(environment: environment, children: [content]) }
}

/// The search field of `searchable` in a toolbar.
internal struct _ToolbarSearchField: View {
  let text: Binding<String>
  let prompt: String
  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(prompt, text: text)
    }.frame(width: 190)
  }
}

/// The parts of a toolbar, from its leading to its trailing edge.
internal enum _ToolbarSection: Int {
  case navigation, center, primary, other, search
}
extension ToolbarItemPlacement {
  internal var _section: _ToolbarSection {
    switch self {
    case .navigation: return .navigation
    case .principal, .status: return .center
    case .primaryAction: return .primary
    case ._search: return .search
    default: return .other
    }
  }
}

/// A toolbar made of SwiftUI content.
@MainActor
internal final class _ToolbarBridge: NSObject, @preconcurrency NSToolbarDelegate {
  let toolbar: NSToolbar = NSToolbar(identifier: "SwiftUI.toolbar")!
  private var ids: [String] = []
  private var items: [String: NSToolbarItem] = [:]
  private var hosts: [String: NSHostingView<AnyView>] = [:]

  override init() {
    super.init()
    toolbar.delegate = self
  }

  func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: String, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
    return items[identifier]
  }
  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [String] { return ids }
  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [String] { return ids }

  /// Shows `entries`: those there already get their new content, in the
  /// same views, so that what is typed or chosen in them stays.
  func update(_ entries: [_ToolbarEntry]) {
    let space = NSToolbarFlexibleSpaceItemIdentifier as String
    var wanted: [String] = [], section = _ToolbarSection.navigation, kept: Set<String> = []
    for entry in entries.enumerated().sorted(by: { ($0.element.placement._section.rawValue, $0.offset) < ($1.element.placement._section.rawValue, $1.offset) }) {
      let e = entry.element, to = e.placement._section
      // What is in the middle has room on both sides; without it all but
      // the navigation items are at the trailing edge.
      if section == .navigation && to != .navigation { wanted.append(space) }
      if section == .center && to.rawValue > section.rawValue { wanted.append(space) }
      section = to
      var id = "SwiftUI." + (e.id ?? e.key)
      while kept.contains(id) { id += "'" }
      kept.insert(id)
      wanted.append(id)
      show(e, as: id)
    }
    if section == .center { wanted.append(space) }
    for id in items.keys where !kept.contains(id) {
      items[id] = nil
      hosts[id] = nil
    }
    if wanted == ids { return }
    ids = wanted
    while !toolbar.items.isEmpty { toolbar.removeItem(at: 0) }
    for (i, id) in wanted.enumerated() { toolbar.insertItem(withItemIdentifier: id, at: i) }
  }

  private func show(_ e: _ToolbarEntry, as id: String) {
    let content = e.make()
    let view = AnyView(HStack(spacing: 8) { content })
    if let host = hosts[id] {
      host._environment = e.environment
      host.rootView = view
    } else {
      let host = NSHostingView(rootView: view)
      host._environment = e.environment
      let item: NSToolbarItem = NSToolbarItem(itemIdentifier: id)!
      item.view = host
      hosts[id] = host
      items[id] = item
    }
    guard let item = items[id] else { return }
    // Its name and what it does, for the menu of what there is no room for.
    let entries = _menuItems(content)
    let title = entries.first(where: { !$0.title.isEmpty })?.title ?? ""
    item.label = title
    if entries.isEmpty {
      item.menuFormRepresentation = nil
    } else {
      let menu = _bn_contextMenu(entries)
      let form = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      form.submenu = menu
      item.menuFormRepresentation = entries.count == 1 ? menu.items.first ?? form : form
    }
  }
}

extension _HostingViewBase {
  /// Shows the toolbar content in the tree in the window's toolbar. The
  /// window is given a toolbar when there is some and it has none.
  func _bridgeToolbar(_ root: _ViewNode) {
    guard _bridging.contains(.toolbars), let w = window else { return }
    var entries: [_ToolbarEntry] = [], isHidden = false, wantsToggle = true
    func find(_ n: _ViewNode) {
      for c in n.children { find(c) }
      guard let t = n as? _ToolbarNode else { return }
      entries += t.entries.filter { !$0.isHidden }
      if t.visibility != .automatic { isHidden = t.visibility == .hidden }
      if t.removesSidebarToggle { wantsToggle = false }
    }
    find(root)
    if wantsToggle, _sidebar(root) != nil {
      entries.insert(_ToolbarEntry(id: "sidebarToggle", placement: .navigation, make: { [weak self] in
        AnyView(Button { self?.toggleSidebar(nil) } label: { Label("Toggle Sidebar", systemImage: "sidebar.left") })
      }, environment: _toolbarEnvironment(root.environment)), at: 0)
    }
    if entries.isEmpty && _toolbarBridge == nil { return }
    let bridge = _toolbarBridge ?? _ToolbarBridge()
    _toolbarBridge = bridge
    // Changing the toolbar lays the window out, which this may be part of.
    DispatchQueue.main.async { [weak w] in
      MainActor.assumeIsolated {
        bridge.update(entries)
        guard let w = w else { return }
        if w.toolbar == nil && !entries.isEmpty { w.toolbar = bridge.toolbar }
        guard w.toolbar === bridge.toolbar else { return }
        if entries.isEmpty { w.toolbar = nil } else if bridge.toolbar.isVisible == isHidden { bridge.toolbar.isVisible = !isHidden }
      }
    }
  }
}

/// The environment of toolbar content: labels are icons there and buttons
/// have no border of their own.
internal func _toolbarEnvironment(_ environment: EnvironmentValues) -> EnvironmentValues {
  var e = environment
  e._labelStyle = .iconOnly
  e._buttonStyle = .borderless
  e._customButtonStyle = nil
  e._keyboardShortcut = nil
  return e
}

/// A sheet's toolbar content, in a row under it: destructive actions at the
/// leading edge, then cancelling and confirming ones at the trailing edge.
internal func _sheetToolbar(_ content: _ViewNode, _ entries: [_ToolbarEntry], inputs: _ViewInputs) -> _ViewNode {
  func nodes(_ placements: (ToolbarItemPlacement) -> Bool, prominent: Bool = false) -> [_ViewNode] {
    return entries.filter { !$0.isHidden && placements($0.placement) }.map { e in
      var inner = inputs.named(e.key)
      if prominent { inner.environment._buttonStyle = .prominent }
      return _makeNode(e.make(), inputs: inner)
    }
  }
  let row = nodes { $0 == .destructiveAction }
    + nodes { $0 != .destructiveAction && $0 != .cancellationAction && $0 != .confirmationAction }
    + [_SpacerNode(minLength: 0, environment: inputs.environment)]
    + nodes { $0 == .cancellationAction }
    + nodes({ $0 == .confirmationAction }, prominent: true)
  let bar = _PaddingNode(insets: EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 16), environment: inputs.environment,
                         children: [_StackNode(axis: .horizontal, alignment: .center, spacing: 8, environment: inputs.environment, children: row)])
  return _StackNode(axis: .vertical, alignment: .center, spacing: 0, environment: inputs.environment,
                    children: [content, _DividerNode(environment: inputs.environment), bar])
}

/// How much of a toolbar is shown, and which of its standard items.
private struct _ToolbarOptionsModifier: ViewModifier {
  var visibility = Visibility.automatic
  var removesSidebarToggle = false
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let node = _ToolbarNode(content: body(_Graph(), inputs).node, environment: inputs.environment)
    node.visibility = modifier.value.visibility
    node.removesSidebarToggle = modifier.value.removesSidebarToggle
    return _ViewOutputs(node)
  }
}
extension View {
  public func toolbar(removing defaultItemKind: ToolbarDefaultItemKind?) -> some View {
    return modifier(_ToolbarOptionsModifier(removesSidebarToggle: defaultItemKind?.id == ToolbarDefaultItemKind.sidebarToggle.id))
  }
  public func toolbar(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
    return modifier(_ToolbarOptionsModifier(visibility: visibility))
  }
  public func toolbarVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View {
    return modifier(_ToolbarOptionsModifier(visibility: visibility))
  }
  /// (A window's toolbar has the window's background.)
  public func toolbarBackground(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { return self }
  public func toolbarBackground<S: ShapeStyle>(_ style: S, for bars: ToolbarPlacement...) -> some View { return self }
}

// MARK: - toolbar content's modifiers

/// Toolbar content whose items a modifier changes.
internal struct _ModifiedToolbarContent<Content: ToolbarContent>: ToolbarContent {
  let content: Content
  let change: (inout _ToolbarEntry) -> Void
  typealias Body = Never
  var body: Never { return fatalError("no body") }
  static func _makeContent(content: _GraphValue<Self>, inputs: _GraphInputs, resolved: inout _ToolbarItemList) {
    let me = content.value, before = resolved.items.count
    Content._makeContent(content: _GraphValue({ me.content }), inputs: inputs, resolved: &resolved)
    for i in before..<resolved.items.count { me.change(&resolved.items[i]) }
  }
}
extension _ModifiedToolbarContent: CustomizableToolbarContent where Content: CustomizableToolbarContent {}

extension ToolbarContent {
  public func hidden(_ hidden: Bool = true) -> some ToolbarContent {
    return _ModifiedToolbarContent(content: self) { if hidden { $0.isHidden = true } }
  }
  /// (Items have no background of their own here.)
  public func sharedBackgroundVisibility(_ visibility: Visibility) -> some ToolbarContent {
    return _ModifiedToolbarContent(content: self) { _ in }
  }
}
extension CustomizableToolbarContent {
  public func hidden(_ hidden: Bool = true) -> some CustomizableToolbarContent {
    return _ModifiedToolbarContent(content: self) { if hidden { $0.isHidden = true } }
  }
  public func sharedBackgroundVisibility(_ visibility: Visibility) -> some CustomizableToolbarContent {
    return _ModifiedToolbarContent(content: self) { _ in }
  }
}

extension _ConditionalContent where TrueContent: ToolbarContent, FalseContent: ToolbarContent {
  @usableFromInline internal init(storage: Storage) { self.storage = storage }
}
extension _ConditionalContent: ToolbarContent where TrueContent: ToolbarContent, FalseContent: ToolbarContent {
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public static func _makeContent(content: _GraphValue<Self>, inputs: _GraphInputs, resolved: inout _ToolbarItemList) {
    switch content.value.storage {
    case .trueContent(let t): TrueContent._makeContent(content: _GraphValue({ t }), inputs: inputs, resolved: &resolved)
    case .falseContent(let f): FalseContent._makeContent(content: _GraphValue({ f }), inputs: inputs, resolved: &resolved)
    }
  }
}
extension _ConditionalContent: CustomizableToolbarContent
where TrueContent: CustomizableToolbarContent, FalseContent: CustomizableToolbarContent {}

extension ToolbarContentBuilder {
  @_disfavoredOverload
  public static func buildBlock<Content: ToolbarContent>(_ content: Content) -> some ToolbarContent { return content }
  @_disfavoredOverload
  public static func buildBlock<Content: CustomizableToolbarContent>(_ content: Content) -> some CustomizableToolbarContent { return content }
  public static func buildIf<Content: ToolbarContent>(_ content: Content?) -> Content? { return content }
  public static func buildEither<TrueContent: ToolbarContent, FalseContent: ToolbarContent>(first: TrueContent)
    -> _ConditionalContent<TrueContent, FalseContent> {
    return _ConditionalContent(storage: .trueContent(first))
  }
  public static func buildEither<TrueContent: ToolbarContent, FalseContent: ToolbarContent>(second: FalseContent)
    -> _ConditionalContent<TrueContent, FalseContent> {
    return _ConditionalContent(storage: .falseContent(second))
  }
}
