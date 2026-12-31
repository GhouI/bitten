// Menu commands.

public struct _ResolvedCommands {
  internal var groups: [_CommandGroupEntry] = []
  internal init() {}
}
internal struct _CommandGroupEntry {
  enum Where { case before, after, replacing, menu(String) }
  var placement: CommandGroupPlacement?
  var position: Where
  var items: [_MenuItemEntry]
}
/// A menu item built from a command's content.
internal struct _MenuItemEntry {
  var title: String
  var action: (() -> Void)?
  var shortcut: KeyboardShortcut?
  var children: [_MenuItemEntry]?
  var isSeparator = false
  var enabled = true
  var on = false
  var systemImage: String? = nil
}
/// The environment and state commands being resolved read.
@MainActor var _commandInputs: _ViewInputs?

public struct _CommandsInputs {
  internal var resolved: _Box<_ResolvedCommands>
  internal init() { resolved = _Box(_ResolvedCommands()) }
}
public struct _CommandsOutputs {
  internal init() {}
}

public protocol Commands {
  associatedtype Body: Commands
  @CommandsBuilder var body: Self.Body { get }
  static func _makeCommands(content: _GraphValue<Self>, inputs: _CommandsInputs) -> _CommandsOutputs
  func _resolve(into resolved: inout _ResolvedCommands)
}

extension Commands {
  public static func _makeCommands(content: _GraphValue<Self>, inputs: _CommandsInputs) -> _CommandsOutputs {
    content.value._resolve(into: &inputs.resolved.value)
    return _CommandsOutputs()
  }
  public func _resolve(into resolved: inout _ResolvedCommands) {
    if Body.self == Never.self { return }
    MainActor.assumeIsolated {
      var c = self
      if let inputs = _commandInputs {
        let own = inputs.named(String(describing: Self.self))
        _installDynamicProperties(&c, inputs: own)
        _commandInputs = own
        c.body._resolve(into: &resolved)
        _commandInputs = inputs
      } else {
        c.body._resolve(into: &resolved)
      }
    }
  }
}

extension Never: Commands {}

@frozen
public struct EmptyCommands: Commands {
  @inlinable public init() {}
  public typealias Body = Never
  public var body: Never { return fatalError("EmptyCommands has no body") }
  public func _resolve(into resolved: inout _ResolvedCommands) {}
}

@frozen
public struct TupleCommandContent<T>: Commands {
  public var value: T
  public init(_ value: T) { self.value = value }
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public func _resolve(into resolved: inout _ResolvedCommands) {
    var r = resolved
    _forEachTupleElement(value) { (c: Any) in
      if let cmd = c as? any Commands { cmd._resolveAny(into: &r) }
    }
    resolved = r
  }
}
extension Commands {
  fileprivate func _resolveAny(into r: inout _ResolvedCommands) { _resolve(into: &r) }
}

@resultBuilder
public struct CommandsBuilder {
  @_alwaysEmitIntoClient public static func buildExpression<Content: Commands>(_ content: Content) -> Content { content }
  @_alwaysEmitIntoClient public static func buildBlock() -> EmptyCommands { EmptyCommands() }
  @_alwaysEmitIntoClient public static func buildBlock<C: Commands>(_ content: C) -> C { content }
  @_alwaysEmitIntoClient
  public static func buildBlock<each Content: Commands>(_ content: repeat each Content) -> some Commands {
    return TupleCommandContent((repeat each content))
  }
  @_alwaysEmitIntoClient public static func buildOptional<C: Commands>(_ c: C?) -> C? { c }
}
extension Optional: Commands where Wrapped: Commands {
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public func _resolve(into resolved: inout _ResolvedCommands) { self?._resolve(into: &resolved) }
}

public struct CommandGroupPlacement: Sendable {
  let name: String
  public static let appInfo = CommandGroupPlacement(name: "appInfo")
  public static let appSettings = CommandGroupPlacement(name: "appSettings")
  public static let systemServices = CommandGroupPlacement(name: "systemServices")
  public static let appVisibility = CommandGroupPlacement(name: "appVisibility")
  public static let appTermination = CommandGroupPlacement(name: "appTermination")
  public static let newItem = CommandGroupPlacement(name: "newItem")
  public static let saveItem = CommandGroupPlacement(name: "saveItem")
  public static let importExport = CommandGroupPlacement(name: "importExport")
  public static let printItem = CommandGroupPlacement(name: "printItem")
  public static let undoRedo = CommandGroupPlacement(name: "undoRedo")
  public static let pasteboard = CommandGroupPlacement(name: "pasteboard")
  public static let textEditing = CommandGroupPlacement(name: "textEditing")
  public static let textFormatting = CommandGroupPlacement(name: "textFormatting")
  public static let toolbar = CommandGroupPlacement(name: "toolbar")
  public static let sidebar = CommandGroupPlacement(name: "sidebar")
  public static let windowSize = CommandGroupPlacement(name: "windowSize")
  public static let windowList = CommandGroupPlacement(name: "windowList")
  public static let singleWindowList = CommandGroupPlacement(name: "singleWindowList")
  public static let windowArrangement = CommandGroupPlacement(name: "windowArrangement")
  public static let help = CommandGroupPlacement(name: "help")
}

