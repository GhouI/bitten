// List: rows in a scroll view, with a selection, sections, swipe actions,
// and rows that can be dragged, deleted and dropped between.

import AppKit
import CoreGraphics
import Foundation

public struct List<SelectionValue: Hashable, Content: View>: View {
  let content: Content
  let selection: _ListSelection?
  internal init(_ selection: _ListSelection?, _ content: Content) {
    self.selection = selection
    self.content = content
  }
  public typealias Body = Never
  public var body: Never { return fatalError("List has no body") }
  nonisolated public static func _makeView(view: _GraphValue<List>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return _ViewOutputs(_makeList(v.selection, style: inputs.environment._listStyle ?? .automatic, inputs: inputs) {
      _makeNodes(v.content, inputs: $0)
    })
  }
}

/// Reads and changes a selection, whatever its values are.
internal struct _ListSelection {
  let type: Any.Type
  let read: () -> Set<AnyHashable>
  let write: (Set<AnyHashable>) -> Void
  let isMultiple: Bool, canBeEmpty: Bool
  /// A tag or an identity as a value of the selection's type, if it can be.
  let value: (AnyHashable) -> AnyHashable?

  private static func convert<V: Hashable>(_: V.Type) -> (AnyHashable) -> AnyHashable? {
    return { ($0.base as? V).map { AnyHashable($0) } }
  }
  static func one<V: Hashable>(_ b: Binding<V?>) -> _ListSelection {
    return _ListSelection(type: V.self, read: { b.wrappedValue.map { [AnyHashable($0)] } ?? [] },
                          write: { b.wrappedValue = $0.first?.base as? V }, isMultiple: false, canBeEmpty: true, value: convert(V.self))
  }
  static func always<V: Hashable>(_ b: Binding<V>) -> _ListSelection {
    return _ListSelection(type: V.self, read: { [AnyHashable(b.wrappedValue)] },
                          write: { if let v = $0.first?.base as? V { b.wrappedValue = v } },
                          isMultiple: false, canBeEmpty: false, value: convert(V.self))
  }
  static func many<V: Hashable>(_ b: Binding<Set<V>>) -> _ListSelection {
    return _ListSelection(type: V.self, read: { Set(b.wrappedValue.map { AnyHashable($0) }) },
                          write: { b.wrappedValue = Set($0.compactMap { $0.base as? V }) },
                          isMultiple: true, canBeEmpty: true, value: convert(V.self))
  }
}

