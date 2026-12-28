// List styles, symbol variants and text selection.

public protocol ListStyle {}
public struct SidebarListStyle: ListStyle { public init() {} }
public struct PlainListStyle: ListStyle { public init() {} }
public struct InsetListStyle: ListStyle { public init() {} }
public struct BorderedListStyle: ListStyle { public init() {} }
public struct DefaultListStyle: ListStyle { public init() {} }
extension ListStyle where Self == SidebarListStyle { public static var sidebar: SidebarListStyle { return .init() } }
extension ListStyle where Self == PlainListStyle { public static var plain: PlainListStyle { return .init() } }
extension ListStyle where Self == InsetListStyle { public static var inset: InsetListStyle { return .init() } }
extension ListStyle where Self == BorderedListStyle { public static var bordered: BorderedListStyle { return .init() } }
extension ListStyle where Self == DefaultListStyle { public static var automatic: DefaultListStyle { return .init() } }

public struct SymbolVariants: Hashable, Sendable {
  let id: Int
  public static let none = SymbolVariants(id: 0)
  public static let circle = SymbolVariants(id: 1)
  public static let square = SymbolVariants(id: 2)
  public static let fill = SymbolVariants(id: 3)
  public static let slash = SymbolVariants(id: 4)
  public static let rectangle = SymbolVariants(id: 5)
}

public protocol TextSelectability {}
public struct EnabledTextSelectability: TextSelectability { public init() {} }
public struct DisabledTextSelectability: TextSelectability { public init() {} }
extension TextSelectability where Self == EnabledTextSelectability { public static var enabled: EnabledTextSelectability { return .init() } }
extension TextSelectability where Self == DisabledTextSelectability { public static var disabled: DisabledTextSelectability { return .init() } }

extension View {
  public func listStyle<S: ListStyle>(_ style: S) -> some View { return self }
  public func listRowSeparator(_ visibility: Visibility, edges: VerticalEdge.Set = .all) -> some View { return self }
  public func symbolVariant(_ variant: SymbolVariants) -> some View { return self }
  /// With `.enabled`, a drag across the view's text selects it, and Copy
  /// copies it (a click clears the selection).
  public func textSelection<S: TextSelectability>(_ selectability: S) -> some View {
    return modifier(_TextSelectionModifier(enabled: S.self == EnabledTextSelectability.self))
  }
  public func monospacedDigit() -> some View { return self }
  public func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { return self }
  public func toolbar(removing defaultItemKind: ToolbarDefaultItemKind?) -> some View { return self }
  public func toolbar(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { return self }
  /// A right click on the view shows its menu items (buttons, dividers,
  /// menus) as a context menu.
  public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> some View {
    return modifier(_ContextMenuModifier(items: menuItems()))
  }
  public func colorEffect(_ shader: Shader, isEnabled: Bool = true) -> some View { return self }
  nonisolated public func visualEffect<E: VisualEffect>(
    _ effect: @escaping @Sendable (EmptyVisualEffect, GeometryProxy) -> E) -> some View {
    return self
  }
  nonisolated public func keyframeAnimator<Value, C: View, K: Keyframes>(
    initialValue: Value, repeating: Bool = true,
    @ViewBuilder content: @escaping @Sendable (PlaceholderContentView<Self>, Value) -> C,
    @KeyframesBuilder<Value> keyframes: @escaping (Value) -> K) -> some View where Value == K.Value {
    return content(PlaceholderContentView(content: self), initialValue)
  }
}
extension VerticalEdge {
  /// Frozen in Apple's SDK: programs take its static values from rax/eax.
  @frozen
  public struct Set: OptionSet, Sendable {
    public let rawValue: Int8
    public init(rawValue: Int8) { self.rawValue = rawValue }
    public static let top = Set(rawValue: 1)
    public static let bottom = Set(rawValue: 2)
    public static let all: Set = [.top, .bottom]
  }
}
