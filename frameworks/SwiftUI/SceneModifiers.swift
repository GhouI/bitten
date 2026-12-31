// Scene modifiers (commands, default size, resizability, window styles,
// launch behaviour), the actions that open windows, and the main menu built
// from the app's commands.

import CoreGraphics

/// What modifiers set on the scenes inside them.
struct _SceneConfig {
  var defaultSize: CGSize?
  var defaultPosition: UnitPoint?
  var resizability: WindowResizability = .automatic
  var hiddenTitleBar = false
  var launchBehavior: SceneLaunchBehavior = .automatic
  var commandsRemoved = false
  /// The outside events that open a new window of the scene; nil for a
  /// scene that says nothing about them.
  var opensFor: Set<String>?
  /// A menu bar extra opens a window, not a menu.
  var extraShowsWindow = false
  /// What modifiers put in the environment of the scene's content.
  var environment: [(inout EnvironmentValues) -> Void] = []
}

/// A scene with a modifier applied: visiting it visits the content with
/// the modifier's settings.
@MainActor
public struct _SceneModifierScene<Content: Scene>: Scene {
  let content: Content
  let modify: (inout _SceneConfig) -> Void
  let commands: ((inout _ResolvedCommands) -> Void)?
  /// What the modifier does each time the scene is evaluated.
  var visited: ((_ViewInputs) -> Void)? = nil
  public typealias Body = Never
  public var body: Never { return fatalError("no body") }
}
extension _SceneModifierScene: _PrimitiveScene {
  func _visit(_ host: _AppHost, path: String) {
    let path = path + "/m"
    visited?(host.sceneInputs(path))
    if let commands = commands, !host.config.commandsRemoved {
      _commandInputs = host.sceneInputs(path)
      commands(&host.commands)
      _commandInputs = nil
    }
    host.withConfig(modify) { host.visit(content, path: path) }
  }
}

extension Scene {
  func _modified(_ modify: @escaping (inout _SceneConfig) -> Void) -> _SceneModifierScene<Self> {
    return _SceneModifierScene(content: self, modify: modify, commands: nil)
  }
  public func commands<C: Commands>(@CommandsBuilder content: () -> C) -> some Scene {
    let c = content()
    return _SceneModifierScene(content: self, modify: { _ in }, commands: { c._resolve(into: &$0) })
  }
  public func commandsRemoved() -> some Scene { return _modified { $0.commandsRemoved = true } }
  public func commandsReplaced<C: Commands>(@CommandsBuilder content: () -> C) -> some Scene {
    let c = content()
    return _SceneModifierScene(content: _modified { $0.commandsRemoved = true }, modify: { _ in }, commands: { c._resolve(into: &$0) })
  }
  public func environment<V>(_ keyPath: WritableKeyPath<EnvironmentValues, V>, _ value: V) -> some Scene {
    return modifier(_EnvironmentKeyWritingModifier(keyPath: keyPath, value: value))
  }
  public func environmentObject<T: ObservableObject>(_ object: T) -> some Scene {
    return modifier(_EnvironmentKeyWritingModifier(keyPath: T.environmentStore, value: object))
  }
  public func modifier<T>(_ modifier: T) -> ModifiedContent<Self, T> { return ModifiedContent(content: self, modifier: modifier) }
  @available(macOS, deprecated: 14.0)
  @_disfavoredOverload
  public func onChange<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some Scene {
    return modifier(_ValueActionModifier(value: value, action: action))
  }
  public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (V, V) -> Void) -> some Scene {
    return _SceneModifierScene(content: self, modify: { _ in }, commands: nil,
                               visited: { _valueChanged(value, key: $0.base.path + "#change2", inputs: $0, initial: initial, action) })
  }
  public func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some Scene {
    return onChange(of: value, initial: initial) { _, _ in action() }
  }
  public func defaultSize(_ size: CGSize) -> some Scene { return _modified { $0.defaultSize = size } }
  public func defaultSize(width: CGFloat, height: CGFloat) -> some Scene {
    return _modified { $0.defaultSize = CGSize(width: width, height: height) }
  }
  public func defaultPosition(_ position: UnitPoint) -> some Scene { return _modified { $0.defaultPosition = position } }
  public func windowResizability(_ resizability: WindowResizability) -> some Scene {
    return _modified { $0.resizability = resizability }
  }
  public func windowStyle<S: WindowStyle>(_ style: S) -> some Scene {
    let hidden = style is HiddenTitleBarWindowStyle
    return _modified { $0.hiddenTitleBar = hidden }
  }
  public func windowToolbarStyle<S: WindowToolbarStyle>(_ style: S) -> some Scene { return _modified { _ in } }
  public func defaultLaunchBehavior(_ behavior: SceneLaunchBehavior) -> some Scene {
    return _modified { $0.launchBehavior = behavior }
  }
  public func restorationBehavior(_ behavior: SceneRestorationBehavior) -> some Scene { return _modified { _ in } }
  public func handlesExternalEvents(matching conditions: Set<String>) -> some Scene {
    return _modified { $0.opensFor = conditions }
  }
  public func windowBackgroundDragBehavior(_ behavior: WindowInteractionBehavior) -> some Scene {
    return _modified { _ in }
  }
  public func windowManagerRole(_ role: WindowManagerRole) -> some Scene { return _modified { _ in } }
  public func keyboardShortcut(_ key: KeyEquivalent, modifiers: EventModifiers = .command) -> some Scene {
    return _modified { _ in }
  }
}