extension List {
  public init(selection: Binding<SelectionValue?>?, @ViewBuilder content: () -> Content) {
    self.init(selection.map { .one($0) }, content())
  }
  public init(selection: Binding<Set<SelectionValue>>?, @ViewBuilder content: () -> Content) {
    self.init(selection.map { .many($0) }, content())
  }
  // (A binding of a set is the selection of several rows, not of one set.)
  @_disfavoredOverload
  public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) { self.init(.always(selection), content()) }

  public init<Data: RandomAccessCollection, RowContent: View>(
    _ data: Data, selection: Binding<Set<SelectionValue>>?, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
  where Content == ForEach<Data, Data.Element.ID, RowContent>, Data.Element: Identifiable {
    self.init(selection.map { .many($0) }, ForEach(data, content: rowContent))
  }
  public init<Data: RandomAccessCollection, RowContent: View>(
    _ data: Data, selection: Binding<SelectionValue?>?, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
  where Content == ForEach<Data, Data.Element.ID, RowContent>, Data.Element: Identifiable {
    self.init(selection.map { .one($0) }, ForEach(data, content: rowContent))
  }
  @_disfavoredOverload
  public init<Data: RandomAccessCollection, RowContent: View>(
    _ data: Data, selection: Binding<SelectionValue>, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
  where Content == ForEach<Data, Data.Element.ID, RowContent>, Data.Element: Identifiable {
    self.init(.always(selection), ForEach(data, content: rowContent))
  }
  public init<Data: RandomAccessCollection, ID: Hashable, RowContent: View>(
    _ data: Data, id: KeyPath<Data.Element, ID>, selection: Binding<Set<SelectionValue>>?,
    @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent) where Content == ForEach<Data, ID, RowContent> {
    self.init(selection.map { .many($0) }, ForEach(data, id: id, content: rowContent))
  }
  public init<Data: RandomAccessCollection, ID: Hashable, RowContent: View>(
    _ data: Data, id: KeyPath<Data.Element, ID>, selection: Binding<SelectionValue?>?,
    @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent) where Content == ForEach<Data, ID, RowContent> {
    self.init(selection.map { .one($0) }, ForEach(data, id: id, content: rowContent))
  }
  @_disfavoredOverload
  public init<Data: RandomAccessCollection, ID: Hashable, RowContent: View>(
    _ data: Data, id: KeyPath<Data.Element, ID>, selection: Binding<SelectionValue>,
    @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent) where Content == ForEach<Data, ID, RowContent> {
    self.init(.always(selection), ForEach(data, id: id, content: rowContent))
  }
  public init<RowContent: View>(_ data: Range<Int>, selection: Binding<Set<SelectionValue>>?,
                                @ViewBuilder rowContent: @escaping (Int) -> RowContent) where Content == ForEach<Range<Int>, Int, RowContent> {
    self.init(selection.map { .many($0) }, ForEach(data, content: rowContent))
  }
  public init<RowContent: View>(_ data: Range<Int>, selection: Binding<SelectionValue?>?,
                                @ViewBuilder rowContent: @escaping (Int) -> RowContent) where Content == ForEach<Range<Int>, Int, RowContent> {
    self.init(selection.map { .one($0) }, ForEach(data, content: rowContent))
  }
}
extension List where SelectionValue == Never {
  public init(@ViewBuilder content: () -> Content) { self.init(nil, content()) }
  public init<Data: RandomAccessCollection, RowContent: View>(_ data: Data, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
  where Content == ForEach<Data, Data.Element.ID, RowContent>, Data.Element: Identifiable {
    self.init(nil, ForEach(data, content: rowContent))
  }
  public init<Data: RandomAccessCollection, ID: Hashable, RowContent: View>(
    _ data: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder rowContent: @escaping (Data.Element) -> RowContent)
  where Content == ForEach<Data, ID, RowContent> {
    self.init(nil, ForEach(data, id: id, content: rowContent))
  }
  public init<RowContent: View>(_ data: Range<Int>, @ViewBuilder rowContent: @escaping (Int) -> RowContent)
  where Content == ForEach<Range<Int>, Int, RowContent> {
    self.init(nil, ForEach(data, content: rowContent))
  }
}

// MARK: - styles

public protocol ListStyle { static var _look: _ListLook { get } ; var _alternates: Bool { get } }
extension ListStyle { public var _alternates: Bool { return false } }
/// How a list is drawn.
public enum _ListLook: Hashable, Sendable { case automatic, sidebar, plain, inset, bordered }
public struct SidebarListStyle: ListStyle {
  public init() {}
  public static var _look: _ListLook { return .sidebar }
}
public struct PlainListStyle: ListStyle {
  public init() {}
  public static var _look: _ListLook { return .plain }
}
public struct InsetListStyle: ListStyle {
  public let _alternates: Bool
  public init() { _alternates = false }
  public init(alternatesRowBackgrounds: Bool) { _alternates = alternatesRowBackgrounds }
  public static var _look: _ListLook { return .inset }
}
public struct BorderedListStyle: ListStyle {
  public let _alternates: Bool
  public init() { _alternates = false }
  public init(alternatesRowBackgrounds: Bool) { _alternates = alternatesRowBackgrounds }
  public static var _look: _ListLook { return .bordered }
}
public struct DefaultListStyle: ListStyle {
  public init() {}
  public static var _look: _ListLook { return .automatic }
}
extension ListStyle where Self == SidebarListStyle { public static var sidebar: SidebarListStyle { return .init() } }
extension ListStyle where Self == PlainListStyle { public static var plain: PlainListStyle { return .init() } }
extension ListStyle where Self == InsetListStyle {
  public static var inset: InsetListStyle { return .init() }
  public static func inset(alternatesRowBackgrounds: Bool) -> InsetListStyle { return .init(alternatesRowBackgrounds: alternatesRowBackgrounds) }
}
extension ListStyle where Self == BorderedListStyle {
  public static var bordered: BorderedListStyle { return .init() }
  public static func bordered(alternatesRowBackgrounds: Bool) -> BorderedListStyle { return .init(alternatesRowBackgrounds: alternatesRowBackgrounds) }
}
extension ListStyle where Self == DefaultListStyle { public static var automatic: DefaultListStyle { return .init() } }

internal struct _ListAppearance: Equatable {
  var look: _ListLook
  var alternates = false
  var isTable = false
  static let automatic = _ListAppearance(look: .automatic)
  /// The room at each side of the rows, and in them around their content.
  var margin: CGFloat { return look == .inset || look == .sidebar ? 10 : 0 }
  var insets: EdgeInsets {
    if isTable { return EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0) }
    return margin > 0 ? EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6) : EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)
  }
  var minHeight: CGFloat { return look == .sidebar ? 28 : 24 }
  var padding: CGFloat { return margin > 0 && !isTable ? 5 : 0 }
}

public struct BackgroundProminence: Hashable, Sendable {
  let isIncreased: Bool
  public static let standard = BackgroundProminence(isIncreased: false)
  public static let increased = BackgroundProminence(isIncreased: true)
}

struct _ListStyleKey: EnvironmentKey { static let defaultValue: _ListAppearance? = nil }
struct _InSidebarKey: EnvironmentKey { static let defaultValue = false }
struct _ListSelectionKey: EnvironmentKey { static let defaultValue: _RowSelection? = nil }
struct _ProminenceKey: EnvironmentKey { static let defaultValue = BackgroundProminence.standard }
struct _MinRowKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
struct _MinHeaderKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
struct _ScrollBackgroundKey: EnvironmentKey { static let defaultValue = Visibility.automatic }
struct _SelectionMenusKey: EnvironmentKey { static let defaultValue: [_SelectionMenu] = [] }
extension EnvironmentValues {
  /// The style given to lists here; inside a list, its own.
  internal var _listStyle: _ListAppearance? {
    get { return self[_ListStyleKey.self] }
    set { self[_ListStyleKey.self] = newValue }
  }
  internal var _inSidebar: Bool {
    get { return self[_InSidebarKey.self] }
    set { self[_InSidebarKey.self] = newValue }
  }
  internal var _listSelection: _RowSelection? {
    get { return self[_ListSelectionKey.self] }
    set { self[_ListSelectionKey.self] = newValue }
  }
  internal var _scrollContentBackground: Visibility {
    get { return self[_ScrollBackgroundKey.self] }
    set { self[_ScrollBackgroundKey.self] = newValue }
  }
  internal var _selectionMenus: [_SelectionMenu] {
    get { return self[_SelectionMenusKey.self] }
    set { self[_SelectionMenusKey.self] = newValue }
  }
  /// Increased on a selected row's highlight.
  public var backgroundProminence: BackgroundProminence {
    get { return self[_ProminenceKey.self] }
    set { self[_ProminenceKey.self] = newValue }
  }
  internal var _minListRowHeight: CGFloat? {
    get { return self[_MinRowKey.self] }
    set { self[_MinRowKey.self] = newValue }
  }
  public var defaultMinListRowHeight: CGFloat {
    get { return _minListRowHeight ?? 24 }
    set { _minListRowHeight = newValue }
  }
  public var defaultMinListHeaderHeight: CGFloat? {
    get { return self[_MinHeaderKey.self] }
    set { self[_MinHeaderKey.self] = newValue }
  }
}
extension View {
  public func listStyle<S: ListStyle>(_ style: S) -> some View {
    return environment(\._listStyle, _ListAppearance(look: S._look, alternates: style._alternates))
  }
  public func scrollContentBackground(_ visibility: Visibility) -> some View { return environment(\._scrollContentBackground, visibility) }
  public func listRowSeparator(_ visibility: Visibility, edges: VerticalEdge.Set = .all) -> some View {
    return _trait(_ListRowSeparatorTraitKey.self, _ListRowSeparator(edges: edges, visibility: visibility, color: nil))
  }
  public func listRowSeparatorTint(_ color: Color?, edges: VerticalEdge.Set = .all) -> some View {
    return _trait(_ListRowSeparatorTraitKey.self, _ListRowSeparator(edges: edges, visibility: nil, color: color))
  }
}

