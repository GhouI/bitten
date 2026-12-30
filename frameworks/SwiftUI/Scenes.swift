// Scenes: windows, window groups and the settings window.

/// Scenes the host knows how to open. The public scene types conform.
@MainActor protocol _PrimitiveScene {
  func _makeWindows(_ host: _AppHost)
}

public struct WindowGroup<Content: View>: Scene {
  let title: String?
  let id: String?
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
  func _makeWindows(_ host: _AppHost) { host.openWindow(title: title ?? host.appName, id: id, content: content) }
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
  /// A single window, opened on request (`openWindow(id:)`), not at launch.
  func _makeWindows(_ host: _AppHost) { host.registerWindow(id: id, title: title, content: content) }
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
  func _makeWindows(_ host: _AppHost) { host.registerWindow(id: "settings", title: "Settings", content: content) }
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
  public func menuBarExtraStyle<S: MenuBarExtraStyle>(_ style: S) -> some Scene { return self }
}

private final class _MenuBarExtraController: NSObject {
  let item: NSStatusItem
  let open: () -> Void
  init(title: String, systemImage: String?, open: @escaping () -> Void) {
    self.item = NSStatusBar.system.statusItem(withLength: -1.0)
    self.open = open
    super.init()
    if let btn = item.button {
      if let sym = systemImage {
        btn.image = NSImage(systemSymbolName: sym, accessibilityDescription: title)
      }
      if !title.isEmpty && systemImage == nil {
        btn.title = title
      }
      btn.target = self
      btn.action = #selector(toggle(_:))
    }
  }
  @objc func toggle(_ sender: Any?) { open() }
}
private var _menuBarExtraControllers: [_MenuBarExtraController] = []

extension MenuBarExtra: _PrimitiveScene {
  func _makeWindows(_ host: _AppHost) {
    let winTitle = title.isEmpty ? host.appName : title
    let contentBuilder = content
    let ctrl = _MenuBarExtraController(title: winTitle, systemImage: systemImage) {
      host.openWindow(title: winTitle, id: nil, content: contentBuilder)
    }
    _menuBarExtraControllers.append(ctrl)
  }
}

extension _TupleScene: _PrimitiveScene {
  func _makeWindows(_ host: _AppHost) {
    _forEachTupleElement(value) { element in
      if let scene = element as? any Scene { host.visit(scene) }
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
