// TextEditor, DatePicker, ColorPicker, searchable, ForEach's onDelete and
// onMove, and tables written row by row (TableRow).
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

// MARK: - TextEditor

/// Several lines of editable text, as tall as it is offered.
public struct TextEditor: View {
  let text: Binding<String>
  public init(text: Binding<String>) { self.text = text }
  public typealias Body = Never
  public var body: Never { return fatalError("TextEditor has no body") }
  nonisolated public static func _makeView(view: _GraphValue<TextEditor>, inputs: _ViewInputs) -> _ViewOutputs {
    let state = inputs.base.context.store(inputs.base.path + "#editor") { _TextFieldState() }
    let node = _TextFieldNode(text: view.value.text, prompt: "", font: inputs.environment.font ?? .body,
                              focus: inputs.environment._focus, state: state, environment: inputs.environment)
    node.multiline = true
    return _ViewOutputs(node)
  }
}

// MARK: - DatePicker

public struct DatePickerComponents: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let hourAndMinute = DatePickerComponents(rawValue: 0x0c)
  public static let date = DatePickerComponents(rawValue: 0x1c << 3)
}

public protocol DatePickerStyle {}
public struct DefaultDatePickerStyle: DatePickerStyle { public init() {} }
public struct CompactDatePickerStyle: DatePickerStyle { public init() {} }
public struct FieldDatePickerStyle: DatePickerStyle { public init() {} }
public struct StepperFieldDatePickerStyle: DatePickerStyle { public init() {} }
public struct GraphicalDatePickerStyle: DatePickerStyle { public init() {} }
extension DatePickerStyle where Self == DefaultDatePickerStyle { public static var automatic: DefaultDatePickerStyle { .init() } }
extension DatePickerStyle where Self == CompactDatePickerStyle { public static var compact: CompactDatePickerStyle { .init() } }
extension DatePickerStyle where Self == FieldDatePickerStyle { public static var field: FieldDatePickerStyle { .init() } }
extension DatePickerStyle where Self == StepperFieldDatePickerStyle {
  public static var stepperField: StepperFieldDatePickerStyle { .init() }
}
extension DatePickerStyle where Self == GraphicalDatePickerStyle { public static var graphical: GraphicalDatePickerStyle { .init() } }
extension View {
  public func datePickerStyle<S: DatePickerStyle>(_ style: S) -> some View { return self }
}

/// A date shown in a field with arrows that step it: a day at a time when
/// the date is shown, else a minute; kept within the range.
public struct DatePicker<Label: View>: View {
  let selection: Binding<Date>
  let range: ClosedRange<Date>
  let components: DatePickerComponents
  let label: Label
  @Environment(\.locale) private var locale
  public init(selection: Binding<Date>, displayedComponents: DatePickerComponents = [.hourAndMinute, .date],
              @ViewBuilder label: () -> Label) {
    self.selection = selection
    range = Date.distantPast...Date.distantFuture
    components = displayedComponents
    self.label = label()
  }
  public init(selection: Binding<Date>, in range: ClosedRange<Date>,
              displayedComponents: DatePickerComponents = [.hourAndMinute, .date], @ViewBuilder label: () -> Label) {
    self.selection = selection
    self.range = range
    components = displayedComponents
    self.label = label()
  }
  public init(selection: Binding<Date>, in range: PartialRangeFrom<Date>,
              displayedComponents: DatePickerComponents = [.hourAndMinute, .date], @ViewBuilder label: () -> Label) {
    self.init(selection: selection, in: range.lowerBound...Date.distantFuture, displayedComponents: displayedComponents,
              label: label)
  }
  public init(selection: Binding<Date>, in range: PartialRangeThrough<Date>,
              displayedComponents: DatePickerComponents = [.hourAndMinute, .date], @ViewBuilder label: () -> Label) {
    self.init(selection: selection, in: Date.distantPast...range.upperBound, displayedComponents: displayedComponents,
              label: label)
  }
  private var text: String {
    let showsDate = components.contains(.date), showsTime = components.contains(.hourAndMinute)
    let style = Date.FormatStyle(date: showsDate ? .numeric : .omitted, time: showsTime ? .shortened : .omitted, locale: locale)
    return selection.wrappedValue.formatted(style)
  }
  private func step(_ n: Int) {
    let unit: Calendar.Component = components.contains(.date) ? .day : .minute
    guard let d = Calendar.current.date(byAdding: unit, value: n, to: selection.wrappedValue) else { return }
    selection.wrappedValue = Swift.min(Swift.max(d, range.lowerBound), range.upperBound)
  }
  public var body: some View {
    HStack(spacing: 6) {
      label
      Text(verbatim: text)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.5), lineWidth: 1))
      VStack(spacing: 0) {
        Button(action: { step(1) }) { Image(systemName: "chevron.up").font(.system(size: 8)) }.buttonStyle(.borderless)
        Button(action: { step(-1) }) { Image(systemName: "chevron.down").font(.system(size: 8)) }.buttonStyle(.borderless)
      }
    }
  }
}
extension DatePicker where Label == Text {
  public init(_ titleKey: LocalizedStringKey, selection: Binding<Date>,
              displayedComponents: DatePickerComponents = [.hourAndMinute, .date]) {
    self.init(selection: selection, displayedComponents: displayedComponents) { Text(titleKey) }
  }
  public init(_ titleKey: LocalizedStringKey, selection: Binding<Date>, in range: ClosedRange<Date>,
              displayedComponents: DatePickerComponents = [.hourAndMinute, .date]) {
    self.init(selection: selection, in: range, displayedComponents: displayedComponents) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, selection: Binding<Date>,
                                 displayedComponents: DatePickerComponents = [.hourAndMinute, .date]) {
    self.init(selection: selection, displayedComponents: displayedComponents) { Text(title) }
  }
}

