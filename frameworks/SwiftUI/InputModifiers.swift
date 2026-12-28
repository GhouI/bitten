// Key presses, commands, hovering and the pointer.

import CoreGraphics

public struct KeyPress: Sendable {
  public enum Result: Sendable { case handled, ignored }
  public enum Phases: Sendable { case down, `repeat`, up, all }
  public let key: KeyEquivalent
  public let characters: String
  public let modifiers: EventModifiers
}
public enum MoveCommandDirection: Hashable, Sendable { case up, down, left, right }

/// Keys the hosting view's focused tree did not use.
internal struct _KeyHandlerModifier: ViewModifier {
  var handle: (String, UInt16) -> Bool
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _ViewOutputs(_KeyNode(handle: modifier.value.handle, content: body(_Graph(), inputs).node,
                                 environment: inputs.environment))
  }
}
internal final class _KeyNode: _ViewNode {
  let handle: (String, UInt16) -> Bool
  init(handle: @escaping (String, UInt16) -> Bool, content: _ViewNode, environment: EnvironmentValues) {
    self.handle = handle
    super.init(environment: environment, children: [content])
  }
  override func key(_ characters: String, keyCode: UInt16) -> Bool {
    if super.key(characters, keyCode: keyCode) { return true }
    return handle(characters, keyCode)
  }
}

extension View {
  public func onKeyPress(_ key: KeyEquivalent, action: @escaping () -> KeyPress.Result) -> some View {
    let want = key.character
    return modifier(_KeyHandlerModifier { chars, code in
      let c: Character? = code == 36 ? "\r" : code == 53 ? "\u{1B}" : chars.first
      return c == want && action() == .handled
    })
  }
  public func onExitCommand(perform action: (() -> Void)?) -> some View {
    return modifier(_KeyHandlerModifier { _, code in
      guard code == 53, let a = action else { return false }
      a()
      return true
    })
  }
  public func onMoveCommand(perform action: ((MoveCommandDirection) -> Void)?) -> some View {
    return modifier(_KeyHandlerModifier { _, code in
      let dir: MoveCommandDirection? = code == 126 ? .up : code == 125 ? .down : code == 123 ? .left : code == 124 ? .right : nil
      guard let d = dir, let a = action else { return false }
      a(d)
      return true
    })
  }
  public func modifierKeyAlternate<V: View>(_ modifiers: EventModifiers, @ViewBuilder _ alternate: () -> V) -> some View {
    return self
  }
  /// The text shows as a tool tip when the pointer rests on the view.
  public func help(_ textKey: LocalizedStringKey) -> some View { return modifier(_HelpModifier(text: Text(textKey)._string)) }
  public func help<S: StringProtocol>(_ text: S) -> some View { return modifier(_HelpModifier(text: String(text))) }
  public func help(_ text: Text) -> some View { return modifier(_HelpModifier(text: text._string)) }
}

// MARK: - hover and pointer

public enum HoverPhase: Equatable, Sendable {
  case active(CGPoint)
  case ended
}
public struct PointerStyle: Sendable {
  let id: Int
  public static let `default` = PointerStyle(id: 0)
  public static let link = PointerStyle(id: 1)
  public static let horizontalText = PointerStyle(id: 2)
  public static let grabIdle = PointerStyle(id: 3)
  public static let grabActive = PointerStyle(id: 4)
  public static var columnResize: PointerStyle { return PointerStyle(id: 6) }
  public static var rowResize: PointerStyle { return PointerStyle(id: 7) }
  public static func frameResize(position: FrameResizePosition, directions: FrameResizeDirection.Set = .all) -> PointerStyle {
    return PointerStyle(id: 5)
  }
}
public enum FrameResizePosition: Int8, Sendable { case top, leading, bottom, trailing, topLeading, topTrailing, bottomLeading, bottomTrailing }
public enum FrameResizeDirection: Int8, Sendable {
  case inward, outward
  public struct Set: OptionSet, Sendable {
    public let rawValue: Int8
    public init(rawValue: Int8) { self.rawValue = rawValue }
    public static let inward = Set(rawValue: 1)
    public static let outward = Set(rawValue: 2)
    public static let all: Set = [.inward, .outward]
  }
}
/// A region that reports the pointer entering, moving in and leaving it
/// (its frame; the hosting view tracks the mouse).
internal final class _HoverNode: _ViewNode {
  var entered: ((Bool) -> Void)?
  var moved: ((HoverPhase) -> Void)?
  override func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode, CGPoint)]) {
    if frame._contains(point) { into.append((path, self, point)) }
    super.collectHover(point, path: path, into: &into)
  }
  /// The pointer is over the region (at `point`, host coordinates) or, nil, left it.
  func hover(_ point: CGPoint?, entering: Bool) {
    MainActor.assumeIsolated {
      if entering || point == nil { entered?(point != nil) }
      if let p = point {
        moved?(.active(CGPoint(x: p.x - frame._minX, y: p.y - frame._minY)))
      } else {
        moved?(.ended)
      }
    }
  }
}
internal struct _ContinuousHoverModifier: ViewModifier {
  var action: (HoverPhase) -> Void
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let node = _HoverNode(environment: inputs.environment, children: [body(_Graph(), inputs).node])
    node.moved = modifier.value.action
    return _ViewOutputs(node)
  }
}
extension View {
  public func onHover(perform action: @escaping (Bool) -> Void) -> some View {
    return modifier(_HoverRegionModifier(action))
  }
  public func onContinuousHover<C: CoordinateSpaceProtocol>(coordinateSpace: C,
                                                            perform action: @escaping (HoverPhase) -> Void) -> some View {
    return modifier(_ContinuousHoverModifier(action: action))
  }
  public func onContinuousHover(coordinateSpace: CoordinateSpace = .local, perform action: @escaping (HoverPhase) -> Void) -> some View {
    return modifier(_ContinuousHoverModifier(action: action))
  }
  public func pointerStyle(_ style: PointerStyle?) -> some View { return self }
}
public enum CoordinateSpace: Hashable, Sendable {
  case global, local
  case named(AnyHashable)
}
