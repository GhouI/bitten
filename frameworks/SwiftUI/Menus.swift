// Picker and Menu, with their styles.

import CoreGraphics

/// Picker: the option whose tag matches the selection is shown (menu
/// style, clicking cycles through the options) or highlighted (segmented,
/// clicking picks one).
public struct Picker<Label: View, SelectionValue: Hashable, Content: View>: View {
  let selection: Binding<SelectionValue>
  let label: Label
  let content: Content
  public init(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.selection = selection
    self.content = content()
    self.label = label()
  }
  public init(selection: Binding<SelectionValue>, label: Label, @ViewBuilder content: () -> Content) {
    self.selection = selection
    self.content = content()
    self.label = label
  }
  public typealias Body = Never
  public var body: Never { return fatalError("Picker has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Picker>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    // Sections' options are the picker's options (their headers title
    // groups of a menu; here they are left out).
    // The menu's layout: dividers become separators and sections' headers
    // titles over their options.
    var layout: [_PickerMenuEntry] = []
    func flatten(_ nodes: [_ViewNode]) -> [_ViewNode] {
      return nodes.flatMap { n -> [_ViewNode] in
        if let stack = n as? _StackNode, let items = stack.sectionItems {
          if stack.children.count > items.count, let first = stack.children.first, !items.contains(where: { $0 === first }),
             let title = _firstText(in: first) {
            if !layout.isEmpty { layout.append(.separator) }
            layout.append(.header(title))
          }
          return flatten(items)
        }
        if n is _DividerNode { layout.append(.separator); return [n] }
        layout.append(.option(n))
        return [n]
      }
    }
    let options = flatten(_makeNodes(v.content, inputs: inputs.named("options")))
    if _debugTree { _dbg("bitten: picker of \(SelectionValue.self): \(options.count) options from \(Content.self)") }
    func tag(_ n: _ViewNode) -> SelectionValue? {
      if case .tagged(let t)? = n.layoutValues[ObjectIdentifier(TagValueTraitKey<SelectionValue>.self)]
        as? TagValueTraitKey<SelectionValue>.Value { return t }
      return nil
    }
    let current = v.selection.wrappedValue
    let binding = v.selection
    if inputs.environment._pickerStyle == .segmented {
      var segs: [_ViewNode] = []
      for o in options {
        let t = tag(o)
        let selected = t == current
        let seg = _ControlNode(environment: inputs.environment, children: [
          _PaddingNode(insets: EdgeInsets(top: 3, leading: 8, bottom: 3, trailing: 8), environment: inputs.environment,
                       children: [o]),
        ])
        if let t = t { seg.onTap = { _ in binding.wrappedValue = t } }
        let bg = _ShapeNode(shape: RoundedRectangle(cornerRadius: 5),
                            paint: selected ? _Paint(r: 1, g: 1, b: 1, a: 1) : _Paint(r: 0, g: 0, b: 0, a: 0.06),
                            eoFill: false, stroke: nil, environment: inputs.environment)
        segs.append(_LayeredNode(primary: seg, layer: bg, alignment: .center, behind: true, environment: inputs.environment))
      }
      return _ViewOutputs(_StackNode(axis: .horizontal, alignment: .center, spacing: 1, environment: inputs.environment,
                                     children: segs))
    }
    let shown = options.first { tag($0) == current } ?? options.first ?? _EmptyNode(environment: inputs.environment)
    let tags = options.compactMap(tag)
    var entries: [_PickerMenuItem] = []
    var optionIndex = 0
    for e in layout {
      switch e {
      case .separator: if !entries.isEmpty { entries.append(.separator) }
      case .header(let t): entries.append(.header(t))
      case .option(let n):
        guard tag(n) != nil else { continue }
        entries.append(.option(_firstText(in: n) ?? "", optionIndex))
        optionIndex += 1
      }
    }
    let anchor = _WeakNode()
    // Weakly: the button is in the host's own tree.
    let host = inputs.base.context.hostView
    let menu = _ButtonNode(label: shown, action: { [weak host] in
      guard !tags.isEmpty else { return }
      let i = tags.firstIndex(of: binding.wrappedValue)
      // A menu of the options over the picker, the current one checked
      // and placed where the picker is (as macOS pops menus up).
      if let host = host, let node = anchor.node {
        _PickerMenuTarget.show(entries, selected: i, at: node.frame, in: host) { k in binding.wrappedValue = tags[k] }
        return
      }
      binding.wrappedValue = tags[((i ?? -1) + 1) % tags.count]
    }, style: .bordered, environment: inputs.environment)
    anchor.node = menu
    var children: [_ViewNode] = []
    if Label.self != EmptyView.self && !inputs.environment._labelsHidden {
      children.append(_makeNode(v.label, inputs: inputs.named("label")))
      if inputs.environment._formGrouped { children.append(_SpacerNode(minLength: 8, environment: inputs.environment)) }
    }
    children.append(menu)
    let row = _StackNode(axis: .horizontal, alignment: .center, spacing: 6, environment: inputs.environment, children: children)
    // In a menu a picker is a submenu of its options, the chosen one
    // checked; an inline one's options are in the menu itself.
    let label = v.label
    row.menuItems = {
      let now = binding.wrappedValue
      let items = entries.map { entry -> _MenuItemEntry in
        switch entry {
        case .separator: return _MenuItemEntry(title: "", isSeparator: true)
        case .header(let title): return _MenuItemEntry(title: title, enabled: false)
        case .option(let title, let k): return _MenuItemEntry(title: title, action: { binding.wrappedValue = tags[k] }, on: tags[k] == now)
        }
      }
      if inputs.environment._pickerStyle == .inline { return items }
      let title = Label.self == EmptyView.self ? "" : _makeNode(label, inputs: inputs.named("label")).menuTitle
      return [_MenuItemEntry(title: title, children: items)]
    }
    return _ViewOutputs(row)
  }
}
extension Picker where Label == Text {
  public init(_ titleKey: LocalizedStringKey, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
    self.init(selection: selection, content: content, label: { Text(titleKey) })
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
    self.init(selection: selection, content: content, label: { Text(title) })
  }
}
/// The first text in a view tree (a picker option's title).
internal func _firstText(in node: _ViewNode) -> String? {
  if let t = node as? _TextNode { return t.string }
  for c in node.children { if let s = _firstText(in: c) { return s } }
  return nil
}
internal final class _WeakNode { weak var node: _ViewNode? }

/// Shows a picker's options as a pop-up menu and reports the chosen one.
final class _PickerMenuTarget: NSObject {
  let choose: (Int) -> Void
  init(_ choose: @escaping (Int) -> Void) { self.choose = choose }
  @objc(choosePickerItem:) func choosePickerItem(_ sender: NSMenuItem) {
    MainActor.assumeIsolated { choose(sender.tag) }
  }
  /// The menu in use keeps its target (menu items hold theirs weakly).
  nonisolated(unsafe) static var current: _PickerMenuTarget?
  static func show(_ entries: [_PickerMenuItem], selected: Int?, at rect: CGRect, in view: NSView,
                   choose: @escaping (Int) -> Void) {
    let target = _PickerMenuTarget(choose)
    current = target
    let menu = NSMenu(title: "")
    var selectedItem: NSMenuItem?
    for e in entries {
      switch e {
      case .separator:
        menu.addItem(NSMenuItem.separator())
      case .header(let title):
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
      case .option(let title, let k):
        let item = NSMenuItem(title: title, action: #selector(_PickerMenuTarget.choosePickerItem(_:)), keyEquivalent: "")
        item.target = target
        item.tag = k
        if k == selected {
          item.state = 1  // on
          selectedItem = item
        }
        menu.addItem(item)
      }
    }
    let item = selectedItem
    _ = menu.popUp(positioning: item, at: NSMakePoint(rect.origin.x, rect.origin.y), in: view)
  }
}

/// What a picker's content lays out in its menu.
internal enum _PickerMenuEntry { case option(_ViewNode), separator, header(String) }
/// A picker menu's items: options (their index among the options),
/// separators and section titles.
internal enum _PickerMenuItem { case option(String, Int), separator, header(String) }

internal enum _PickerAppearance { case automatic, menu, segmented, inline, radioGroup }
struct _PickerStyleKey: EnvironmentKey { static let defaultValue = _PickerAppearance.automatic }
extension EnvironmentValues {
  internal var _pickerStyle: _PickerAppearance {
    get { return self[_PickerStyleKey.self] }
    set { self[_PickerStyleKey.self] = newValue }
  }
}
public protocol PickerStyle {}
public struct MenuPickerStyle: PickerStyle { public init() {} }
public struct SegmentedPickerStyle: PickerStyle { public init() {} }
public struct InlinePickerStyle: PickerStyle { public init() {} }
public struct RadioGroupPickerStyle: PickerStyle { public init() {} }
public struct DefaultPickerStyle: PickerStyle { public init() {} }
extension PickerStyle where Self == MenuPickerStyle { public static var menu: MenuPickerStyle { return .init() } }
extension PickerStyle where Self == SegmentedPickerStyle { public static var segmented: SegmentedPickerStyle { return .init() } }
extension PickerStyle where Self == InlinePickerStyle { public static var inline: InlinePickerStyle { return .init() } }
extension PickerStyle where Self == RadioGroupPickerStyle { public static var radioGroup: RadioGroupPickerStyle { return .init() } }
extension PickerStyle where Self == DefaultPickerStyle { public static var automatic: DefaultPickerStyle { return .init() } }
extension View {
  public func pickerStyle<S: PickerStyle>(_ style: S) -> some View {
    let a: _PickerAppearance = style is SegmentedPickerStyle ? .segmented : style is MenuPickerStyle ? .menu
      : style is InlinePickerStyle ? .inline : style is RadioGroupPickerStyle ? .radioGroup : .automatic
    return environment(\._pickerStyle, a)
  }
}

public struct Menu<Label: View, Content: View>: View {
  let label: Label, content: Content
  public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.content = content()
    self.label = label()
  }
  public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label, primaryAction: @escaping () -> Void) {
    self.init(content: content, label: label)
  }
  public typealias Body = Never
  public var body: Never { return fatalError("Menu has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Menu>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let environment = inputs.environment
    let items = _menuItems(v.content, environment: [{ $0 = environment }])
    let anchor = _WeakNode()
    // Weakly: the button is in the host's own tree.
    let host = inputs.base.context.hostView
    let button = _ButtonNode(label: _makeNode(v.label, inputs: inputs.named("label")), action: { [weak host] in
      // A click pops the menu up below the button, as on macOS; choosing
      // an item runs its action.
      guard let host = host, let node = anchor.node, !items.isEmpty else { return }
      MainActor.assumeIsolated {
        let menu = _bn_contextMenu(items)
        _ = menu.popUp(positioning: nil, at: NSPoint(x: node.frame._minX, y: node.frame._maxY + 2), in: host)
      }
    }, style: inputs.environment._buttonStyle, environment: inputs.environment)
    anchor.node = button
    button.menuEntries = items
    return _ViewOutputs(button)
  }
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) where Label == Text {
    self.init(content: content, label: { Text(title) })
  }
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) where Label == Text {
    self.init(content: content, label: { Text(titleKey) })
  }
}
public protocol MenuStyle {}
public struct ButtonMenuStyle: MenuStyle { public init() {} }
public struct BorderlessButtonMenuStyle: MenuStyle { public init() {} }
public struct BorderedButtonMenuStyle: MenuStyle { public init() {} }
public struct DefaultMenuStyle: MenuStyle { public init() {} }
extension MenuStyle where Self == ButtonMenuStyle { public static var button: ButtonMenuStyle { return .init() } }
extension MenuStyle where Self == BorderlessButtonMenuStyle {
  public static var borderlessButton: BorderlessButtonMenuStyle { return .init() }
}
extension MenuStyle where Self == BorderedButtonMenuStyle { public static var borderedButton: BorderedButtonMenuStyle { return .init() } }
extension MenuStyle where Self == DefaultMenuStyle { public static var automatic: DefaultMenuStyle { return .init() } }
extension View {
  public func menuStyle<S: MenuStyle>(_ style: S) -> some View { return self }
  public func menuIndicator(_ visibility: Visibility) -> some View { return environment(\.menuIndicatorVisibility, visibility) }
}