// MARK: - ColorPicker

/// A label and a swatch of the chosen colour.
public struct ColorPicker<Label: View>: View {
  let color: Color
  let label: Label
  public init(selection: Binding<Color>, supportsOpacity: Bool = true, @ViewBuilder label: () -> Label) {
    color = selection.wrappedValue
    self.label = label()
  }
  public init(selection: Binding<CGColor>, supportsOpacity: Bool = true, @ViewBuilder label: () -> Label) {
    color = Color(cgColor: selection.wrappedValue)
    self.label = label()
  }
  public var body: some View {
    HStack(spacing: 6) {
      label
      RoundedRectangle(cornerRadius: 3).fill(color)
        .frame(width: 38, height: 18)
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.secondary.opacity(0.6), lineWidth: 1))
    }
  }
}
extension ColorPicker where Label == Text {
  public init(_ titleKey: LocalizedStringKey, selection: Binding<Color>, supportsOpacity: Bool = true) {
    self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, selection: Binding<Color>, supportsOpacity: Bool = true) {
    self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(title) }
  }
  public init(_ titleKey: LocalizedStringKey, selection: Binding<CGColor>, supportsOpacity: Bool = true) {
    self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(titleKey) }
  }
}

// MARK: - searchable

public struct SearchFieldPlacement: Sendable {
  let rawValue: Int
  public static let automatic = SearchFieldPlacement(rawValue: 0)
  public static let toolbar = SearchFieldPlacement(rawValue: 1)
  public static let sidebar = SearchFieldPlacement(rawValue: 2)
}

/// A search field in the window's toolbar, or above the view where there is
/// none to put it in.
struct _SearchableModifier: ViewModifier {
  let text: Binding<String>
  let prompt: String
  var placement = SearchFieldPlacement.automatic
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value, content = body(_Graph(), inputs).node
    if inputs.base.context.bridgesToolbars && !inputs.environment._inSheet && m.placement.rawValue != SearchFieldPlacement.sidebar.rawValue {
      let node = _ToolbarNode(content: content, environment: inputs.environment)
      node.entries = [_ToolbarEntry(id: "search", placement: ._search, make: { AnyView(_ToolbarSearchField(text: m.text, prompt: m.prompt)) },
                                    environment: _toolbarEnvironment(inputs.environment))]
      return _ViewOutputs(node)
    }
    let field = HStack(spacing: 4) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(m.prompt, text: m.text)
    }.padding(6)
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: .center, spacing: 0, environment: inputs.environment,
                                   children: [_makeNode(field, inputs: inputs.named("search")), content]))
  }
}

extension View {
  public func searchable(text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: Text? = nil) -> some View {
    return modifier(_SearchableModifier(text: text, prompt: prompt?._string ?? "Search", placement: placement))
  }
  public func searchable(text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: LocalizedStringKey) -> some View {
    return modifier(_SearchableModifier(text: text, prompt: Text(prompt)._string, placement: placement))
  }
  @_disfavoredOverload
  public func searchable<S: StringProtocol>(text: Binding<String>, placement: SearchFieldPlacement = .automatic, prompt: S) -> some View {
    return modifier(_SearchableModifier(text: text, prompt: String(prompt), placement: placement))
  }
  public func searchable(text: Binding<String>, isPresented: Binding<Bool>, placement: SearchFieldPlacement = .automatic,
                         prompt: Text? = nil) -> some View {
    return modifier(_SearchableModifier(text: text, prompt: prompt?._string ?? "Search", placement: placement))
  }
  public func searchSuggestions<S: View>(@ViewBuilder _ suggestions: () -> S) -> some View { return self }
}