// MARK: - the selection, for rows

/// A list's state that outlives its rebuilds.
internal final class _ListState: _PrunableState {
  var selection: _ListSelection?
  var selected: Set<AnyHashable> = []
  /// Counts changes of the selection and of how it is shown.
  var stamp = 1
  var isEmphasized = true
  /// Where a range of rows starts, and the row the arrow keys go from.
  var anchor: AnyHashable?, cursor: AnyHashable?
  /// The link last followed, by its row, when no selection shows it.
  var followed: AnyHashable?
  var swipe: (row: AnyHashable, offset: CGFloat)?
  /// Where rows being dragged would go: the row the line is above.
  var insertion: Int?
}
/// What views in a list's rows find in their environment: rows look
/// different when they are selected.
internal struct _RowSelection: Equatable {
  let list: _ListState
  var stamp: Int
  static func == (a: _RowSelection, b: _RowSelection) -> Bool { return a.list === b.list && a.stamp == b.stamp }
}
extension EnvironmentValues {
  /// The environment inside the row that `id` stands for: that row does not
  /// depend on the rest of the selection.
  internal mutating func _enterRow(_ id: AnyHashable, isTag: Bool) {
    guard let s = _listSelection, s.stamp != 0, let value = s.list.selection?.value(id) else { return }
    backgroundProminence = s.list.isEmphasized && s.list.selected.contains(value) ? .increased : .standard
    if isTag { _listSelection = nil } else { _listSelection!.stamp = -1 }
  }
}
/// (A tag's value, of any type.)
internal protocol _TagValue { var _tag: AnyHashable? { get } }
extension TagValueTraitKey.Value: _TagValue {
  internal var _tag: AnyHashable? {
    if case .tagged(let v) = self { return AnyHashable(v) }
    return nil
  }
}

// MARK: - building

internal func _makeList(_ selection: _ListSelection?, style given: _ListAppearance, inputs: _ViewInputs,
                        scrolls axes: Axis.Set = .vertical, rows content: (_ViewInputs) -> [_ViewNode]) -> _ViewNode {
  let context = inputs.base.context, env = inputs.environment
  let state = context.store(inputs.base.path + "#list") { _ListState() }
  var style = given
  if style.look == .automatic { style.look = env._inSidebar ? .sidebar : .inset }
  let selected = selection?.read() ?? []
  let emphasized = context.focusedList == nil || context.focusedList === state
  if selected != state.selected || emphasized != state.isEmphasized { state.stamp += 1 }
  state.selection = selection
  state.selected = selected
  state.isEmphasized = emphasized
  var inside = inputs.named("rows")
  inside.environment._listStyle = style
  inside.environment._inSidebar = false
  inside.environment._listSelection = selection.map { _ in _RowSelection(list: state, stamp: state.stamp) }

  let list = _ListNode(state: state, style: style, context: context, environment: inside.environment)
  var section = 0
  func add(_ node: _ViewNode, _ kind: _ListRowNode.Kind, expansion: Binding<Bool>? = nil) {
    var n = node
    if kind == .row {
      while !(n is _StackNode), n.children.count == 1, n is _TraitNode || n is _GroupNode { n = n.children[0] }
      if let s = n as? _StackNode, let items = s.sectionItems {
        section += 1
        if let h = s.sectionHeader { add(h, .header, expansion: s.sectionExpansion) }
        for i in items { add(i, .row) }
        if let f = s.sectionFooter { add(f, .footer) }
        section += 1
        return
      }
    }
    let row = _ListRowNode(content: node, kind: kind, section: section, list: list)
    row.expansion = expansion
    if let b = row.traits.background {
      row.background = _makeNode(b, inputs: inputs.named("row\(list.children.count)-background"))
    }
    if kind == .row, let b = row.traits.badge {
      var quiet = inputs.named("row\(list.children.count)-badge")
      quiet.environment._foregroundStyle = AnyShapeStyle(HierarchicalShapeStyle.secondary)
      row.badge = _makeNode(b, inputs: quiet)
    }
    list.children.append(row)
  }
  for n in content(inside) { add(n, .row) }
  list.finish()

  let scroll = _ScrollNode(axes: axes, key: inputs.base.path + "#scroll", context: context,
                           content: list, environment: env)
  scroll.list = list
  if env._scrollContentBackground != .hidden && style.look != .sidebar { scroll.backdrop = ._controlBackground }
  scroll.isBordered = style.look == .bordered
  let types = Set(list.rows.flatMap { $0.traits.insert?.configuration.types ?? [] })
  guard !types.isEmpty else { return scroll }
  return _DropNode(types: types.sorted(), delegate: _ListDrop(list: list, scroll: scroll), key: inputs.base.path + "#rows",
                   content: scroll, environment: env)
}