/// A modifier of scenes.
public protocol _SceneModifier {
  @MainActor @preconcurrency func _modifyScene(_ visit: _SceneVisit)
}
/// The scene a modifier is applied to, while it is visited.
@MainActor
public struct _SceneVisit {
  let host: _AppHost
  let inputs: _ViewInputs
}
extension ModifiedContent: Scene where Content: Scene, Modifier: _SceneModifier {
  public typealias Body = Never
  public var body: Never { fatalError("ModifiedContent has no body") }
}
extension ModifiedContent: _PrimitiveScene where Content: Scene, Modifier: _SceneModifier {
  func _visit(_ host: _AppHost, path: String) {
    let path = path + "/m"
    host.withConfig({ _ in }) {
      modifier._modifyScene(_SceneVisit(host: host, inputs: host.sceneInputs(path)))
      host.visit(content, path: path)
    }
  }
}
extension _EnvironmentKeyWritingModifier: _SceneModifier {
  public func _modifyScene(_ visit: _SceneVisit) {
    let keyPath = self.keyPath, value = self.value
    visit.host.config.environment.append { $0[keyPath: keyPath] = value }
  }
}
extension _ValueActionModifier: _SceneModifier {
  public func _modifyScene(_ visit: _SceneVisit) {
    let action = self.action
    _valueChanged(value, key: visit.inputs.base.path + "#change", inputs: visit.inputs, initial: false) { _, new in action(new) }
  }
}

public struct WindowResizability: Sendable, Equatable {
  let id: Int
  public static let automatic = WindowResizability(id: 0)
  public static let contentSize = WindowResizability(id: 1)
  public static let contentMinSize = WindowResizability(id: 2)
}
public struct SceneLaunchBehavior: Sendable, Equatable {
  let id: Int
  public static let automatic = SceneLaunchBehavior(id: 0)
  public static let presented = SceneLaunchBehavior(id: 1)
  public static let suppressed = SceneLaunchBehavior(id: 2)
}
public struct SceneRestorationBehavior: Sendable, Equatable {
  let id: Int
  public static let automatic = SceneRestorationBehavior(id: 0)
  public static let disabled = SceneRestorationBehavior(id: 1)
}
public struct WindowInteractionBehavior: Sendable, Equatable {
  let id: Int
  public static let automatic = WindowInteractionBehavior(id: 0)
  public static let enabled = WindowInteractionBehavior(id: 1)
  public static let disabled = WindowInteractionBehavior(id: 2)
}
public struct WindowManagerRole: Sendable, Equatable {
  let id: Int
  public static let automatic = WindowManagerRole(id: 0)
  public static let principal = WindowManagerRole(id: 1)
  public static let associated = WindowManagerRole(id: 2)
}
public struct WindowToolbarFullScreenVisibility: Sendable, Equatable {
  let id: Int
  public static let automatic = WindowToolbarFullScreenVisibility(id: 0)
  public static let visible = WindowToolbarFullScreenVisibility(id: 1)
  public static let onHover = WindowToolbarFullScreenVisibility(id: 2)
}

