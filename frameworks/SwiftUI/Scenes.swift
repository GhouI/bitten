// Scenes: windows, window groups and the settings window.

/// Scenes the host knows how to open. The public scene types conform.
@MainActor protocol _PrimitiveScene {
  func _visit(_ host: _AppHost, path: String)
}

public struct WindowGroup<Content: View>: Scene {
  let title: String?
  let id: String?
  /// The type of value its windows present.
  var presents: Any.Type?
  let content: () -> Content
  public init(@ViewBuilder content: @escaping () -> Content) {
    title = nil
    id = nil
    self.content = content
  }
  public init(id: String, @ViewBuilder content: @escaping () -> Content) {
    title = nil
    self.id = id
    self.content = content
  }
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: @escaping () -> Content) {
    self.title = String(title)
    id = nil
    self.content = content
  }
  public init<S: StringProtocol>(_ title: S, id: String, @ViewBuilder content: @escaping () -> Content) {
    self.title = String(title)
    self.id = id
    self.content = content
  }
  /// What inlinable initializers call.
  @usableFromInline
  internal init(id: String?, title: Text?, lazyContent: @escaping () -> Content) {
    self.title = title?._string
    self.id = id
    content = lazyContent
  }
  /// The form whose content was made once, for every window alike.
  @_silgen_name("$s7SwiftUI11WindowGroupV7contentACyxGxyXE_tcfC")
  public init(@ViewBuilder _made content: () -> Content) {
    let made = content()
    self.init(id: nil, title: nil, lazyContent: { made })
  }
  @_silgen_name("$s7SwiftUI11WindowGroupV2id7contentACyxGSS_xyXEtcfC")
  public init(id: String, @ViewBuilder _made content: () -> Content) {
    let made = content()
    self.init(id: id, title: nil, lazyContent: { made })
  }
  public init(_ title: Text, @ViewBuilder content: @escaping () -> Content) {
    self.init(id: nil, title: title, lazyContent: content)
  }
  public init(_ title: Text, id: String, @ViewBuilder content: @escaping () -> Content) {
    self.init(id: id, title: title, lazyContent: content)
  }
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
    self.init(id: nil, title: Text(titleKey), lazyContent: content)
  }
  public init(_ titleKey: LocalizedStringKey, id: String, @ViewBuilder content: @escaping () -> Content) {
    self.init(id: id, title: Text(titleKey), lazyContent: content)
  }
  public typealias Body = Never
  public var body: Never { fatalError("WindowGroup has no body") }
}
extension WindowGroup: _PrimitiveScene {
  func _visit(_ host: _AppHost, path: String) {
    host.scenes.append(_SceneEntry(.group, key: path, id: id, title: title, presents: presents, config: host.config, content: content))
  }
}

public struct Window<Content: View>: Scene {
  let title: String
  let id: String
  let content: () -> Content
  public init<S: StringProtocol>(_ title: S, id: String, @ViewBuilder content: () -> Content) {
    self.title = String(title)
    self.id = id
    let made = content()
    self.content = { made }
  }
  public typealias Body = Never
  public var body: Never { fatalError("Window has no body") }
}
extension Window: _PrimitiveScene {
  func _visit(_ host: _AppHost, path: String) {
    host.scenes.append(_SceneEntry(.window, key: path, id: id, title: title, config: host.config, content: content))
  }
}

public struct Settings<Content: View>: Scene {
  let content: () -> Content
  public init(@ViewBuilder content: () -> Content) {
    let made = content()
    self.content = { made }
  }
  public typealias Body = Never
  public var body: Never { fatalError("Settings has no body") }
}
extension Settings: _PrimitiveScene {
  func _visit(_ host: _AppHost, path: String) {
    var config = host.config
    if config.resizability == .automatic { config.resizability = .contentSize }
    host.scenes.append(_SceneEntry(.settings, key: path, title: "Settings", config: config, content: content))
  }
}

// MARK: - MenuBarExtra

public protocol MenuBarExtraStyle {}
public struct AutomaticMenuBarExtraStyle: MenuBarExtraStyle { public init() {} }
public struct MenuMenuBarExtraStyle: MenuBarExtraStyle { public init() {} }
public struct WindowMenuBarExtraStyle: MenuBarExtraStyle { public init() {} }

extension MenuBarExtraStyle where Self == AutomaticMenuBarExtraStyle {
  public static var automatic: AutomaticMenuBarExtraStyle { return AutomaticMenuBarExtraStyle() }
}
extension MenuBarExtraStyle where Self == MenuMenuBarExtraStyle {
  public static var menu: MenuMenuBarExtraStyle { return MenuMenuBarExtraStyle() }
}
extension MenuBarExtraStyle where Self == WindowMenuBarExtraStyle {
  public static var window: WindowMenuBarExtraStyle { return WindowMenuBarExtraStyle() }
}