/// Drops between a list's rows.
private struct _ListDrop: DropDelegate {
  let list: _ListNode, scroll: _ScrollNode
  private func place(_ info: DropInfo) -> (OnInsertConfiguration, Int, Int)? {
    let y = info.location.y + scroll.frame._minY
    // The nearest row that takes such items.
    let rows = list.rows.filter { $0.traits.insert.map { info.hasItemsConforming(to: $0.configuration.types) } ?? false }
    guard let row = rows.min(by: { list.distance(y, $0) < list.distance(y, $1) }), let insert = row.traits.insert else { return nil }
    let after = y > row.frame._midY && !row.traits.isPlaceholder
    return (insert.configuration, (insert.element?.index ?? 0) + (after ? 1 : 0), row.position + (after ? 1 : 0))
  }
  func validateDrop(info: DropInfo) -> Bool { return place(info) != nil }
  func dropUpdated(info: DropInfo) -> DropProposal? {
    let line = place(info)?.2
    if line != list.state.insertion {
      list.state.insertion = line
      list.repaint()
    }
    return nil
  }
  func dropExited(info: DropInfo) {
    list.state.insertion = nil
    list.repaint()
  }
  func performDrop(info: DropInfo) -> Bool {
    list.state.insertion = nil
    list.repaint()
    guard let (insert, index, _) = place(info) else { return false }
    insert.action(index, info.itemProviders(for: insert.types))
    return true
  }
}

// MARK: - nodes

internal final class _ListNode: _ViewNode {
  let state: _ListState
  let style: _ListAppearance
  weak var context: _RenderContext?
  /// The width of a table's columns.
  var contentWidth: CGFloat?
  var rows: [_ListRowNode] { return children as! [_ListRowNode] }
  init(state: _ListState, style: _ListAppearance, context: _RenderContext, environment: EnvironmentValues) {
    self.state = state
    self.style = style
    self.context = context
    super.init(environment: environment)
  }
  func distance(_ y: CGFloat, _ row: _ListRowNode) -> CGFloat {
    return max(0, max(row.frame._minY - y, y - row.frame._maxY))
  }
  /// Settles what depends on the rows around a row.
  func finish() {
    let rows = self.rows
    var stripe = false
    for (i, r) in rows.enumerated() {
      r.position = i
      if r.kind != .row { stripe = false } else {
        r.isStriped = style.alternates && stripe
        stripe.toggle()
      }
      guard r.kind == .row, i + 1 < rows.count, rows[i + 1].kind == .row, rows[i + 1].section == r.section else { continue }
      let wanted = r.traits.separators[VerticalEdge.Set.bottom.rawValue] ?? .automatic
      let next = rows[i + 1].traits.separators[VerticalEdge.Set.top.rawValue] ?? .automatic
      if wanted == .hidden || next == .hidden || r.isSelected || rows[i + 1].isSelected { continue }
      r.hasSeparator = wanted == .visible || next == .visible || (style.look != .sidebar && !style.alternates && !style.isTable)
    }
  }
  override func sizeThatFits(_ offered: ProposedViewSize) -> CGSize {
    let proposal = ProposedViewSize(width: contentWidth ?? offered.width, height: nil)
    var width: CGFloat = 0, height: CGFloat = style.padding * 2
    for r in children {
      let s = r.measure(ProposedViewSize(width: proposal.width.map { max(0, $0 - style.margin * 2) }, height: nil))
      width = max(width, s.width)
      height += s.height
    }
    return CGSize(width: proposal.width ?? width + style.margin * 2, height: height)
  }
  override func place(in rect: CGRect) {
    frame = rect
    var y = rect._minY + style.padding
    let width = max(0, rect._width - style.margin * 2)
    for r in children {
      let s = r.measure(ProposedViewSize(width: width, height: nil))
      r.place(in: CGRect(_x: rect._minX + style.margin, y: y, width: width, height: s.height))
      y += s.height
    }
  }
  override func draw(_ context: CGContext) {
    super.draw(context)
    guard let i = state.insertion, !children.isEmpty else { return }
    let y = i < children.count ? children[i].frame._minY : children[children.count - 1].frame._maxY
    let line = CGRect(_x: frame._minX + style.margin, y: y - 1, width: max(0, frame._width - style.margin * 2), height: 2)
    (environment.tintColor ?? .accentColor).resolve(in: environment).paint.fill(CGPathCreateWithRect(line, nil), in: context)
  }
  func repaint() {
    MainActor.assumeIsolated { (context?.hostView as? _HostingViewBase)?._bn_repaintWhole() }
  }
  private func replace() {
    MainActor.assumeIsolated { (context?.hostView as? _HostingViewBase)?._bn_scrolled() }
  }

