// Table: rows of values in titled columns, which can be selected, sorted by
// and made wider; its columns and rows, and the styles.

import AppKit
import CoreGraphics
import Foundation

// MARK: - columns

public protocol TableColumnContent<TableRowValue, TableColumnSortComparator> {
  associatedtype TableRowValue: Identifiable = TableColumnBody.TableRowValue
  associatedtype TableColumnSortComparator: SortComparator = TableColumnBody.TableColumnSortComparator
  associatedtype TableColumnBody: TableColumnContent
  var tableColumnBody: TableColumnBody { get }
  func _columns() -> [_TableColumnEntry<TableRowValue>]
}
extension TableColumnContent {
  public func _columns() -> [_TableColumnEntry<TableRowValue>] {
    return tableColumnBody._columns() as Any as? [_TableColumnEntry<TableRowValue>] ?? []
  }
}
extension Never: TableColumnContent {
  public typealias TableColumnSortComparator = Never
  public typealias TableColumnBody = Never
  public var tableColumnBody: Never { fatalError("no body") }
}

public struct TableColumnAlignment: Hashable, Sendable {
  let id: Int
  public static var automatic: TableColumnAlignment { return .init(id: 0) }
  public static var leading: TableColumnAlignment { return .init(id: 0) }
  public static var center: TableColumnAlignment { return .init(id: 1) }
  public static var trailing: TableColumnAlignment { return .init(id: 2) }
  public static var numeric: TableColumnAlignment { return .init(id: 2) }
  /// Where, of the room a cell leaves.
  var part: CGFloat { return CGFloat(id) / 2 }
}

/// One column of a table: a title and a view of each row's value.
public struct _TableColumnEntry<RowValue> {
  let label: AnyView
  let least: CGFloat, ideal: CGFloat, most: CGFloat
  /// The comparator that sorts by this column.
  let sort: Any?
  var alignment = TableColumnAlignment.automatic
  let cell: (RowValue) -> AnyView
}