public struct MenuBarExtra<Label: View, Content: View>: Scene {
  let title: String
  let systemImage: String?
  let isInserted: Binding<Bool>?
  let content: () -> Content
  let label: () -> Label

  public init(isInserted: Binding<Bool>, @ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.title = ""
    self.systemImage = nil
    self.isInserted = isInserted
    let made = content()
    self.content = { made }
    let madeLabel = label()
    self.label = { madeLabel }
  }
  public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
    self.title = ""
    self.systemImage = nil
    self.isInserted = nil
    let made = content()
    self.content = { made }
    let madeLabel = label()
    self.label = { madeLabel }
  }
  public typealias Body = Never
  public var body: Never { fatalError("MenuBarExtra has no body") }
}

extension MenuBarExtra where Label == Text {
  public init(_ titleKey: LocalizedStringKey, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
    self.title = titleKey.key
    self.systemImage = nil
    self.isInserted = isInserted
    let made = content()
    self.content = { made }
    self.label = { Text(titleKey) }
  }
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
    self.title = titleKey.key
    self.systemImage = nil
    self.isInserted = nil
    let made = content()
    self.content = { made }
    self.label = { Text(titleKey) }
  }
  public init<S: StringProtocol>(_ title: S, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
    let s = String(title)
    self.title = s
    self.systemImage = nil
    self.isInserted = isInserted
    let made = content()
    self.content = { made }
    self.label = { Text(s) }
  }
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
    let s = String(title)
    self.title = s
    self.systemImage = nil
    self.isInserted = nil
    let made = content()
    self.content = { made }
    self.label = { Text(s) }
  }
}

extension MenuBarExtra where Label == SwiftUI.Label<Text, Image> {
  public init(_ titleKey: LocalizedStringKey, systemImage: String, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
    self.title = titleKey.key
    self.systemImage = systemImage
    self.isInserted = isInserted
    let made = content()
    self.content = { made }
    self.label = { SwiftUI.Label(titleKey, systemImage: systemImage) }
  }
  public init(_ titleKey: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> Content) {
    self.title = titleKey.key
    self.systemImage = systemImage
    self.isInserted = nil
    let made = content()
    self.content = { made }
    self.label = { SwiftUI.Label(titleKey, systemImage: systemImage) }
  }
  public init<S: StringProtocol>(_ title: S, systemImage: String, isInserted: Binding<Bool>, @ViewBuilder content: () -> Content) {
    let s = String(title)
    self.title = s
    self.systemImage = systemImage
    self.isInserted = isInserted
    let made = content()
    self.content = { made }
    self.label = { SwiftUI.Label(s, systemImage: systemImage) }
  }
  public init<S: StringProtocol>(_ title: S, systemImage: String, @ViewBuilder content: () -> Content) {
    let s = String(title)
    self.title = s
    self.systemImage = systemImage
    self.isInserted = nil
    let made = content()
    self.content = { made }
    self.label = { SwiftUI.Label(s, systemImage: systemImage) }
  }
}

extension Scene {
  public func menuBarExtraStyle<S: MenuBarExtraStyle>(_ style: S) -> some Scene {
    let window = style is WindowMenuBarExtraStyle
    return _modified { $0.extraShowsWindow = window }
  }
}

/// What a menu bar extra shows: its label, and the items of its menu.
struct _MenuBarExtraContent {
  let title: String
  let systemImage: String?
  let isInserted: Binding<Bool>?
  let label: () -> NSView
  let items: () -> [_MenuItemEntry]
}
/// A label drawn in the status item's button, which takes the clicks.
private final class _MenuBarLabel<Content: View>: NSHostingView<Content> {
  required init(rootView: Content) { super.init(rootView: rootView) }
  override func hitTest(_ point: NSPoint) -> NSView? { return nil }
}

