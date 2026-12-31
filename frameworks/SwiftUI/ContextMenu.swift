// Context menus and help tags.

import CoreGraphics

@frozen
public struct _ContextMenuModifier<Items: View>: ViewModifier {
  @usableFromInline let items: Items
  @inlinable init(items: Items) { self.items = items }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let items = modifier.value.items
    let node = _ContextMenuNode(content: body(_Graph(), inputs).node, environment: inputs.environment,
                                entries: { _menuItems(items) })
    return _ViewOutputs(node)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// A view with a context menu; its entries are made when it is shown.
internal final class _ContextMenuNode: _ViewNode {
  let entries: () -> [_MenuItemEntry]
  init(content: _ViewNode, environment: EnvironmentValues, entries: @escaping () -> [_MenuItemEntry]) {
    self.entries = entries
    super.init(environment: environment, children: [content])
  }
}

/// The context menu of the innermost view at `point` that has one.
internal func _contextMenuEntries(_ node: _ViewNode, at point: CGPoint) -> (() -> [_MenuItemEntry])? {
  guard node.frame._contains(point) else { return nil }
  for c in node.children.reversed() {
    if let e = _contextMenuEntries(c, at: point) { return e }
  }
  if let list = (node as? _ScrollNode)?.list ?? node as? _ListNode { return list.menuEntries(at: point) }
  return (node as? _ContextMenuNode)?.entries
}

/// Calls an entry's action when its menu item is chosen. Each item keeps
/// its target (as its represented object): a context menu lives only as
/// long as it is shown.
internal final class _ContextMenuTarget: NSObject {
  let action: () -> Void
  init(_ action: @escaping () -> Void) { self.action = action }
  @objc(performContextMenuAction:) func perform(_ sender: Any?) { action() }
}

@MainActor
internal func _bn_contextMenu(_ entries: [_MenuItemEntry]) -> NSMenu {
  let menu = NSMenu(title: "")
  for e in entries {
    if e.isSeparator {
      menu.addItem(NSMenuItem.separator())
      continue
    }
    var key = ""
    var mods: NSEvent.ModifierFlags = []
    if let s = e.shortcut {
      key = String(s.key.character)
      if s.modifiers.contains(.command) { mods.insert(.command) }
      if s.modifiers.contains(.shift) { mods.insert(.shift) }
      if s.modifiers.contains(.option) { mods.insert(.option) }
      if s.modifiers.contains(.control) { mods.insert(.control) }
    }
    let item = NSMenuItem(title: e.title, action: nil, keyEquivalent: key)
    item.keyEquivalentModifierMask = mods
    if let children = e.children {
      item.submenu = _bn_contextMenu(children)
    } else if let action = e.action {
      let target = _ContextMenuTarget { MainActor.assumeIsolated { action() } }
      item.target = target
      item.action = #selector(_ContextMenuTarget.perform(_:))
      item.representedObject = target
    }
    menu.addItem(item)
  }
  return menu
}

// MARK: - help (tool tips)

public struct _HelpModifier: ViewModifier {
  let text: String
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _ViewOutputs(_HelpNode(content: body(_Graph(), inputs).node, environment: inputs.environment,
                                  text: modifier.value.text))
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

internal final class _HelpNode: _ViewNode {
  let text: String
  init(content: _ViewNode, environment: EnvironmentValues, text: String) {
    self.text = text
    super.init(environment: environment, children: [content])
  }
}

/// The tool tip of the innermost view at `point` that has one.
internal func _helpText(_ node: _ViewNode, at point: CGPoint) -> String? {
  guard node.frame._contains(point) else { return nil }
  for c in node.children.reversed() {
    if let t = _helpText(c, at: point) { return t }
  }
  return (node as? _HelpNode)?.text
}