public struct TableColumn<RowValue: Identifiable, Sort: SortComparator, Content: View, Label: View>: TableColumnContent {
  public typealias TableRowValue = RowValue
  public typealias TableColumnSortComparator = Sort
  public typealias TableColumnBody = Never
  let label: Label
  let sort: Sort?
  let content: (RowValue) -> Content
  var least: CGFloat?, ideal: CGFloat?, most: CGFloat?
  internal init(_ label: Label, sort: Sort?, content: @escaping (RowValue) -> Content) {
    self.label = label
    self.sort = sort
    self.content = content
  }
  public var tableColumnBody: Never { fatalError("no body") }
  /// (Without a width, one as wide as there is room for.)
  public func width(_ width: CGFloat? = nil) -> TableColumn<RowValue, Sort, Content, Label> {
    return self.width(min: width, ideal: width, max: width)
  }
  public func width(min: CGFloat? = nil, ideal: CGFloat? = nil, max: CGFloat? = nil) -> TableColumn<RowValue, Sort, Content, Label> {
    var c = self
    (c.least, c.ideal, c.most) = (min, ideal, max)
    return c
  }
  public func _columns() -> [_TableColumnEntry<RowValue>] {
    let f = content, low = least ?? 20, high = Swift.max(low, most ?? .infinity)
    return [_TableColumnEntry(label: AnyView(label), least: low, ideal: Swift.min(high, Swift.max(low, ideal ?? 100)), most: high,
                              sort: sort, cell: { AnyView(f($0)) })]
  }
}
extension TableColumn where Sort == Never, Label == Text {
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: @escaping (RowValue) -> Content) {
    self.init(Text(titleKey), sort: nil, content: content)
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: @escaping (RowValue) -> Content) {
    self.init(Text(title), sort: nil, content: content)
  }
  public init(_ text: Text, @ViewBuilder content: @escaping (RowValue) -> Content) { self.init(text, sort: nil, content: content) }
  public init(_ titleKey: LocalizedStringKey, value: KeyPath<RowValue, String>) where Content == Text {
    self.init(Text(titleKey), sort: nil) { Text(verbatim: $0[keyPath: value]) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, value: KeyPath<RowValue, String>) where Content == Text {
    self.init(Text(title), sort: nil) { Text(verbatim: $0[keyPath: value]) }
  }
  public init(_ text: Text, value: KeyPath<RowValue, String>) where Content == Text {
    self.init(text, sort: nil) { Text(verbatim: $0[keyPath: value]) }
  }
}
extension TableColumn where Sort == Never {
  public init(@ViewBuilder content: @escaping (RowValue) -> Content, @ViewBuilder label: () -> Label) {
    self.init(label(), sort: nil, content: content)
  }
}
extension TableColumn where RowValue == Sort.Compared, Label == Text {
  public init(_ titleKey: LocalizedStringKey, sortUsing comparator: Sort, @ViewBuilder content: @escaping (RowValue) -> Content) {
    self.init(Text(titleKey), sort: comparator, content: content)
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, sortUsing comparator: Sort, @ViewBuilder content: @escaping (RowValue) -> Content) {
    self.init(Text(title), sort: comparator, content: content)
  }
  public init(_ text: Text, sortUsing comparator: Sort, @ViewBuilder content: @escaping (RowValue) -> Content) {
    self.init(text, sort: comparator, content: content)
  }
}
extension TableColumn where Sort == KeyPathComparator<RowValue>, Label == Text {
  public init<V: Comparable>(_ titleKey: LocalizedStringKey, value: KeyPath<RowValue, V>, @ViewBuilder content: @escaping (RowValue) -> Content) {
    self.init(Text(titleKey), sort: KeyPathComparator(value), content: content)
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V: Comparable>(_ title: S, value: KeyPath<RowValue, V>, @ViewBuilder content: @escaping (RowValue) -> Content) {
    self.init(Text(title), sort: KeyPathComparator(value), content: content)
  }
  public init<V: Comparable>(_ text: Text, value: KeyPath<RowValue, V>, @ViewBuilder content: @escaping (RowValue) -> Content) {
    self.init(text, sort: KeyPathComparator(value), content: content)
  }
  public init<V, C: SortComparator>(_ titleKey: LocalizedStringKey, value: KeyPath<RowValue, V>, comparator: C,
                                    @ViewBuilder content: @escaping (RowValue) -> Content) where V == C.Compared {
    self.init(Text(titleKey), sort: KeyPathComparator(value, comparator: comparator), content: content)
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V, C: SortComparator>(_ title: S, value: KeyPath<RowValue, V>, comparator: C,
                                                       @ViewBuilder content: @escaping (RowValue) -> Content) where V == C.Compared {
    self.init(Text(title), sort: KeyPathComparator(value, comparator: comparator), content: content)
  }
  public init(_ titleKey: LocalizedStringKey, value: KeyPath<RowValue, String>, comparator: String.StandardComparator = .localizedStandard)
  where Content == Text {
    self.init(Text(titleKey), sort: KeyPathComparator(value, comparator: comparator)) { Text(verbatim: $0[keyPath: value]) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, value: KeyPath<RowValue, String>, comparator: String.StandardComparator = .localizedStandard)
  where Content == Text {
    self.init(Text(title), sort: KeyPathComparator(value, comparator: comparator)) { Text(verbatim: $0[keyPath: value]) }
  }
}

/// The columns a builder gathers. (Programs make this themselves: it holds
/// the columns and nothing more.)
@frozen
public struct TupleTableColumnContent<RowValue: Identifiable, Sort: SortComparator, T>: TableColumnContent {
  public typealias TableRowValue = RowValue
  public typealias TableColumnSortComparator = Sort
  public typealias TableColumnBody = Never
  public var value: T
  @inlinable internal init(_value: T) { value = _value }
  public init(_ value: T, valueType: RowValue.Type, sortType: Sort.Type) { self.value = value }
  public var tableColumnBody: Never { fatalError("no body") }
  public func _columns() -> [_TableColumnEntry<RowValue>] {
    var out: [_TableColumnEntry<RowValue>] = []
    _forEachTupleElement(value) { part in
      func add<C: TableColumnContent>(_ c: C) { out += c._columns() as Any as? [_TableColumnEntry<RowValue>] ?? [] }
      if let c = part as? any TableColumnContent { add(c) }
    }
    return out
  }
}
extension Optional: TableColumnContent where Wrapped: TableColumnContent {
  public typealias TableRowValue = Wrapped.TableRowValue
  public typealias TableColumnSortComparator = Wrapped.TableColumnSortComparator
  public typealias TableColumnBody = Never
  public var tableColumnBody: Never { fatalError("no body") }
  public func _columns() -> [_TableColumnEntry<Wrapped.TableRowValue>] { return self?._columns() ?? [] }
}

/// Columns with their cells and titles set to one side or the middle.
private struct _AlignedColumns<Content: TableColumnContent>: TableColumnContent {
  typealias TableRowValue = Content.TableRowValue
  typealias TableColumnSortComparator = Content.TableColumnSortComparator
  typealias TableColumnBody = Never
  let content: Content, alignment: TableColumnAlignment
  var tableColumnBody: Never { fatalError("no body") }
  func _columns() -> [_TableColumnEntry<Content.TableRowValue>] {
    return content._columns().map {
      var c = $0
      c.alignment = alignment
      return c
    }
  }
}
extension TableColumnContent {
  public func alignment(_ alignment: TableColumnAlignment) -> some TableColumnContent<TableRowValue, TableColumnSortComparator> {
    return _AlignedColumns(content: self, alignment: alignment)
  }
}

/// A column for each element of a collection.
public struct TableColumnForEach<Data: RandomAccessCollection, ID: Hashable, RowValue: Identifiable, Sort: SortComparator,
                                 Content: TableColumnContent>: TableColumnContent
where Content.TableRowValue == RowValue, Content.TableColumnSortComparator == Sort {
  public typealias TableRowValue = RowValue
  public typealias TableColumnSortComparator = Sort
  public typealias TableColumnBody = Never
  public var data: Data
  public var content: (Data.Element) -> Content
  public var tableColumnBody: Never { fatalError("no body") }
  public init(_ data: Data, @TableColumnBuilder<RowValue, Sort> content: @escaping (Data.Element) -> Content)
  where ID == Data.Element.ID, Data.Element: Identifiable {
    self.data = data
    self.content = content
  }
  public init(_ data: Data, id: KeyPath<Data.Element, ID>, @TableColumnBuilder<RowValue, Sort> content: @escaping (Data.Element) -> Content) {
    self.data = data
    self.content = content
  }
  public func _columns() -> [_TableColumnEntry<RowValue>] { return data.flatMap { content($0)._columns() } }
}

extension _ConditionalContent where TrueContent: TableColumnContent, FalseContent: TableColumnContent {
  @usableFromInline internal init(storage: Storage) { self.storage = storage }
}
extension _ConditionalContent: TableColumnContent where TrueContent: TableColumnContent, FalseContent: TableColumnContent {
  public typealias TableRowValue = TrueContent.TableRowValue
  public typealias TableColumnSortComparator = TrueContent.TableColumnSortComparator
  public typealias TableColumnBody = Never
  public var tableColumnBody: Never { fatalError("no body") }
  public func _columns() -> [_TableColumnEntry<TrueContent.TableRowValue>] {
    switch storage {
    case .trueContent(let t): return t._columns()
    case .falseContent(let f): return f._columns() as Any as? [_TableColumnEntry<TrueContent.TableRowValue>] ?? []
    }
  }
}

@resultBuilder
public struct TableColumnBuilder<RowValue: Identifiable, Sort: SortComparator> {
  @_alwaysEmitIntoClient
  public static func buildExpression<C: TableColumnContent>(_ c: C) -> C where C.TableRowValue == RowValue, C.TableColumnSortComparator == Sort { c }
  // (A column that does not sort, in a table that does.)
  @_alwaysEmitIntoClient @_disfavoredOverload
  public static func buildExpression<C: TableColumnContent>(_ c: C) -> C where C.TableRowValue == RowValue, C.TableColumnSortComparator == Never { c }
  @_alwaysEmitIntoClient
  public static func buildBlock<C: TableColumnContent>(_ c: C) -> C where C.TableRowValue == RowValue { c }
  @_alwaysEmitIntoClient
  public static func buildIf<C: TableColumnContent>(_ c: C?) -> C? where C.TableRowValue == RowValue { c }
  public static func buildEither<T: TableColumnContent, F: TableColumnContent>(first: T) -> _ConditionalContent<T, F>
  where T.TableRowValue == RowValue, F.TableRowValue == RowValue { return _ConditionalContent(storage: .trueContent(first)) }
  public static func buildEither<T: TableColumnContent, F: TableColumnContent>(second: F) -> _ConditionalContent<T, F>
  where T.TableRowValue == RowValue, F.TableRowValue == RowValue { return _ConditionalContent(storage: .falseContent(second)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent>(_ c0: C0, _ c1: C1)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue { .init(_value: (c0, c1)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent>(_ c0: C0, _ c1: C1, _ c2: C2)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue, C2.TableRowValue == RowValue { .init(_value: (c0, c1, c2)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue, C2.TableRowValue == RowValue, C3.TableRowValue == RowValue { .init(_value: (c0, c1, c2, c3)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent, C4: TableColumnContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3, C4)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue, C2.TableRowValue == RowValue, C3.TableRowValue == RowValue, C4.TableRowValue == RowValue { .init(_value: (c0, c1, c2, c3, c4)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent, C4: TableColumnContent, C5: TableColumnContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3, C4, C5)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue, C2.TableRowValue == RowValue, C3.TableRowValue == RowValue, C4.TableRowValue == RowValue, C5.TableRowValue == RowValue { .init(_value: (c0, c1, c2, c3, c4, c5)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent, C4: TableColumnContent, C5: TableColumnContent, C6: TableColumnContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3, C4, C5, C6)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue, C2.TableRowValue == RowValue, C3.TableRowValue == RowValue, C4.TableRowValue == RowValue, C5.TableRowValue == RowValue, C6.TableRowValue == RowValue { .init(_value: (c0, c1, c2, c3, c4, c5, c6)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent, C4: TableColumnContent, C5: TableColumnContent, C6: TableColumnContent, C7: TableColumnContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3, C4, C5, C6, C7)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue, C2.TableRowValue == RowValue, C3.TableRowValue == RowValue, C4.TableRowValue == RowValue, C5.TableRowValue == RowValue, C6.TableRowValue == RowValue, C7.TableRowValue == RowValue { .init(_value: (c0, c1, c2, c3, c4, c5, c6, c7)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent, C4: TableColumnContent, C5: TableColumnContent, C6: TableColumnContent, C7: TableColumnContent, C8: TableColumnContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3, C4, C5, C6, C7, C8)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue, C2.TableRowValue == RowValue, C3.TableRowValue == RowValue, C4.TableRowValue == RowValue, C5.TableRowValue == RowValue, C6.TableRowValue == RowValue, C7.TableRowValue == RowValue, C8.TableRowValue == RowValue { .init(_value: (c0, c1, c2, c3, c4, c5, c6, c7, c8)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableColumnContent, C1: TableColumnContent, C2: TableColumnContent, C3: TableColumnContent, C4: TableColumnContent, C5: TableColumnContent, C6: TableColumnContent, C7: TableColumnContent, C8: TableColumnContent, C9: TableColumnContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8, _ c9: C9)
  -> TupleTableColumnContent<RowValue, Sort, (C0, C1, C2, C3, C4, C5, C6, C7, C8, C9)>
  where C0.TableRowValue == RowValue, C1.TableRowValue == RowValue, C2.TableRowValue == RowValue, C3.TableRowValue == RowValue, C4.TableRowValue == RowValue, C5.TableRowValue == RowValue, C6.TableRowValue == RowValue, C7.TableRowValue == RowValue, C8.TableRowValue == RowValue, C9.TableRowValue == RowValue { .init(_value: (c0, c1, c2, c3, c4, c5, c6, c7, c8, c9)) }
}

// MARK: - rows

public protocol TableRowContent<TableRowValue> {
  associatedtype TableRowValue: Identifiable = TableRowBody.TableRowValue
  associatedtype TableRowBody: TableRowContent
  var tableRowBody: TableRowBody { get }
  func _rows() -> [_TableRowEntry<TableRowValue>]
}
extension TableRowContent {
  public func _rows() -> [_TableRowEntry<TableRowValue>] {
    return tableRowBody._rows() as Any as? [_TableRowEntry<TableRowValue>] ?? []
  }
}
extension Never: TableRowContent {
  public typealias TableRowValue = Never
  public typealias TableRowBody = Never
  public var tableRowBody: Never { fatalError("no body") }
}
extension Never: Identifiable {
  public var id: Never { fatalError("no id") }
}
/// Rows made from a collection, which know their places in it.
public protocol DynamicTableRowContent: TableRowContent {
  associatedtype Data: Collection
  var data: Data { get }
}

/// One row: its value, its own menu, and the rows under it that it can show.
public struct _TableRowEntry<Value> {
  let value: Value
  var menu: (() -> [_MenuItemEntry])?
  var under: (() -> [_TableRowEntry<Value>])?
  var isExpanded: Binding<Bool>?
  init(_ value: Value) { self.value = value }
}

/// The rows of a table made from a collection.
public struct TableForEachContent<Data: RandomAccessCollection>: DynamicTableRowContent where Data.Element: Identifiable {
  public typealias TableRowValue = Data.Element
  public typealias TableRowBody = Never
  public var data: Data
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Data.Element>] { return data.map { _TableRowEntry($0) } }
}
public struct TableRow<Value: Identifiable>: TableRowContent {
  public typealias TableRowValue = Value
  public typealias TableRowBody = Never
  let value: Value
  public init(_ value: Value) { self.value = value }
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Value>] { return [_TableRowEntry(value)] }
}
/// A row that shows and hides others under it.
public struct DisclosureTableRow<Label: TableRowContent, Content: TableRowContent>: TableRowContent
where Label.TableRowValue == Content.TableRowValue {
  public typealias TableRowValue = Label.TableRowValue
  public typealias TableRowBody = Never
  let label: Label, content: () -> Content, isExpanded: Binding<Bool>?
  public init<V: Identifiable>(_ value: V, isExpanded: Binding<Bool>? = nil, @TableRowBuilder<V> content: @escaping () -> Content)
  where Label == TableRow<V>, V == Content.TableRowValue {
    label = TableRow(value)
    self.content = content
    self.isExpanded = isExpanded
  }
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Label.TableRowValue>] {
    let c = content
    return label._rows().map {
      var r = $0
      r.under = { c()._rows() }
      r.isExpanded = isExpanded
      return r
    }
  }
}
extension ForEach: TableRowContent where Content: TableRowContent {
  public typealias TableRowValue = Content.TableRowValue
  public typealias TableRowBody = Never
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Content.TableRowValue>] { return data.flatMap { content($0)._rows() } }
}
extension ForEach: DynamicTableRowContent where Content: TableRowContent {}
extension ForEach where Content: TableRowContent {
  public init<V: Identifiable>(_ data: Data, @TableRowBuilder<V> content: @escaping (Data.Element) -> Content)
  where ID == Data.Element.ID, Data.Element: Identifiable, V == Content.TableRowValue {
    self.init(data: data, id: { $0.id }, content: content)
  }
  public init<V: Identifiable>(_ data: Data, id: KeyPath<Data.Element, ID>, @TableRowBuilder<V> content: @escaping (Data.Element) -> Content)
  where V == Content.TableRowValue {
    self.init(data: data, id: { $0[keyPath: id] }, content: content)
  }
}
/// The rows a builder gathers. (Programs make this themselves.)
@frozen
public struct TupleTableRowContent<Value: Identifiable, T>: TableRowContent {
  public typealias TableRowValue = Value
  public typealias TableRowBody = Never
  public var value: T
  @inlinable public init(_ value: T) { self.value = value }
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Value>] {
    var out: [_TableRowEntry<Value>] = []
    _forEachTupleElement(value) { part in
      func add<C: TableRowContent>(_ c: C) { out += c._rows() as Any as? [_TableRowEntry<Value>] ?? [] }
      if let c = part as? any TableRowContent { add(c) }
    }
    return out
  }
}
extension Optional: TableRowContent where Wrapped: TableRowContent {
  public typealias TableRowValue = Wrapped.TableRowValue
  public typealias TableRowBody = Never
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Wrapped.TableRowValue>] { return self?._rows() ?? [] }
}
extension _ConditionalContent where TrueContent: TableRowContent, FalseContent: TableRowContent {
  @usableFromInline internal init(storage: Storage) { self.storage = storage }
}
/// (Both are of rows of one value: a table's builder sees to that.)
extension _ConditionalContent: TableRowContent where TrueContent: TableRowContent, FalseContent: TableRowContent {
  public typealias TableRowValue = TrueContent.TableRowValue
  public typealias TableRowBody = Never
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<TrueContent.TableRowValue>] {
    switch storage {
    case .trueContent(let t): return t._rows()
    case .falseContent(let f): return f._rows() as Any as? [_TableRowEntry<TrueContent.TableRowValue>] ?? []
    }
  }
}

/// No rows.
public struct EmptyTableRowContent<Value: Identifiable>: TableRowContent {
  public typealias TableRowValue = Value
  public typealias TableRowBody = Never
  public init() {}
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Value>] { return [] }
}
/// The rows of a loop in a table's builder.
public struct _TableRowList<Content: TableRowContent>: TableRowContent {
  public typealias TableRowValue = Content.TableRowValue
  public typealias TableRowBody = Never
  let parts: [Content]
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Content.TableRowValue>] { return parts.flatMap { $0._rows() } }
}

public protocol _TableRowContentModifier {
  func _change<V>(_ row: inout _TableRowEntry<V>)
}
extension _TableRowContentModifier { public func _change<V>(_ row: inout _TableRowEntry<V>) {} }
public struct _ContextMenuTableRowModifier<MenuItems: View>: _TableRowContentModifier {
  let items: MenuItems
  public func _change<V>(_ row: inout _TableRowEntry<V>) { row.menu = { _menuItems(items) } }
}
extension ModifiedContent: TableRowContent where Content: TableRowContent, Modifier: _TableRowContentModifier {
  public typealias TableRowValue = Content.TableRowValue
  public typealias TableRowBody = Never
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [_TableRowEntry<Content.TableRowValue>] {
    return content._rows().map {
      var r = $0
      modifier._change(&r)
      return r
    }
  }
}
extension TableRowContent {
  public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> ModifiedContent<Self, _ContextMenuTableRowModifier<M>> {
    return ModifiedContent(content: self, modifier: _ContextMenuTableRowModifier(items: menuItems()))
  }
}

@resultBuilder
public struct TableRowBuilder<Value: Identifiable> {
  @_alwaysEmitIntoClient
  public static func buildExpression<C: TableRowContent>(_ c: C) -> C where C.TableRowValue == Value { c }
  @_alwaysEmitIntoClient
  public static func buildBlock<C: TableRowContent>(_ c: C) -> C where C.TableRowValue == Value { c }
  @_alwaysEmitIntoClient
  public static func buildIf<C: TableRowContent>(_ c: C?) -> C? where C.TableRowValue == Value { c }
  public static func buildArray<C: TableRowContent>(_ parts: [C]) -> _TableRowList<C> where C.TableRowValue == Value { return _TableRowList(parts: parts) }
  public static func buildEither<T: TableRowContent, F: TableRowContent>(first: T) -> _ConditionalContent<T, F>
  where T.TableRowValue == Value, F.TableRowValue == Value { return _ConditionalContent(storage: .trueContent(first)) }
  public static func buildEither<T: TableRowContent, F: TableRowContent>(second: F) -> _ConditionalContent<T, F>
  where T.TableRowValue == Value, F.TableRowValue == Value { return _ConditionalContent(storage: .falseContent(second)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent>(_ c0: C0, _ c1: C1)
  -> TupleTableRowContent<Value, (C0, C1)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value { .init((c0, c1)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2)
  -> TupleTableRowContent<Value, (C0, C1, C2)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value { .init((c0, c1, c2)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent, C3: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3)
  -> TupleTableRowContent<Value, (C0, C1, C2, C3)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value, C3.TableRowValue == Value { .init((c0, c1, c2, c3)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent, C3: TableRowContent, C4: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4)
  -> TupleTableRowContent<Value, (C0, C1, C2, C3, C4)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value, C3.TableRowValue == Value, C4.TableRowValue == Value { .init((c0, c1, c2, c3, c4)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent, C3: TableRowContent, C4: TableRowContent, C5: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5)
  -> TupleTableRowContent<Value, (C0, C1, C2, C3, C4, C5)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value, C3.TableRowValue == Value, C4.TableRowValue == Value, C5.TableRowValue == Value { .init((c0, c1, c2, c3, c4, c5)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent, C3: TableRowContent, C4: TableRowContent, C5: TableRowContent, C6: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6)
  -> TupleTableRowContent<Value, (C0, C1, C2, C3, C4, C5, C6)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value, C3.TableRowValue == Value, C4.TableRowValue == Value, C5.TableRowValue == Value, C6.TableRowValue == Value { .init((c0, c1, c2, c3, c4, c5, c6)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent, C3: TableRowContent, C4: TableRowContent, C5: TableRowContent, C6: TableRowContent, C7: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7)
  -> TupleTableRowContent<Value, (C0, C1, C2, C3, C4, C5, C6, C7)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value, C3.TableRowValue == Value, C4.TableRowValue == Value, C5.TableRowValue == Value, C6.TableRowValue == Value, C7.TableRowValue == Value { .init((c0, c1, c2, c3, c4, c5, c6, c7)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent, C3: TableRowContent, C4: TableRowContent, C5: TableRowContent, C6: TableRowContent, C7: TableRowContent, C8: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8)
  -> TupleTableRowContent<Value, (C0, C1, C2, C3, C4, C5, C6, C7, C8)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value, C3.TableRowValue == Value, C4.TableRowValue == Value, C5.TableRowValue == Value, C6.TableRowValue == Value, C7.TableRowValue == Value, C8.TableRowValue == Value { .init((c0, c1, c2, c3, c4, c5, c6, c7, c8)) }
  @_alwaysEmitIntoClient
  public static func buildBlock<C0: TableRowContent, C1: TableRowContent, C2: TableRowContent, C3: TableRowContent, C4: TableRowContent, C5: TableRowContent, C6: TableRowContent, C7: TableRowContent, C8: TableRowContent, C9: TableRowContent>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8, _ c9: C9)
  -> TupleTableRowContent<Value, (C0, C1, C2, C3, C4, C5, C6, C7, C8, C9)>
  where C0.TableRowValue == Value, C1.TableRowValue == Value, C2.TableRowValue == Value, C3.TableRowValue == Value, C4.TableRowValue == Value, C5.TableRowValue == Value, C6.TableRowValue == Value, C7.TableRowValue == Value, C8.TableRowValue == Value, C9.TableRowValue == Value { .init((c0, c1, c2, c3, c4, c5, c6, c7, c8, c9)) }
}

// MARK: - the table

public struct Table<Value, Rows: TableRowContent, Columns: TableColumnContent>: View
  where Value == Rows.TableRowValue, Rows.TableRowValue == Columns.TableRowValue {
  let rows: Rows
  let columns: Columns
  let selection: _ListSelection?
  let sort: _TableSort?
  internal init(_ rows: Rows, _ columns: Columns, _ selection: _ListSelection? = nil, _ sort: _TableSort? = nil) {
    self.rows = rows
    self.columns = columns
    self.selection = selection
    self.sort = sort
  }
  public typealias Body = Never
  public var body: Never { return fatalError("Table has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Table>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value, env = inputs.environment, context = inputs.base.context, path = inputs.base.path
    let state = context.store(path + "#table") { _TableState() }
    let columns = v.columns._columns()
    var style = env._tableStyle ?? _ListAppearance(look: .inset, alternates: false)
    style.isTable = true
    let layout = _TableLayout(columns.map { _TableLayout.Column(least: $0.least, ideal: $0.ideal, most: $0.most, alignment: $0.alignment) }, state)

    var rowInputs = inputs
    rowInputs.environment.lineLimit = 1
    var placed: [(row: _TableRowEntry<Value>, depth: Int, toggle: (() -> Void)?, open: Bool)] = []
    func add(_ rows: [_TableRowEntry<Value>], _ depth: Int) {
      for r in rows {
        guard let under = r.under else {
          placed.append((r, depth, nil, false))
          continue
        }
        let id = AnyHashable(r.value.id), open = r.isExpanded?.wrappedValue ?? state.open.contains(id)
        placed.append((r, depth, { [weak context] in
          if let b = r.isExpanded { b.wrappedValue = !open } else {
            if open { state.open.remove(id) } else { state.open.insert(id) }
            context?.invalidate()
          }
        }, open))
        if open { add(under(), depth + 1) }
      }
    }
    add(v.rows._rows(), 0)
    let hasOutline = placed.contains { $0.toggle != nil }
    let scroll = _makeList(v.selection, style: style, inputs: rowInputs, scrolls: [.vertical, .horizontal]) { i in
      placed.enumerated().map { n, p in
        let id = AnyHashable(p.row.value.id)
        var row = i.named("row:\(id.hashValue)")
        row.environment._enterRow(id, isTag: true)
        let cells = columns.enumerated().map { _makeNode($1.cell(p.row.value), inputs: row.named("\($0)")) }
        let node = _ColumnsNode(cells: cells, layout: layout, indent: hasOutline ? CGFloat(p.depth) * 16 + 16 : 0, environment: row.environment)
        node.toggle = p.toggle
        node.isOpen = p.open
        node.menu = p.row.menu
        node.identify(_Identity(place: path + "#each", id: id, index: n))
        return node
      }
    }
    var titles = inputs
    titles.environment.font = .system(size: 11, weight: .medium)
    titles.environment.lineLimit = 1
    let header = _TableHeaderNode(labels: columns.enumerated().map { _makeNode($1.label, inputs: titles.named("title\($0)")) },
                                  layout: layout, sort: v.sort, comparators: columns.map { $0.sort }, context: context, environment: titles.environment)
    return _ViewOutputs(_TableNode(header: env._tableHeaders == .hidden ? nil : header, list: scroll, layout: layout, environment: env))
  }
}

/// Reads and changes the order a table is sorted by.
internal struct _TableSort {
  /// How a column's comparator is used: first of all in the order given,
  /// or not (nil).
  let order: (Any) -> SortOrder?
  /// A click on the column: it comes first, or turns round when it is.
  let click: (Any) -> Void
  init<Sort: SortComparator>(_ binding: Binding<[Sort]>) {
    func same(_ a: Sort, _ b: Sort) -> Bool {
      var b = b
      b.order = a.order
      return a == b
    }
    order = { c in
      guard let c = c as? Sort, let first = binding.wrappedValue.first, same(first, c) else { return nil }
      return first.order
    }
    click = { c in
      guard let c = c as? Sort else { return }
      var all = binding.wrappedValue
      if let first = all.first, same(first, c) {
        all[0].order = first.order == .forward ? .reverse : .forward
      } else {
        all.removeAll { same($0, c) }
        all.insert(c, at: 0)
      }
      binding.wrappedValue = all
    }
  }
}

extension Table {
  public init<Data: RandomAccessCollection>(_ data: Data, @TableColumnBuilder<Value, Never> columns: () -> Columns)
  where Rows == TableForEachContent<Data>, Columns.TableRowValue == Data.Element {
    self.init(TableForEachContent(data: data), columns())
  }
  public init<Data: RandomAccessCollection>(_ data: Data, selection: Binding<Value.ID?>, @TableColumnBuilder<Value, Never> columns: () -> Columns)
  where Rows == TableForEachContent<Data>, Columns.TableRowValue == Data.Element {
    self.init(TableForEachContent(data: data), columns(), .one(selection))
  }
  public init<Data: RandomAccessCollection>(_ data: Data, selection: Binding<Set<Value.ID>>, @TableColumnBuilder<Value, Never> columns: () -> Columns)
  where Rows == TableForEachContent<Data>, Columns.TableRowValue == Data.Element {
    self.init(TableForEachContent(data: data), columns(), .many(selection))
  }
  public init<Data: RandomAccessCollection, Sort: SortComparator>(
    _ data: Data, sortOrder: Binding<[Sort]>, @TableColumnBuilder<Value, Sort> columns: () -> Columns)
  where Rows == TableForEachContent<Data>, Columns.TableRowValue == Data.Element, Data.Element == Sort.Compared {
    self.init(TableForEachContent(data: data), columns(), nil, _TableSort(sortOrder))
  }
  public init<Data: RandomAccessCollection, Sort: SortComparator>(
    _ data: Data, selection: Binding<Value.ID?>, sortOrder: Binding<[Sort]>, @TableColumnBuilder<Value, Sort> columns: () -> Columns)
  where Rows == TableForEachContent<Data>, Columns.TableRowValue == Data.Element, Data.Element == Sort.Compared {
    self.init(TableForEachContent(data: data), columns(), .one(selection), _TableSort(sortOrder))
  }
  public init<Data: RandomAccessCollection, Sort: SortComparator>(
    _ data: Data, selection: Binding<Set<Value.ID>>, sortOrder: Binding<[Sort]>, @TableColumnBuilder<Value, Sort> columns: () -> Columns)
  where Rows == TableForEachContent<Data>, Columns.TableRowValue == Data.Element, Data.Element == Sort.Compared {
    self.init(TableForEachContent(data: data), columns(), .many(selection), _TableSort(sortOrder))
  }

  public init(@TableColumnBuilder<Value, Never> columns: () -> Columns, @TableRowBuilder<Value> rows: () -> Rows) {
    self.init(rows(), columns())
  }
  public init(selection: Binding<Value.ID?>, @TableColumnBuilder<Value, Never> columns: () -> Columns, @TableRowBuilder<Value> rows: () -> Rows) {
    self.init(rows(), columns(), .one(selection))
  }
  public init(selection: Binding<Set<Value.ID>>, @TableColumnBuilder<Value, Never> columns: () -> Columns, @TableRowBuilder<Value> rows: () -> Rows) {
    self.init(rows(), columns(), .many(selection))
  }
  public init<Sort: SortComparator>(sortOrder: Binding<[Sort]>, @TableColumnBuilder<Value, Sort> columns: () -> Columns,
                                    @TableRowBuilder<Value> rows: () -> Rows) where Columns.TableRowValue == Sort.Compared {
    self.init(rows(), columns(), nil, _TableSort(sortOrder))
  }
  public init<Sort: SortComparator>(selection: Binding<Value.ID?>, sortOrder: Binding<[Sort]>, @TableColumnBuilder<Value, Sort> columns: () -> Columns,
                                    @TableRowBuilder<Value> rows: () -> Rows) where Columns.TableRowValue == Sort.Compared {
    self.init(rows(), columns(), .one(selection), _TableSort(sortOrder))
  }
  public init<Sort: SortComparator>(selection: Binding<Set<Value.ID>>, sortOrder: Binding<[Sort]>, @TableColumnBuilder<Value, Sort> columns: () -> Columns,
                                    @TableRowBuilder<Value> rows: () -> Rows) where Columns.TableRowValue == Sort.Compared {
    self.init(rows(), columns(), .many(selection), _TableSort(sortOrder))
  }
  // The same, naming the type of the values.
  @_alwaysEmitIntoClient
  public init(of valueType: Value.Type, @TableColumnBuilder<Value, Never> columns: () -> Columns, @TableRowBuilder<Value> rows: () -> Rows) {
    self.init(columns: columns, rows: rows)
  }
  @_alwaysEmitIntoClient
  public init(of valueType: Value.Type, selection: Binding<Value.ID?>, @TableColumnBuilder<Value, Never> columns: () -> Columns,
              @TableRowBuilder<Value> rows: () -> Rows) {
    self.init(selection: selection, columns: columns, rows: rows)
  }
  @_alwaysEmitIntoClient
  public init(of valueType: Value.Type, selection: Binding<Set<Value.ID>>, @TableColumnBuilder<Value, Never> columns: () -> Columns,
              @TableRowBuilder<Value> rows: () -> Rows) {
    self.init(selection: selection, columns: columns, rows: rows)
  }
}

// MARK: - styles

public protocol TableStyle { static var _look: _ListLook { get } ; var _alternates: Bool { get } }
public struct AutomaticTableStyle: TableStyle {
  public init() {}
  public static var _look: _ListLook { return .inset }
  public var _alternates: Bool { return true }
}
public struct InsetTableStyle: TableStyle {
  public let _alternates: Bool
  public init() { _alternates = true }
  public init(alternatesRowBackgrounds: Bool) { _alternates = alternatesRowBackgrounds }
  public static var _look: _ListLook { return .inset }
}
public struct BorderedTableStyle: TableStyle {
  public let _alternates: Bool
  public init() { _alternates = true }
  public init(alternatesRowBackgrounds: Bool) { _alternates = alternatesRowBackgrounds }
  public static var _look: _ListLook { return .bordered }
}
extension TableStyle where Self == AutomaticTableStyle { public static var automatic: AutomaticTableStyle { return .init() } }
extension TableStyle where Self == InsetTableStyle {
  public static var inset: InsetTableStyle { return .init() }
  public static func inset(alternatesRowBackgrounds: Bool) -> InsetTableStyle { return .init(alternatesRowBackgrounds: alternatesRowBackgrounds) }
}
extension TableStyle where Self == BorderedTableStyle {
  public static var bordered: BorderedTableStyle { return .init() }
  public static func bordered(alternatesRowBackgrounds: Bool) -> BorderedTableStyle { return .init(alternatesRowBackgrounds: alternatesRowBackgrounds) }
}
struct _TableStyleKey: EnvironmentKey { static let defaultValue: _ListAppearance? = nil }
struct _TableHeadersKey: EnvironmentKey { static let defaultValue = Visibility.automatic }
extension EnvironmentValues {
  internal var _tableStyle: _ListAppearance? {
    get { return self[_TableStyleKey.self] }
    set { self[_TableStyleKey.self] = newValue }
  }
  internal var _tableHeaders: Visibility {
    get { return self[_TableHeadersKey.self] }
    set { self[_TableHeadersKey.self] = newValue }
  }
}
extension View {
  public func tableStyle<S: TableStyle>(_ style: S) -> some View {
    return environment(\._tableStyle, _ListAppearance(look: S._look, alternates: style._alternates))
  }
  public func tableColumnHeaders(_ visibility: Visibility) -> some View { return environment(\._tableHeaders, visibility) }
}

// MARK: - nodes

/// What a table keeps between builds: the widths columns were dragged to,
/// and the rows opened that no binding is for.
internal final class _TableState: _PrunableState {
  var widths: [Int: CGFloat] = [:]
  var dragged: (column: Int, width: CGFloat)?
  var open: Set<AnyHashable> = []
}

/// Where a table's columns are: shared by its header and its rows.
internal final class _TableLayout {
  struct Column { let least: CGFloat, ideal: CGFloat, most: CGFloat, alignment: TableColumnAlignment }
  let columns: [Column]
  let state: _TableState
  private(set) var widths: [CGFloat] = []
  var total: CGFloat { return widths.reduce(0, +) }
  init(_ columns: [Column], _ state: _TableState) {
    self.columns = columns
    self.state = state
    widths = columns.map { $0.ideal }
  }
  /// Shares `room` out: columns get their usual widths, and what is left (or
  /// missing) goes evenly to those that can still take (or give) some.
  func fit(_ room: CGFloat) {
    widths = columns.enumerated().map { state.widths[$0] ?? $1.ideal }
    var rest = room - total
    for _ in columns.indices where Swift.abs(rest) > 0.01 {
      let able = columns.indices.filter { state.widths[$0] == nil && (rest > 0 ? widths[$0] < columns[$0].most : widths[$0] > columns[$0].least) }
      if able.isEmpty { break }
      let each = rest / CGFloat(able.count)
      for i in able {
        let w = max(columns[i].least, min(columns[i].most, widths[i] + each))
        rest -= w - widths[i]
        widths[i] = w
      }
    }
  }
  func resize(_ i: Int, to width: CGFloat) { state.widths[i] = max(columns[i].least, min(columns[i].most, width)) }
}

private func _placeCell(_ node: _ViewNode, in rect: CGRect, _ alignment: TableColumnAlignment) {
  let s = node.measure(ProposedViewSize(rect.size)), w = min(s.width, rect._width)
  node.place(in: CGRect(_x: rect._minX + (rect._width - w) * alignment.part, y: rect._minY + (rect._height - s.height) / 2,
                        width: w, height: s.height))
}
private let _cellPadding: CGFloat = 5

/// A row's cells.
internal final class _ColumnsNode: _ViewNode {
  let layout: _TableLayout
  /// Room before the first cell, for the triangles of rows with others under them.
  let indent: CGFloat
  var toggle: (() -> Void)?
  var isOpen = false
  var menu: (() -> [_MenuItemEntry])?
  init(cells: [_ViewNode], layout: _TableLayout, indent: CGFloat, environment: EnvironmentValues) {
    self.layout = layout
    self.indent = indent
    super.init(environment: environment, children: cells)
  }
  private func room(_ i: Int) -> CGFloat { return max(0, layout.widths[i] - _cellPadding * 2 - (i == 0 ? indent : 0)) }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    let h = children.enumerated().reduce(CGFloat(0)) { max($0, $1.element.measure(ProposedViewSize(width: room($1.offset), height: nil)).height) }
    return CGSize(width: proposal.width ?? layout.total, height: h)
  }
  override func place(in rect: CGRect) {
    frame = rect
    var x = rect._minX
    for (i, c) in children.enumerated() {
      let h = c.measure(ProposedViewSize(width: room(i), height: nil)).height
      _placeCell(c, in: CGRect(_x: x + _cellPadding + (i == 0 ? indent : 0), y: rect._minY + (rect._height - h) / 2, width: room(i), height: h),
                 layout.columns[i].alignment)
      x += layout.widths[i]
    }
  }
  private var triangle: CGRect { return CGRect(_x: frame._minX + indent - 14, y: frame._midY - 7, width: 14, height: 14) }
  override func hit(_ point: CGPoint) -> _ViewNode? { return toggle != nil && triangle._contains(point) ? self : super.hit(point) }
  override func tap() { toggle?() }
  override func draw(_ context: CGContext) {
    for (i, c) in children.enumerated() {
      CGContextSaveGState(context)
      CGContextClipToRect(context, CGRect(_x: c.frame._minX - 1, y: frame._minY - 2, width: room(i) + 2, height: frame._height + 4))
      c.draw(context)
      CGContextRestoreGState(context)
    }
    if toggle != nil {
      _chevron(at: CGPoint(x: triangle._midX, y: triangle._midY), isOpen ? .down : .right, Color.secondary.resolve(in: environment).paint, context)
    }
  }
}

internal enum _ChevronDirection { case up, down, right }
internal func _chevron(at p: CGPoint, _ direction: _ChevronDirection, _ paint: _Paint, _ context: CGContext) {
  let path = CGPathCreateMutable()
  switch direction {
  case .up, .down:
    let dy: CGFloat = direction == .down ? 1.75 : -1.75
    CGPathMoveToPoint(path, nil, p.x - 3, p.y - dy)
    CGPathAddLineToPoint(path, nil, p.x, p.y + dy)
    CGPathAddLineToPoint(path, nil, p.x + 3, p.y - dy)
  case .right:
    CGPathMoveToPoint(path, nil, p.x - 1.75, p.y - 3)
    CGPathAddLineToPoint(path, nil, p.x + 1.75, p.y)
    CGPathAddLineToPoint(path, nil, p.x - 1.75, p.y + 3)
  }
  paint.stroke(path, in: context, width: 1.5)
}

/// The columns' titles: a click sorts, a drag of a line between two makes
/// the column before it wider.
private final class _TableHeaderNode: _ViewNode {
  let layout: _TableLayout, sort: _TableSort?, comparators: [Any?]
  weak var context: _RenderContext?
  static let height: CGFloat = 24
  private var pressed = CGPoint(x: 0, y: 0)
  init(labels: [_ViewNode], layout: _TableLayout, sort: _TableSort?, comparators: [Any?], context: _RenderContext, environment: EnvironmentValues) {
    self.layout = layout
    self.sort = sort
    self.comparators = comparators
    self.context = context
    super.init(environment: environment, children: labels)
  }
  private func order(_ i: Int) -> SortOrder? { return comparators[i].flatMap { c in sort?.order(c) } }
  override func place(in rect: CGRect) {
    frame = rect
    var x = rect._minX
    for (i, c) in children.enumerated() {
      let mark: CGFloat = order(i) == nil ? 0 : 12
      _placeCell(c, in: CGRect(_x: x + _cellPadding, y: rect._minY, width: max(0, layout.widths[i] - _cellPadding * 2 - mark), height: rect._height),
                 layout.columns[i].alignment)
      x += layout.widths[i]
    }
  }
  override var handlesTaps: Bool { return environment.isEnabled }
  override func hit(_ point: CGPoint) -> _ViewNode? { return frame._contains(point) && handlesTaps ? self : nil }
  override func press(at point: CGPoint) { pressed = point }
  /// The column whose right edge is at `x`.
  private func edge(_ x: CGFloat) -> Int? {
    var at = frame._minX
    for (i, w) in layout.widths.enumerated() {
      at += w
      if Swift.abs(x - at) <= 4 { return i }
    }
    return nil
  }
  override func tap() {
    layout.state.dragged = nil
    if edge(pressed.x) != nil { return }
    var x = frame._minX
    for (i, w) in layout.widths.enumerated() {
      if pressed.x >= x && pressed.x < x + w, let c = comparators[i] { sort?.click(c) }
      x += w
    }
  }
  override func drag(from start: CGPoint, to point: CGPoint, ended: Bool) -> Bool {
    let state = layout.state
    if state.dragged == nil { state.dragged = edge(start.x).map { ($0, layout.widths[$0]) } }
    guard let d = state.dragged else { return false }
    // (The others keep the widths they have.)
    for (i, w) in layout.widths.enumerated() where state.widths[i] == nil { state.widths[i] = w }
    layout.resize(d.column, to: d.width + point.x - start.x)
    if ended { state.dragged = nil }
    MainActor.assumeIsolated { (context?.hostView as? _HostingViewBase)?._bn_scrolled() }
    return true
  }
  override func draw(_ context: CGContext) {
    let line = Color.primary.opacity(0.15).resolve(in: environment).paint
    var x = frame._minX
    for (i, c) in children.enumerated() {
      let w = layout.widths[i]
      CGContextSaveGState(context)
      CGContextClipToRect(context, CGRect(_x: x, y: frame._minY, width: w, height: frame._height))
      c.draw(context)
      CGContextRestoreGState(context)
      if let o = order(i) {
        _chevron(at: CGPoint(x: x + w - 10, y: frame._midY), o == .forward ? .up : .down, Color.primary.resolve(in: environment).paint, context)
      }
      x += w
      line.fill(CGPathCreateWithRect(CGRect(_x: x - 1, y: frame._minY + 4, width: 1, height: frame._height - 8), nil), in: context)
    }
  }
}

/// The titles over the rows; they scroll sideways together.
private final class _TableNode: _ViewNode {
  let header: _TableHeaderNode?
  let scroll: _ScrollNode, list: _ListNode
  let layout: _TableLayout
  init(header: _TableHeaderNode?, list node: _ViewNode, layout: _TableLayout, environment: EnvironmentValues) {
    self.header = header
    scroll = node as? _ScrollNode ?? node.children[0] as! _ScrollNode
    list = scroll.list!
    self.layout = layout
    super.init(environment: environment, children: [node] + (header.map { [$0] } ?? []))
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    // (Its rows scroll: with no size offered, enough for the columns and ten rows.)
    return CGSize(width: proposal.width ?? layout.columns.reduce(0) { $0 + $1.ideal } + list.style.margin * 2,
                  height: proposal.height ?? _TableHeaderNode.height + 240)
  }
  override func place(in rect: CGRect) {
    frame = rect
    let margin = list.style.margin, top = header == nil ? 0 : _TableHeaderNode.height
    var room = rect._width
    if NSScroller.preferredScrollerStyle == .legacy { room -= NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) }
    layout.fit(max(0, room - margin * 2))
    list.contentWidth = layout.total + margin * 2
    children[0].place(in: CGRect(_x: rect._minX, y: rect._minY + top, width: rect._width, height: max(0, rect._height - top)))
    header?.place(in: CGRect(_x: rect._minX + margin - scroll.state.offset.x, y: rect._minY, width: max(rect._width, layout.total), height: top))
  }
  override func hit(_ point: CGPoint) -> _ViewNode? {
    guard frame._contains(point) else { return nil }
    return point.y < children[0].frame._minY ? header?.hit(point) : children[0].hit(point)
  }
  override func draw(_ context: CGContext) {
    children[0].draw(context)
    guard let h = header else { return }
    let top = CGRect(_x: frame._minX, y: frame._minY, width: frame._width, height: _TableHeaderNode.height)
    CGContextSaveGState(context)
    CGContextClipToRect(context, top)
    if let b = scroll.backdrop { b.resolve(in: environment).paint.fill(CGPathCreateWithRect(top, nil), in: context) }
    h.draw(context)
    Color.primary.opacity(0.15).resolve(in: environment).paint
      .fill(CGPathCreateWithRect(CGRect(_x: top._minX, y: top._maxY - 1, width: top._width, height: 1), nil), in: context)
    CGContextRestoreGState(context)
  }
}