public protocol WindowStyle {}
public struct DefaultWindowStyle: WindowStyle { public init() {} }
public struct HiddenTitleBarWindowStyle: WindowStyle { public init() {} }
public struct TitleBarWindowStyle: WindowStyle { public init() {} }
public struct PlainWindowStyle: WindowStyle { public init() {} }
extension WindowStyle where Self == DefaultWindowStyle { public static var automatic: DefaultWindowStyle { return .init() } }
extension WindowStyle where Self == HiddenTitleBarWindowStyle {
  public static var hiddenTitleBar: HiddenTitleBarWindowStyle { return .init() }
}
extension WindowStyle where Self == TitleBarWindowStyle { public static var titleBar: TitleBarWindowStyle { return .init() } }
extension WindowStyle where Self == PlainWindowStyle { public static var plain: PlainWindowStyle { return .init() } }

public protocol WindowToolbarStyle {}
public struct DefaultWindowToolbarStyle: WindowToolbarStyle { public init() {} }
public struct ExpandedWindowToolbarStyle: WindowToolbarStyle { public init() {} }
public struct UnifiedWindowToolbarStyle: WindowToolbarStyle {
  let showsTitle: Bool
  public init() { showsTitle = true }
  public init(showsTitle: Bool) { self.showsTitle = showsTitle }
}
public struct UnifiedCompactWindowToolbarStyle: WindowToolbarStyle {
  public init() {}
  public init(showsTitle: Bool) {}
}
extension WindowToolbarStyle where Self == DefaultWindowToolbarStyle {
  public static var automatic: DefaultWindowToolbarStyle { return .init() }
}
extension WindowToolbarStyle where Self == ExpandedWindowToolbarStyle {
  public static var expanded: ExpandedWindowToolbarStyle { return .init() }
}
extension WindowToolbarStyle where Self == UnifiedWindowToolbarStyle {
  public static var unified: UnifiedWindowToolbarStyle { return .init() }
  public static func unified(showsTitle: Bool) -> UnifiedWindowToolbarStyle { return .init(showsTitle: showsTitle) }
}
extension WindowToolbarStyle where Self == UnifiedCompactWindowToolbarStyle {
  public static var unifiedCompact: UnifiedCompactWindowToolbarStyle { return .init() }
}

extension View {
  public func windowMinimizeBehavior(_ behavior: WindowInteractionBehavior) -> some View { return self }
  public func windowResizeBehavior(_ behavior: WindowInteractionBehavior) -> some View { return self }
  public func windowDismissBehavior(_ behavior: WindowInteractionBehavior) -> some View { return self }
  public func windowFullScreenBehavior(_ behavior: WindowInteractionBehavior) -> some View { return self }
  public func windowToolbarFullScreenVisibility(_ visibility: WindowToolbarFullScreenVisibility) -> some View {
    return self
  }
}

// MARK: - opening windows

@MainActor @preconcurrency
public struct OpenWindowAction: Sendable {
  public func callAsFunction(id: String) { _AppHost.shared.open(id: id) }
  public func callAsFunction<D: Decodable & Encodable & Hashable>(id: String, value: D) {
    _AppHost.shared.open(id: id, value: AnyHashable(value))
  }
  public func callAsFunction<D: Decodable & Encodable & Hashable>(value: D) { _AppHost.shared.open(value: value) }
}
@MainActor @preconcurrency
public struct DismissWindowAction: Sendable {
  public func callAsFunction() { NSApp.keyWindow?.performClose(nil) }
  public func callAsFunction(id: String) {
    for w in NSApp.windows where w.identifier?.rawValue == id { w.performClose(nil) }
  }
}
@MainActor @preconcurrency
public struct OpenSettingsAction: Sendable {
  public func callAsFunction() { _AppHost.shared.openSettings() }
}

