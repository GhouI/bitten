// Selecting text.

import CoreGraphics

public struct _TextSelectionModifier: ViewModifier {
  let enabled: Bool
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let content = body(_Graph(), inputs).node
    guard modifier.value.enabled else { return _ViewOutputs(content) }
    let node = _ControlNode(environment: inputs.environment, children: [content])
    let host = _WeakView(inputs.base.context.hostView)
    func textNode(at p: CGPoint, in n: _ViewNode) -> _TextNode? {
      guard n.frame._contains(p) else { return nil }
      if let t = n as? _TextNode { return t }
      for c in n.children.reversed() { if let t = textNode(at: p, in: c) { return t } }
      return nil
    }
    node.onDrag = { [unowned node] start, p, ended in
      guard let t = textNode(at: start, in: node) else { return }
      _TextSelection.node = t
      _TextSelection.anchor = t.index(at: start)
      _TextSelection.focus = t.index(at: p)
      host.requestRepaint()
    }
    node.onTap = { _ in
      if _TextSelection.node != nil {
        _TextSelection.clear()
        host.requestRepaint()
      }
    }
    return _ViewOutputs(node)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// A hosting view held weakly, to repaint when what it draws changed.
internal final class _WeakView {
  weak var view: NSView?
  init(_ v: NSView?) { view = v }
  func requestRepaint() {
    MainActor.assumeIsolated {
      if let h = view as? _HostingViewBase { h._bn_requestRepaint() } else { view?.needsDisplay = true }
    }
  }
}

/// The selected text, if any: one text view's characters between where a
/// drag began and where it is.
internal enum _TextSelection {
  nonisolated(unsafe) static weak var node: _TextNode?
  nonisolated(unsafe) static var anchor = 0, focus = 0
  static var range: Range<Int>? {
    guard node != nil, anchor != focus else { return nil }
    return min(anchor, focus)..<max(anchor, focus)
  }
  static var text: String? {
    guard let n = node, let r = range else { return nil }
    let chars = Array(n.string)
    return String(chars[max(0, r.lowerBound)..<min(chars.count, r.upperBound)])
  }
  static func clear() { node = nil; anchor = 0; focus = 0 }
}