  // MARK: clicks
  /// Below the rows, and between them.
  override var handlesTaps: Bool { return state.selection != nil && environment.isEnabled }
  override func tap() {
    takeFocus()
    guard let s = state.selection, s.canBeEmpty, !state.selected.isEmpty, _Click.modifiers.isDisjoint(with: [.command, .shift]) else { return }
    s.write([])
  }
  func takeFocus() {
    guard let context = context else { return }
    MainActor.assumeIsolated { (context.hostView as? _HostingViewBase)?._endTextFocus() }
    let swiped = state.swipe != nil
    state.swipe = nil
    if swiped { replace() }
    if context.focusedList === state { return }
    let all = context.focusedList != nil || !state.isEmphasized
    context.focusedList = state
    if all { context.invalidate() }
  }
  func click(_ row: _ListRowNode) {
    if let e = row.expansion {
      e.wrappedValue.toggle()
      return
    }
    takeFocus()
    guard let s = state.selection, let tag = row.tag else {
      if let l = row.traits.link {
        state.followed = row.key
        l.follow()
        context?.invalidate()
      }
      return
    }
    let was = s.read(), mods = _Click.modifiers
    var now: Set<AnyHashable> = [tag]
    if mods.contains(.command) {
      if was.contains(tag) { now = was.subtracting([tag]) } else if s.isMultiple { now = was.union([tag]) }
      if now.isEmpty && !s.canBeEmpty { now = was }
    } else if s.isMultiple, mods.contains(.shift), let a = state.anchor, let from = position(a) {
      now = range(from, row.position)
    }
    if !mods.contains(.shift) { state.anchor = tag }
    state.cursor = tag
    if now != was { s.write(now) }
    if _Click.count == 2 { _ = primaryAction(now) }
  }
  private func position(_ tag: AnyHashable) -> Int? { return rows.firstIndex { $0.tag == tag } }
  private func range(_ a: Int, _ b: Int) -> Set<AnyHashable> {
    return Set(rows[min(a, b)...max(a, b)].compactMap { $0.tag })
  }
  private var menu: _SelectionMenu? {
    guard let s = state.selection else { return nil }
    return environment._selectionMenus.last { $0.type == s.type }
  }
  private func primaryAction(_ selected: Set<AnyHashable>) -> Bool {
    guard !selected.isEmpty, let primary = menu?.primary else { return false }
    primary(selected)
    return true
  }
  /// The menu for what a right click at `point` is about: the selection when
  /// the row is in it, only that row otherwise.
  func menuEntries(at point: CGPoint) -> (() -> [_MenuItemEntry])? {
    if let own = rows.first(where: { $0.frame._contains(point) })?.columns?.menu { return own }
    guard let m = menu else { return nil }
    var about: Set<AnyHashable> = []
    if let t = rows.first(where: { $0.frame._contains(point) })?.tag { about = state.selected.contains(t) ? state.selected : [t] }
    return { m.entries(about) }
  }

  // MARK: keys
  override func key(_ characters: String, keyCode: UInt16) -> Bool {
    if super.key(characters, keyCode: keyCode) { return true }
    guard let s = state.selection, environment.isEnabled, _KeyboardFocus.field == nil,
          context?.focusedList == nil || context?.focusedList === state else { return false }
    let mods = _KeyboardFocus.modifiers.intersection([.command, .shift, .option, .control])
    switch keyCode {
    case 125 where mods.isSubset(of: .shift): step(1, s, mods.contains(.shift))
    case 126 where mods.isSubset(of: .shift): step(-1, s, mods.contains(.shift))
    case 36 where mods.isEmpty, 76 where mods.isEmpty: return primaryAction(s.read())
    default: return false
    }
    return true
  }
  private func step(_ by: Int, _ s: _ListSelection, _ extending: Bool) {
    let rows = self.rows.filter { $0.tag != nil }, was = s.read()
    guard !rows.isEmpty else { return }
    let chosen = rows.indices.filter { was.contains(rows[$0].tag!) }
    let at = state.cursor.flatMap { c in chosen.first { rows[$0].tag == c } } ?? (by > 0 ? chosen.last : chosen.first)
    let next = at.map { max(0, min(rows.count - 1, $0 + by)) } ?? (by > 0 ? 0 : rows.count - 1)
    let tag = rows[next].tag!
    var now: Set<AnyHashable> = [tag]
    if extending && s.isMultiple, let from = state.anchor.flatMap({ position($0) }) ?? at.map({ rows[$0].position }) {
      state.anchor = self.rows[from].tag
      now = range(from, rows[next].position)
    } else {
      state.anchor = tag
    }
    state.cursor = tag
    if now != was { s.write(now) }
    context?.scroll(_ScrollRequest(list: state, id: tag))
  }
  var canSelectAll: Bool { return state.selection?.isMultiple == true }
  func selectAll() { state.selection?.write(Set(rows.compactMap { $0.tag })) }

  // MARK: editing
  /// The selected rows that can be deleted, by the ForEach they are from.
  func deletions() -> [(action: (IndexSet) -> Void, elements: IndexSet)] {
    var out: [String: (action: (IndexSet) -> Void, elements: IndexSet)] = [:]
    for r in rows where r.isSelected && !r.traits.isDeleteDisabled {
      guard let d = r.traits.delete, let i = d.element.index else { continue }
      out[d.element.place, default: (d.action, IndexSet())].elements.insert(i)
    }
    return out.sorted { $0.key < $1.key }.map { $0.value }
  }
  func move(_ row: _ListRowNode, to y: CGFloat, ended: Bool) {
    guard let m = row.traits.move, let index = m.element.index else { return }
    var target = 0, line: Int?
    for r in rows {
      guard let e = r.traits.move?.element, e.place == m.element.place, let i = e.index else { continue }
      if line == nil { (target, line) = (i, r.position) }
      if y > r.frame._midY { (target, line) = (i + 1, r.position + 1) }
    }
    state.insertion = ended ? nil : line
    guard ended else { return }
    var from = IndexSet(integer: index)
    if row.isSelected {
      for r in rows where r.isSelected && !r.traits.isMoveDisabled {
        if let e = r.traits.move?.element, e.place == m.element.place, let i = e.index { from.insert(i) }
      }
    }
    // Dropped where it was: nothing moves.
    if from.count == 1 && (target == index || target == index + 1) { return }
    m.action(from, target)
  }