struct _OpenWindowKey: EnvironmentKey { static let defaultValue = OpenWindowAction() }
struct _DismissWindowKey: EnvironmentKey { static let defaultValue = DismissWindowAction() }
struct _OpenSettingsKey: EnvironmentKey { static let defaultValue = OpenSettingsAction() }
extension EnvironmentValues {
  public var openWindow: OpenWindowAction { return self[_OpenWindowKey.self] }
  public var dismissWindow: DismissWindowAction { return self[_DismissWindowKey.self] }
  public var openSettings: OpenSettingsAction { return self[_OpenSettingsKey.self] }
}

/// A window group's content for a presented value.
public struct PresentedWindowContent<Data: Decodable & Encodable & Hashable, Content: View>: View {
  let content: (Binding<Data?>) -> Content
  public typealias Body = Never
  public var body: Never { fatalError("no body") }
  public static func _makeView(view: _GraphValue<PresentedWindowContent>, inputs: _ViewInputs) -> _ViewOutputs {
    let shown = inputs.environment._windowValue
    let binding = Binding<Data?>(get: { MainActor.assumeIsolated { shown?.value?.base as? Data } },
                                 set: { new in MainActor.assumeIsolated { shown?.value = new.map { AnyHashable($0) } } })
    return _ViewOutputs(_makeNode(view.value.content(binding), inputs: inputs.named("presented")))
  }
}

extension WindowGroup {
  private init<D, C>(id: String?, title: Text?, presenting: D.Type, content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: title, lazyContent: { PresentedWindowContent(content: content) })
    presents = D.self
  }
  private init<D, C>(id: String?, title: Text?, content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: title, presenting: D.self) { (shown: Binding<D?>) -> C in
      // Made once for a window opened without a value.
      if shown.wrappedValue == nil { shown.wrappedValue = defaultValue() }
      return content(Binding(get: { shown.wrappedValue ?? defaultValue() }, set: { shown.wrappedValue = $0 }))
    }
  }
  public init<D, C>(for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: nil, title: nil, presenting: D.self, content: content)
  }
  public init<D, C>(_ titleKey: LocalizedStringKey, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: nil, title: Text(titleKey), presenting: D.self, content: content)
  }
  public init<D, C>(_ title: Text, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: nil, title: title, presenting: D.self, content: content)
  }
  @_disfavoredOverload
  public init<S: StringProtocol, D, C>(_ title: S, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: nil, title: Text(verbatim: String(title)), presenting: D.self, content: content)
  }
  public init<D, C>(id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: nil, presenting: D.self, content: content)
  }
  public init<D, C>(_ titleKey: LocalizedStringKey, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: Text(titleKey), presenting: D.self, content: content)
  }
  public init<D, C>(_ title: Text, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: title, presenting: D.self, content: content)
  }
  @_disfavoredOverload
  public init<S: StringProtocol, D, C>(_ title: S, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D?>) -> C)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: Text(verbatim: String(title)), presenting: D.self, content: content)
  }
  public init<D, C>(for type: D.Type, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: nil, title: nil, content: content, defaultValue: defaultValue)
  }
  public init<D, C>(_ titleKey: LocalizedStringKey, for type: D.Type, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: nil, title: Text(titleKey), content: content, defaultValue: defaultValue)
  }
  public init<D, C>(_ title: Text, for type: D.Type, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: nil, title: title, content: content, defaultValue: defaultValue)
  }
  @_disfavoredOverload
  public init<S: StringProtocol, D, C>(_ title: S, for type: D.Type, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: nil, title: Text(verbatim: String(title)), content: content, defaultValue: defaultValue)
  }
  public init<D, C>(id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: nil, content: content, defaultValue: defaultValue)
  }
  public init<D, C>(_ titleKey: LocalizedStringKey, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: Text(titleKey), content: content, defaultValue: defaultValue)
  }
  public init<D, C>(_ title: Text, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: title, content: content, defaultValue: defaultValue)
  }
  @_disfavoredOverload
  public init<S: StringProtocol, D, C>(_ title: S, id: String, for type: D.Type, @ViewBuilder content: @escaping (Binding<D>) -> C, defaultValue: @escaping () -> D)
    where Content == PresentedWindowContent<D, C>, D: Decodable & Encodable & Hashable, C: View {
    self.init(id: id, title: Text(verbatim: String(title)), content: content, defaultValue: defaultValue)
  }
}