// MARK: - ForEach's editing actions

extension ForEach where Content: View {
  /// (Lists here have no delete or move gestures; the actions are kept for
  /// callers that run them.)
  public func onDelete(perform action: ((IndexSet) -> Void)?) -> Self { return self }
  public func onMove(perform action: ((IndexSet, Int) -> Void)?) -> Self { return self }
  public func onInsert(of supportedContentTypes: [UTType], perform action: @escaping (Int, [NSItemProvider]) -> Void) -> Self {
    return self
  }
}

// MARK: - tables written row by row

/// One row of a table.
public struct TableRow<Value: Identifiable>: TableRowContent {
  public typealias TableRowValue = Value
  public typealias TableRowBody = Never
  let value: Value
  public init(_ value: Value) { self.value = value }
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [Value] { return [value] }
}

/// Rows gathered by a TableRowBuilder.
public struct _TableRows<Value: Identifiable>: TableRowContent {
  public typealias TableRowValue = Value
  public typealias TableRowBody = Never
  let values: [Value]
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [Value] { return values }
}

extension _ConditionalContent where TrueContent: TableRowContent, FalseContent: TableRowContent {
  @usableFromInline internal init(storage: Storage) { self.storage = storage }
}
/// (Both are of rows of one value: a table's builder sees to that.)
extension _ConditionalContent: TableRowContent where TrueContent: TableRowContent, FalseContent: TableRowContent {
  public typealias TableRowValue = TrueContent.TableRowValue
  public typealias TableRowBody = Never
  public var tableRowBody: Never { fatalError("no body") }
  public func _rows() -> [TrueContent.TableRowValue] {
    switch storage {
    case .trueContent(let t): return t._rows()
    case .falseContent(let f): return f._rows().map { $0 as! TrueContent.TableRowValue }
    }
  }
}

@resultBuilder
public struct TableRowBuilder<Value: Identifiable> {
  public static func buildExpression<R: TableRowContent>(_ r: R) -> _TableRows<Value> where R.TableRowValue == Value {
    return _TableRows(values: r._rows())
  }
  public static func buildBlock(_ parts: _TableRows<Value>...) -> _TableRows<Value> {
    return _TableRows(values: parts.flatMap { $0.values })
  }
  public static func buildArray(_ parts: [_TableRows<Value>]) -> _TableRows<Value> {
    return _TableRows(values: parts.flatMap { $0.values })
  }
  public static func buildOptional(_ part: _TableRows<Value>?) -> _TableRows<Value> { return part ?? _TableRows(values: []) }
  public static func buildEither(first: _TableRows<Value>) -> _TableRows<Value> { return first }
  public static func buildEither(second: _TableRows<Value>) -> _TableRows<Value> { return second }
}

extension Table {
  public init(of valueType: Value.Type, @TableColumnBuilder<Value, Never> columns: () -> Columns,
              @TableRowBuilder<Value> rows: () -> Rows) where Rows == _TableRows<Value> {
    self.init(_rows: rows(), columns: columns(), selection: nil)
  }
  public init(of valueType: Value.Type, selection: Binding<Value.ID?>, @TableColumnBuilder<Value, Never> columns: () -> Columns,
              @TableRowBuilder<Value> rows: () -> Rows) where Rows == _TableRows<Value> {
    self.init(_rows: rows(), columns: columns(), selection: selection)
  }
}

// MARK: - redaction

public struct RedactionReasons: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let placeholder = RedactionReasons(rawValue: 1 << 0)
  public static let privacy = RedactionReasons(rawValue: 1 << 1)
  public static let invalidated = RedactionReasons(rawValue: 1 << 2)
}
struct _RedactionReasonsKey: EnvironmentKey { static let defaultValue: RedactionReasons = [] }
extension EnvironmentValues {
  public var redactionReasons: RedactionReasons {
    get { return self[_RedactionReasonsKey.self] }
    set { self[_RedactionReasonsKey.self] = newValue }
  }
}
extension View {
  /// The reasons go into the environment (views that read them can hide
  /// their content); the view itself is drawn as it is.
  public func redacted(reason: RedactionReasons) -> some View {
    return transformEnvironment(\.redactionReasons) { $0.formUnion(reason) }
  }
  public func unredacted() -> some View { return environment(\.redactionReasons, []) }
  public func privacySensitive(_ sensitive: Bool = true) -> some View { return self }
}