  // MARK: swiping
  override func scroll(at point: CGPoint, dx: CGFloat, dy: CGFloat) -> Bool {
    if super.scroll(at: point, dx: dx, dy: dy) { return true }
    guard abs(dx) > abs(dy) else {
      if state.swipe != nil {
        state.swipe = nil
        replace()
      }
      return false
    }
    guard let row = rows.first(where: { $0.frame._contains(point) }), row.canSwipe, environment.isEnabled else { return false }
    let was = state.swipe.flatMap { $0.row == row.key ? $0.offset : nil } ?? 0
    var offset = was + dx
    if was != 0 && (offset > 0) != (was > 0) { offset = 0 }     // (back to closed first)
    let edge: HorizontalEdge = offset > 0 ? .leading : .trailing
    let room = row.actionsWidth(edge)
    if room == 0 || offset == 0 {
      state.swipe = nil
    } else if abs(offset) > max(room + 40, row.frame._width * 0.6), row.fullSwipe(edge) {
      state.swipe = nil
      replace()
      row.actions(edge).first?.perform()
      return true
    } else {
      state.swipe = (row.key, max(-row.frame._width, min(row.frame._width, offset)))
    }
    replace()
    return true
  }
}

/// One of a row's swipe actions.
internal struct _RowAction {
  let title: String
  let color: Color
  let perform: () -> Void
}
/// An action's button, beside a swiped row.
private final class _RowActionNode: _ViewNode {
  let action: _RowAction
  let done: () -> Void
  init(_ action: _RowAction, environment: EnvironmentValues, done: @escaping () -> Void) {
    self.action = action
    self.done = done
    super.init(environment: environment)
  }
  static func width(_ a: _RowAction) -> CGFloat { return max(60, _TextRenderer.width(a.title, font: .body) + 24) }
  override var handlesTaps: Bool { return true }
  override func tap() {
    done()
    action.perform()
  }
  override func draw(_ context: CGContext) {
    action.color.resolve(in: environment).paint.fill(CGPathCreateWithRect(frame, nil), in: context)
    let w = _TextRenderer.width(action.title, font: .body), h = _TextRenderer.metrics(.body).lineHeight
    CGContextSaveGState(context)
    CGContextClipToRect(context, frame)
    _TextRenderer.draw(action.title, font: .body, paint: _Paint(r: 1, g: 1, b: 1, a: 1),
                       at: CGPoint(x: frame._midX - w / 2, y: frame._midY - h / 2), lineHeight: h, in: context)
    CGContextRestoreGState(context)
  }
}

internal final class _ListRowNode: _ViewNode {
  enum Kind { case row, header, footer }
  let kind: Kind
  let section: Int
  let traits: _RowTraits
  let tag: AnyHashable?
  let isSelected: Bool
  unowned let list: _ListNode
  var background: _ViewNode?
  /// Supplementary text at the row's end.
  var badge: _ViewNode?
  private var badgeSize: CGSize { return badge?.measure(.unspecified) ?? ._zero }
  /// The room the badge takes from the content.
  private var badgeRoom: CGFloat { return badge == nil ? 0 : badgeSize.width + 8 }
  var position = 0
  var hasSeparator = false, isStriped = false
  /// Being dragged to another place.
  var isMoving = false
  /// Whether the header's section is open, when it can be closed.
  var expansion: Binding<Bool>?
  private var buttons: [_RowActionNode] = []
  private var content: _ViewNode { return children[0] }
  /// A table row's cells.
  var columns: _ColumnsNode? { return content as? _ColumnsNode }

  init(content: _ViewNode, kind: Kind, section: Int, list: _ListNode) {
    self.kind = kind
    self.section = section
    self.list = list
    traits = _RowTraits(content)
    var tag: AnyHashable?
    if kind == .row, let s = list.state.selection {
      // The selection's own tag type, or that of its Optional.
      for case let t as _TagValue in content.layoutValues.values {
        if let v = t._tag.flatMap(s.value) { tag = v }
      }
      tag = tag ?? traits.link?.value.flatMap(s.value) ?? traits.elements.lazy.compactMap { s.value($0.id) }.first
    }
    self.tag = tag
    let key = AnyHashable(traits.elements.map { $0.id })
    self.isSelected = tag.map { list.state.selected.contains($0) }
      ?? (list.state.selection == nil && list.style.look == .sidebar && traits.link != nil && list.state.followed == key)
    super.init(environment: list.environment, children: [content])
  }
  /// The row's identity in the list's state.
  var key: AnyHashable { return AnyHashable(traits.elements.map { $0.id }) }

  private var insets: EdgeInsets {
    var i = traits.insets ?? list.style.insets
    if kind == .header && traits.insets == nil { i.top = position == 0 ? 4 : 10 }
    return i
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    if traits.isPlaceholder { return CGSize(width: proposal.width ?? 0, height: 0) }
    let i = insets
    let s = content.measure(ProposedViewSize(width: proposal.width.map { max(0, $0 - i.leading - i.trailing - badgeRoom) }, height: nil))
    let least = kind == .row ? environment._minListRowHeight ?? list.style.minHeight : environment.defaultMinListHeaderHeight ?? 0
    return CGSize(width: proposal.width ?? s.width + i.leading + i.trailing + badgeRoom, height: max(least, s.height + i.top + i.bottom))
  }
  override func place(in rect: CGRect) {
    frame = rect
    let i = insets, offset = list.state.swipe.flatMap { $0.row == key && canSwipe ? $0.offset : nil } ?? 0
    let width = max(0, rect._width - i.leading - i.trailing - (expansion == nil ? 0 : 16) - badgeRoom)
    let s = content.measure(ProposedViewSize(width: width, height: nil))
    let space = rect._height - i.top - i.bottom
    content.place(in: CGRect(_x: rect._minX + i.leading + offset, y: rect._minY + i.top + max(0, (space - s.height) / 2),
                             width: min(s.width, width), height: s.height))
    background?.place(in: rect)
    let b = badgeSize
    badge?.place(in: CGRect(_x: rect._maxX - i.trailing - b.width + offset, y: rect._midY - b.height / 2, width: b.width, height: b.height))
    placeButtons(offset)
  }
  private func placeButtons(_ offset: CGFloat) {
    buttons = []
    if offset == 0 { return }
    let edge: HorizontalEdge = offset > 0 ? .leading : .trailing
    let all = actions(edge), room = actionsWidth(edge)
    var at: CGFloat = 0
    for a in all {
      let node = _RowActionNode(a, environment: environment) { [unowned list] in
        list.state.swipe = nil
        MainActor.assumeIsolated { (list.context?.hostView as? _HostingViewBase)?._bn_scrolled() }
      }
      let w = _RowActionNode.width(a) * abs(offset) / room
      node.place(in: CGRect(_x: edge == .leading ? frame._minX + at : frame._maxX - at - w, y: frame._minY, width: w, height: frame._height))
      at += w
      buttons.append(node)
    }
  }