/// An extra's place in the menu bar.
@MainActor
final class _MenuBarExtraItem: NSObject, NSMenuDelegate {
  let item: NSStatusItem = NSStatusBar.system.statusItem(withLength: -1)!
  var entry: _SceneEntry
  private var window: NSWindow?
  var openContent: _HostingViewBase? { return window?.contentView as? _HostingViewBase }
  init(_ entry: _SceneEntry) {
    self.entry = entry
    super.init()
    if !entry.config.extraShowsWindow {
      let menu = NSMenu(title: "")
      menu.delegate = self
      item.menu = menu
    } else {
      item.button?.target = self
      item.button?.action = #selector(toggle(_:))
    }
    update(entry)
  }
  func update(_ entry: _SceneEntry) {
    self.entry = entry
    guard let extra = entry.extra, let button = item.button else { return }
    if let name = extra.systemImage {
      button.image = NSImage(systemSymbolName: name, accessibilityDescription: extra.title)
    } else if !extra.title.isEmpty {
      button.title = extra.title
    } else {
      let label = extra.label()
      let size = (label as? _HostingViewBase)?.fittingContentSize ?? CGSize(width: 16, height: 16)
      label.frame = NSMakeRect(6, (button.bounds.size.height - size.height) / 2, size.width, size.height)
      for old in button.subviews { old.removeFromSuperview() }
      button.addSubview(label)
      item.length = size.width + 12
    }
    if let host = window?.contentView { entry.update(host) }
  }
  func remove() {
    window?.close()
    NSStatusBar.system.remove(item)
  }
  /// The items are made as the menu opens, so they show the present state.
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    for e in entry.extra?.items() ?? [] { menu.addItem(_menuItem(e)) }
  }
  @objc func toggle(_ sender: Any?) {
    if let w = window, w.isVisible {
      w.close()
      return
    }
    let view = entry.make()
    let shown = _WindowValue(nil)
    var size = CGSize(width: 200, height: 100)
    if let host = view as? _HostingViewBase {
      entry.configure(host, phase: .active, value: shown)
      let f = host.fittingContentSize
      if f.width > 0, f.height > 0 { size = f }
    }
    let panel = NSPanel(contentRect: NSMakeRect(0, 0, size.width, size.height), styleMask: NSWindow.StyleMask(rawValue: 1 << 7),
                        backing: .buffered, defer: false)
    panel.contentView = view
    panel.level = .popUpMenuWindowLevel
    panel.hidesOnDeactivate = true
    if let button = item.button, let bar = button.window {
      let at = bar.convertRect(toScreen: button.convert(button.bounds, to: nil as NSView?))
      let right = (NSScreen.main?.visibleFrame.maxX ?? at.maxX) - size.width - 4
      panel.setFrameTopLeftPoint(NSPoint(x: min(at.minX, right), y: at.minY - 2))
    }
    window = panel
    panel.makeKeyAndOrderFront(nil)
  }
}

extension MenuBarExtra: _PrimitiveScene {
  func _visit(_ host: _AppHost, path: String) {
    let content = self.content, label = self.label
    let entry = _SceneEntry(.extra, key: path, title: title, config: host.config, content: content)
    let changes = host.config.environment
    entry.extra = _MenuBarExtraContent(title: title, systemImage: systemImage, isInserted: isInserted, label: { _MenuBarLabel(rootView: label()) },
                                       items: { _menuItems(content(), environment: changes) })
    host.scenes.append(entry)
  }
}

extension _TupleScene: _PrimitiveScene {
  func _visit(_ host: _AppHost, path: String) {
    var n = 0
    _forEachTupleElement(value) { element in
      if let scene = element as? any Scene { host.visit(scene, path: path + "/\(n)") }
      n += 1
    }
  }
}

/// Calls `body` with each element of the tuple `value` (or with `value`
/// itself when it is not a tuple), read through the tuple's metadata.
func _forEachTupleElement<T>(_ value: T, _ body: (Any) -> Void) {
  let md = unsafeBitCast(T.self as Any.Type, to: UnsafeRawPointer.self)
  // Tuple metadata: kind 0x301, number of elements, labels, then
  // {type, offset} per element.
  guard md.load(as: UInt.self) == 0x301 else {
    body(value)
    return
  }
  let n = md.load(fromByteOffset: 8, as: Int.self)
  withUnsafePointer(to: value) { p in
    let base = UnsafeRawPointer(p)
    for i in 0..<n {
      let entry = md + 24 + i * 16
      let type = entry.load(as: Any.Type.self)
      let offset = Int(entry.load(fromByteOffset: 8, as: UInt32.self))
      body(_load(type, from: base + offset))
    }
  }
}

/// Copies a value of a dynamically known type out of memory into an Any.
private func _load(_ type: Any.Type, from p: UnsafeRawPointer) -> Any {
  func open<E>(_: E.Type) -> Any { return p.assumingMemoryBound(to: E.self).pointee }
  return _openExistential(type, do: open)
}

// MARK: - the phase of a scene

public enum ScenePhase: Comparable, Hashable, Sendable {
  case background
  case inactive
  case active
}
struct _ScenePhaseKey: EnvironmentKey { static let defaultValue = ScenePhase.background }
struct _WindowValueKey: EnvironmentKey { static var defaultValue: _WindowValue? { return nil } }
extension EnvironmentValues {
  public var scenePhase: ScenePhase {
    get { return self[_ScenePhaseKey.self] }
    set { self[_ScenePhaseKey.self] = newValue }
  }
  var _windowValue: _WindowValue? {
    get { return self[_WindowValueKey.self] }
    set { self[_WindowValueKey.self] = newValue }
  }
}