extension Window {
  public init(_ titleKey: LocalizedStringKey, id: String, @ViewBuilder content: () -> Content) {
    self.init(Text(titleKey)._string, id: id, content: content)
  }
  public init(_ title: Text, id: String, @ViewBuilder content: () -> Content) {
    self.init(title._string, id: id, content: content)
  }
}

// MARK: - the main menu

/// Sends a menu item's action to a Swift closure.
final class _MenuActionTarget: NSObject {
  let action: () -> Void
  let enabled: Bool
  init(enabled: Bool = true, _ action: @escaping () -> Void) {
    self.action = action
    self.enabled = enabled
  }
  @objc(validateMenuItem:) func validateMenuItem(_ item: NSMenuItem) -> Bool { return enabled }
  /// Named apart from NSObject's perform(_:) (-performSelector:), which a
  /// #selector of perform(_:) would pick.
  @objc(performMenuAction:) func performMenuAction(_ sender: Any?) { action() }
}
@MainActor
private func _item(_ title: String, _ key: String = "", _ mods: NSEvent.ModifierFlags = .command, enabled: Bool = true,
                   _ action: @escaping () -> Void) -> NSMenuItem {
  let t = _MenuActionTarget(enabled: enabled, action)
  let item = NSMenuItem(title: title, action: #selector(_MenuActionTarget.performMenuAction(_:)), keyEquivalent: key)
  item.target = t
  item.representedObject = t   // (the item keeps it; a target is not kept)
  item.keyEquivalentModifierMask = mods
  return item
}

@MainActor
private func _selectorItem(_ title: String, _ action: Selector, _ key: String = "",
                           _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
  let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
  item.keyEquivalentModifierMask = mods
  return item
}

@MainActor
func _menuItem(_ e: _MenuItemEntry) -> NSMenuItem {
  if e.isSeparator { return NSMenuItem.separator() }
  var key = ""
  var mods: NSEvent.ModifierFlags = .command
  if let s = e.shortcut {
    key = String(s.key.character)
    mods = []
    if s.modifiers.contains(.command) { mods.insert(.command) }
    if s.modifiers.contains(.shift) { mods.insert(.shift) }
    if s.modifiers.contains(.option) { mods.insert(.option) }
    if s.modifiers.contains(.control) { mods.insert(.control) }
  }
  let action = e.action ?? {}
  let item = _item(e.title, key, mods, enabled: e.enabled) { MainActor.assumeIsolated { action() } }
  if e.on { item.state = 1 }
  if let name = e.systemImage { item.image = NSImage(systemSymbolName: name, accessibilityDescription: nil) }
  if let children = e.children {
    let sub = NSMenu(title: e.title)
    for c in children { sub.addItem(_menuItem(c)) }
    item.submenu = sub
  }
  return item
}

/// The standard menus, with the app's command groups placed in them.
@MainActor
func _installMainMenu(_ commands: _ResolvedCommands) {
  let app = NSApplication.shared
  let host = _AppHost.shared
  let name = host.appName
  // What the scenes themselves add: a new window of each group, and the
  // single windows by name.
  let groups = host.scenes.filter { $0.kind == .group && !$0.config.commandsRemoved }
  func newWindow(_ title: String, _ key: String, _ e: _SceneEntry) -> NSMenuItem {
    let place = e.key
    return _item(title, key) {
      MainActor.assumeIsolated {
        let host = _AppHost.shared
        if let e = host.scenes.first(where: { $0.key == place }) { host.open(e, value: nil) }
      }
    }
  }
  var new: [NSMenuItem] = []
  if groups.count == 1 {
    new = [newWindow(groups[0].title.map { "New \($0) Window" } ?? "New Window", "n", groups[0])]
  } else if groups.count > 1 {
    let item = NSMenuItem(title: "New", action: nil, keyEquivalent: "")
    let sub = NSMenu(title: "New")
    for (i, e) in groups.enumerated() { sub.addItem(newWindow("\(e.title ?? name) Window", i == 0 ? "n" : "", e)) }
    item.submenu = sub
    new = [item]
  }
  let singles = host.scenes.filter { $0.kind == .window && !$0.config.commandsRemoved }.map { newWindow($0.title ?? name, "", $0) }
  let hasSettings = host.scenes.contains { $0.kind == .settings }
  struct Group { var placement: String; var items: [NSMenuItem] }
  // Each menu is a list of placement groups.
  var menus: [(title: String, groups: [Group])] = [
    (name, [Group(placement: "appInfo", items: [_selectorItem("About \(name)",
                                                              #selector(NSApplication.orderFrontStandardAboutPanel(_:)))]),
            Group(placement: "appSettings", items: !hasSettings ? [] :
                    [_item("Settings…", ",") { MainActor.assumeIsolated { _AppHost.shared.openSettings() } }]),
            Group(placement: "systemServices", items: []),
            Group(placement: "appVisibility", items: [_selectorItem("Hide \(name)", #selector(NSApplication.hide(_:)), "h")]),
            Group(placement: "appTermination", items: [_selectorItem("Quit \(name)", #selector(NSApplication.terminate(_:)), "q")])]),
    ("File", [Group(placement: "newItem", items: new), Group(placement: "saveItem", items: []),
              Group(placement: "importExport", items: []), Group(placement: "printItem", items: [])]),
    // The standard editing items go to the first responder (each counts
    // only when something along the responder chain takes its action).
    ("Edit", [Group(placement: "undoRedo", items: [_selectorItem("Undo", NSSelectorFromString("undo:"), "z"),
                                                   _selectorItem("Redo", NSSelectorFromString("redo:"), "Z")]),
              Group(placement: "pasteboard", items: [_selectorItem("Cut", NSSelectorFromString("cut:"), "x"),
                                                     _selectorItem("Copy", NSSelectorFromString("copy:"), "c"),
                                                     _selectorItem("Paste", NSSelectorFromString("paste:"), "v"),
                                                     _selectorItem("Paste and Match Style", NSSelectorFromString("pasteAsPlainText:"), "V", [.command, .option]),
                                                     _selectorItem("Delete", NSSelectorFromString("delete:")),
                                                     _selectorItem("Select All", NSSelectorFromString("selectAll:"), "a")]),
              Group(placement: "textEditing", items: []), Group(placement: "textFormatting", items: [])]),
    ("View", [Group(placement: "toolbar", items: []), Group(placement: "sidebar", items: [])]),
    ("Window", [Group(placement: "windowSize", items: [_selectorItem("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
                                                       _selectorItem("Zoom", #selector(NSWindow.performZoom(_:)))]),
                Group(placement: "windowList", items: []), Group(placement: "singleWindowList", items: singles),
                Group(placement: "windowArrangement", items: [])]),
    ("Help", [Group(placement: "help", items: [])]),
  ]
  var extra: [(String, [NSMenuItem])] = []
  for g in commands.groups {
    let items = g.items.map(_menuItem)
    if case .menu(let title) = g.position {
      extra.append((title, items))
      continue
    }
    guard let placement = g.placement?.name else { continue }
    for m in menus.indices {
      guard let gi = menus[m].groups.firstIndex(where: { $0.placement == placement }) else { continue }
      switch g.position {
      case .replacing: menus[m].groups[gi].items = items
      case .before: menus[m].groups[gi].items.insert(contentsOf: items, at: 0)
      default: menus[m].groups[gi].items.append(contentsOf: items)
      }
    }
  }
  let main = NSMenu(title: "Main Menu")
  func add(_ title: String, _ groups: [[NSMenuItem]]) {
    let menu = NSMenu(title: title)
    var first = true
    for items in groups where !items.isEmpty {
      if !first { menu.addItem(NSMenuItem.separator()) }
      first = false
      for i in items { menu.addItem(i) }
    }
    let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    top.submenu = menu
    main.addItem(top)
  }
  for (i, m) in menus.enumerated() {
    if m.title == "Window" { for (t, items) in extra { add(t, [items]) } }
    add(m.title, m.groups.map { $0.items })
    _ = i
  }
  app.mainMenu = main
}