  // MARK: swipe actions
  var canSwipe: Bool { return kind == .row && (!actions(.leading).isEmpty || !actions(.trailing).isEmpty) }
  func actionsWidth(_ edge: HorizontalEdge) -> CGFloat { return actions(edge).reduce(0) { $0 + _RowActionNode.width($1) } }
  func fullSwipe(_ edge: HorizontalEdge) -> Bool {
    let nodes = edge == .leading ? traits.leading : traits.trailing
    return nodes.allSatisfy { $0.full }
  }
  /// In order from the edge. A row that can be deleted and has no swipe
  /// actions of its own has a Delete.
  func actions(_ edge: HorizontalEdge) -> [_RowAction] {
    let nodes = edge == .leading ? traits.leading : traits.trailing
    if !nodes.isEmpty {
      return nodes.flatMap { $0.buttons }.filter { $0.environment.isEnabled }.map { b in
        _RowAction(title: b.title, color: b.environment.tintColor ?? (b.role == .destructive ? .red : .gray), perform: { b.tap() })
      }
    }
    guard edge == .trailing, traits.leading.isEmpty, !traits.isDeleteDisabled, let d = traits.delete, let i = d.element.index else { return [] }
    return [_RowAction(title: "Delete", color: .red, perform: { d.action(IndexSet(integer: i)) })]
  }

  // MARK: clicks and drags
  override var handlesTaps: Bool {
    guard environment.isEnabled else { return false }
    if expansion != nil { return true }
    return kind == .row && (tag != nil || traits.link != nil)
  }
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    for b in buttons { if let h = b.hit(point) { return h } }
    if let h = content.hit(point) {
      // A link's own button is the whole row.
      if let l = traits.link, l.frame._contains(point), h is _ButtonNode, handlesTaps { return self }
      return h
    }
    return handlesTaps ? self : nil
  }
  override func tap() { list.click(self) }
  var canMove: Bool { return kind == .row && traits.move != nil && !traits.isMoveDisabled && environment.isEnabled }
  override func drag(from start: CGPoint, to point: CGPoint, ended: Bool) -> Bool {
    guard isMoving else { return false }
    list.move(self, to: point.y, ended: ended)
    return true
  }

  // MARK: drawing
  override func draw(_ context: CGContext) {
    let style = list.style
    if let b = background {
      b.draw(context)
    } else if isStriped {
      Color.primary.opacity(0.05).resolve(in: environment).paint.fill(CGPathCreateWithRect(frame, nil), in: context)
    }
    if isSelected {
      let color: Color = list.state.isEmphasized ? environment.tintColor ?? .accentColor : Color.primary.opacity(0.13)
      let shape = style.margin > 0 ? CGPathCreateWithRoundedRect(frame, 5, 5, nil) : CGPathCreateWithRect(frame, nil)
      color.resolve(in: environment).paint.fill(shape, in: context)
    }
    if buttons.isEmpty {
      content.draw(context)
      badge?.draw(context)
    } else {
      CGContextSaveGState(context)
      CGContextClipToRect(context, frame)
      content.draw(context)
      badge?.draw(context)
      for b in buttons { b.draw(context) }
      CGContextRestoreGState(context)
    }
    if let e = expansion {
      _chevron(at: CGPoint(x: frame._maxX - 12, y: frame._maxY - 11), e.wrappedValue ? .down : .right,
               Color.secondary.resolve(in: environment).paint, context)
    }
    if hasSeparator {
      let line = CGRect(_x: frame._minX + insets.leading, y: frame._maxY - 1, width: max(0, frame._width - insets.leading), height: 1)
      (traits.separatorColor ?? Color.primary.opacity(0.12)).resolve(in: environment).paint.fill(CGPathCreateWithRect(line, nil), in: context)
    }
  }
  override func collectPlatformViews(_ into: inout [NSView]) {
    background?.collectPlatformViews(&into)
    super.collectPlatformViews(&into)
  }
}

// MARK: - menus about a selection