extension _ViewNode {
  /// The text in the tree, as a menu item shows it.
  var menuTitle: String { return (self as? _TextNode)?.string ?? children.map { $0.menuTitle }.joined() }
  /// The first symbol in the tree.
  var menuSymbol: String? {
    if let image = self as? _ImageNode { return (image.provider as? _NamedImageBox)?.name }
    for c in children { if let s = c.menuSymbol { return s } }
    return nil
  }
}

/// Turns a view tree of buttons, dividers and menus into menu items.
internal func _menuItems<V: View>(_ content: V, environment changes: [(inout EnvironmentValues) -> Void] = []) -> [_MenuItemEntry] {
  let context = _RenderContext()
  var environment = MainActor.assumeIsolated { _commandInputs?.environment } ?? EnvironmentValues()
  for change in changes { change(&environment) }
  let node = _makeNode(content, inputs: _ViewInputs(_GraphInputs(environment: environment, context: context, path: "")))
  var out: [_MenuItemEntry] = []
  func walk(_ n: _ViewNode) {
    if let b = n as? _ButtonNode {
      var e = _MenuItemEntry(title: b.title, action: b.menuEntries == nil ? b.action : nil,
                             shortcut: b.environment._keyboardShortcut, children: b.menuEntries)
      e.enabled = b.environment.isEnabled
      e.systemImage = b.menuSymbol
      out.append(e)
      return
    }
    if let items = n.menuItems {
      out.append(contentsOf: items())
      return
    }
    // Text by itself is an item that can't be chosen.
    if let t = n as? _TextNode {
      var e = _MenuItemEntry(title: t.string, action: nil, shortcut: nil, children: nil)
      e.enabled = false
      out.append(e)
      return
    }
    if n is _DividerNode {
      out.append(_MenuItemEntry(title: "", action: nil, shortcut: nil, children: nil, isSeparator: true))
      return
    }
    for c in n.children { walk(c) }
  }
  walk(node)
  return out
}

public struct CommandGroup<Content: View>: Commands {
  let entry: (_ResolvedCommands) -> _CommandGroupEntry
  public init(before group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
    let content = addition()
    entry = { _ in _CommandGroupEntry(placement: group, position: .before, items: _menuItems(content)) }
  }
  public init(after group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
    let content = addition()
    entry = { _ in _CommandGroupEntry(placement: group, position: .after, items: _menuItems(content)) }
  }
  public init(replacing group: CommandGroupPlacement, @ViewBuilder addition: () -> Content) {
    let content = addition()
    entry = { _ in _CommandGroupEntry(placement: group, position: .replacing, items: _menuItems(content)) }
  }
  public typealias Body = Never
  public var body: Never { return fatalError("CommandGroup has no body") }
  public func _resolve(into resolved: inout _ResolvedCommands) { resolved.groups.append(entry(resolved)) }
}

public struct CommandMenu<Content: View>: Commands {
  let name: String
  let content: Content
  public init(_ nameKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
    name = Text(nameKey)._string
    self.content = content()
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ name: S, @ViewBuilder content: () -> Content) {
    self.name = String(name)
    self.content = content()
  }
  public init(_ name: Text, @ViewBuilder content: () -> Content) {
    self.name = name._string
    self.content = content()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("CommandMenu has no body") }
  public func _resolve(into resolved: inout _ResolvedCommands) {
    resolved.groups.append(_CommandGroupEntry(placement: nil, position: .menu(name), items: _menuItems(content)))
  }
}

public struct SidebarCommands: Commands {
  public init() {}
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public func _resolve(into resolved: inout _ResolvedCommands) {}
}
public struct ToolbarCommands: Commands {
  public init() {}
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public func _resolve(into resolved: inout _ResolvedCommands) {}
}
public struct TextEditingCommands: Commands {
  public init() {}
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
  public func _resolve(into resolved: inout _ResolvedCommands) {}
}