/// What `contextMenu(forSelectionType:menu:primaryAction:)` gives the lists
/// and tables in it (one object for each place, whatever it was given last).
internal final class _SelectionMenu: Equatable {
  var type: Any.Type = Never.self
  var entries: (Set<AnyHashable>) -> [_MenuItemEntry] = { _ in [] }
  var primary: ((Set<AnyHashable>) -> Void)?
  static func == (a: _SelectionMenu, b: _SelectionMenu) -> Bool { return a === b }
}
private struct _SelectionMenuModifier<I: Hashable, M: View>: ViewModifier {
  let menu: (Set<I>) -> M
  let primary: ((Set<I>) -> Void)?
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let box = inputs.base.context.store(inputs.base.path + "#menu") { _SelectionMenu() }
    func typed(_ s: Set<AnyHashable>) -> Set<I> { return Set(s.compactMap { $0.base as? I }) }
    box.type = I.self
    box.entries = { _menuItems(m.menu(typed($0))) }
    box.primary = m.primary.map { act in { act(typed($0)) } }
    var inputs = inputs
    inputs.environment._selectionMenus.append(box)
    return body(_Graph(), inputs)
  }
}
extension View {
  /// The menu a right click in a list or table inside shows, about the rows
  /// selected (or clicked); `primaryAction` runs for a double click or Return.
  public func contextMenu<I: Hashable, M: View>(forSelectionType itemType: I.Type = I.self, @ViewBuilder menu: @escaping (Set<I>) -> M,
                                                primaryAction: ((Set<I>) -> Void)? = nil) -> some View {
    return modifier(_SelectionMenuModifier(menu: menu, primary: primaryAction))
  }
  /// The Edit menu's Delete, and the Delete keys, while a text field is not
  /// being edited.
  public func onDeleteCommand(perform action: (() -> Void)?) -> some View {
    return modifier(_DeleteCommandModifier(action: action))
  }
}
internal final class _DeleteCommandNode: _ViewNode {
  let action: () -> Void
  init(action: @escaping () -> Void, content: _ViewNode, environment: EnvironmentValues) {
    self.action = action
    super.init(environment: environment, children: [content])
  }
  override func key(_ characters: String, keyCode: UInt16) -> Bool {
    if super.key(characters, keyCode: keyCode) { return true }
    guard keyCode == 51 || keyCode == 117, environment.isEnabled, _KeyboardFocus.field == nil else { return false }
    action()
    return true
  }
}
private struct _DeleteCommandModifier: ViewModifier {
  let action: (() -> Void)?
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let content = body(_Graph(), inputs).node
    guard let a = modifier.value.action else { return _ViewOutputs(content) }
    return _ViewOutputs(_DeleteCommandNode(action: a, content: content, environment: inputs.environment))
  }
}

// MARK: - scrolling to a view

/// Asks for a view to be scrolled into sight, once the tree is up to date.
internal struct _ScrollRequest {
  /// The ScrollViewReader it is inside, or the list whose row it is.
  var reader: String?
  var list: _ListState?
  let id: AnyHashable
  var anchor: UnitPoint?
}
extension _RenderContext {
  func scroll(_ request: _ScrollRequest) {
    scrollRequests.append(request)
    MainActor.assumeIsolated { (hostView as? _HostingViewBase)?._bn_scrolled() }
  }
  /// Carries out the requests on a tree that has been placed; true when
  /// something scrolled (and it is to be placed again).
  func applyScrolls(_ root: _ViewNode) -> Bool {
    let requests = scrollRequests
    scrollRequests = []
    var moved = false
    for r in requests { moved = find(r, root, nil, nil, r.reader == nil) || moved }
    return moved
  }
  private func find(_ r: _ScrollRequest, _ node: _ViewNode, _ scroll: _ScrollNode?, _ row: _ListRowNode?, _ inside: Bool) -> Bool {
    let scroll = node as? _ScrollNode ?? scroll, row = node as? _ListRowNode ?? row
    let inside = inside || (node as? _ReaderNode).map { $0.key == r.reader } ?? false
    if inside, let s = scroll {
      if let list = r.list {
        if let n = node as? _ListRowNode, n.list.state === list, n.tag == r.id { return s.reveal(n.frame, r.anchor) }
      } else if node.identities.contains(where: { $0.id == r.id }) {
        return s.reveal((row ?? node).frame, r.anchor)
      }
    }
    for c in node.children where find(r, c, scroll, row, inside) { return true }
    return false
  }
}
internal final class _ReaderNode: _ViewNode {
  let key: String
  init(key: String, content: _ViewNode, environment: EnvironmentValues) {
    self.key = key
    super.init(environment: environment, children: [content])
  }
}
extension _ScrollNode {
  /// Moves so that `target` (where it is now) is at the anchor, or, with
  /// none, just in sight.
  func reveal(_ target: CGRect, _ anchor: UnitPoint?) -> Bool {
    let before = state.offset
    func by(_ low: CGFloat, _ size: CGFloat, _ from: CGFloat, _ room: CGFloat, _ a: CGFloat?) -> CGFloat {
      if let a = a { return low + size * a - (from + room * a) }
      if low < from || size > room { return low - from }
      return max(0, low + size - (from + room))
    }
    if axes.contains(.vertical) { state.offset.y += by(target._minY, target._height, shown._minY, shown._height, anchor?.y) }
    if axes.contains(.horizontal) { state.offset.x += by(target._minX, target._width, shown._minX, shown._width, anchor?.x) }
    state.clamp()
    return before.x != state.offset.x || before.y != state.offset.y
  }
}

public struct ScrollViewProxy {
  let key: String
  let context: _WeakContext
  /// Scrolls the scroll view until the view with the identity is at the
  /// anchor, or in sight with none.
  public func scrollTo<ID: Hashable>(_ id: ID, anchor: UnitPoint? = nil) {
    context.context?.scroll(_ScrollRequest(reader: key, id: AnyHashable(id), anchor: anchor))
  }
}
@frozen
public struct ScrollViewReader<Content: View>: View {
  public var content: (ScrollViewProxy) -> Content
  public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> Content) { self.content = content }
  public typealias Body = Never
  public var body: Never { return fatalError("ScrollViewReader has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ScrollViewReader>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value, key = inputs.base.path + "#reader"
    let proxy = ScrollViewProxy(key: key, context: _WeakContext(inputs.base.context))
    return _ViewOutputs(_ReaderNode(key: key, content: _makeNode(v.content(proxy), inputs: inputs.named("reader")),
                                    environment: inputs.environment))
  }
}
