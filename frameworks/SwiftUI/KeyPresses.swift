// Key presses: onKeyPress and the KeyPress it is given.

import AppKit
import CoreGraphics

public struct KeyPress: Sendable {
  public enum Result: Sendable { case handled, ignored }
  public struct Phases: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let down = Phases(rawValue: 1)
    public static let `repeat` = Phases(rawValue: 2)
    public static let up = Phases(rawValue: 4)
    public static let all: Phases = [.down, .repeat, .up]
  }
  public let phase: Phases
  public let key: KeyEquivalent
  public let characters: String
  public let modifiers: EventModifiers

  init(_ event: NSEvent) {
    phase = event.type == .keyUp ? .up : event.isARepeat ? .repeat : .down
    characters = event.characters ?? ""
    modifiers = EventModifiers(event.modifierFlags)
    // The key is what it types without modifiers other than Shift.
    let typed = event.charactersIgnoringModifiers ?? ""
    switch event.keyCode {
    case 36, 76: key = .return
    case 48: key = .tab
    case 51: key = .delete
    case 53: key = .escape
    default: key = KeyEquivalent(typed.first ?? characters.first ?? "\0")
    }
  }
}
extension KeyPress: CustomDebugStringConvertible {
  public var debugDescription: String { return "KeyPress(phase: \(phase), key: \(key), characters: \(characters), modifiers: \(modifiers))" }
}
extension EventModifiers {
  init(_ flags: NSEvent.ModifierFlags) {
    self = []
    for (f, m) in [(NSEvent.ModifierFlags.capsLock, EventModifiers.capsLock), (.shift, .shift), (.control, .control),
                   (.option, .option), (.command, .command), (.numericPad, .numericPad)] where flags.contains(f) { insert(m) }
  }
}

private struct _KeyPressModifier: ViewModifier {
  let phases: KeyPress.Phases
  /// nil for every key.
  let wants: ((KeyPress) -> Bool)?
  let action: (KeyPress) -> KeyPress.Result
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let node = _KeyPressNode(environment: inputs.environment, children: [body(_Graph(), inputs).node])
    node.handle = { press in
      m.phases.contains(press.phase) && m.wants?(press) != false && MainActor.assumeIsolated { m.action(press) } == .handled
    }
    return _ViewOutputs(node)
  }
}
internal final class _KeyPressNode: _ViewNode {
  var handle: (KeyPress) -> Bool = { _ in false }
  /// The innermost view asked first. While a text field has the focus, only
  /// the views around it are asked.
  override func keyPress(_ press: KeyPress, focused: _TextFieldState?) -> Bool {
    if super.keyPress(press, focused: focused) { return true }
    if let f = focused, !_holds(self, f) { return false }
    return environment.isEnabled && handle(press)
  }
  private func _holds(_ node: _ViewNode, _ field: _TextFieldState) -> Bool {
    if let t = node as? _TextFieldNode, t.state === field { return true }
    return node.children.contains { _holds($0, field) }
  }
}

extension View {
  public func onKeyPress(_ key: KeyEquivalent, action: @escaping () -> KeyPress.Result) -> some View {
    return modifier(_KeyPressModifier(phases: [.down, .repeat], wants: { $0.key == key }, action: { _ in action() }))
  }
  public func onKeyPress(_ key: KeyEquivalent, phases: KeyPress.Phases, action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
    return modifier(_KeyPressModifier(phases: phases, wants: { $0.key == key }, action: action))
  }
  public func onKeyPress(keys: Set<KeyEquivalent>, phases: KeyPress.Phases = [.down, .repeat],
                         action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
    return modifier(_KeyPressModifier(phases: phases, wants: { keys.contains($0.key) }, action: action))
  }
  public func onKeyPress(characters: CharacterSet, phases: KeyPress.Phases = [.down, .repeat],
                         action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
    return modifier(_KeyPressModifier(phases: phases, wants: { p in
      !p.characters.isEmpty && p.characters.unicodeScalars.allSatisfy { characters.contains($0) }
    }, action: action))
  }
  public func onKeyPress(phases: KeyPress.Phases = [.down, .repeat], action: @escaping (KeyPress) -> KeyPress.Result) -> some View {
    return modifier(_KeyPressModifier(phases: phases, wants: nil, action: action))
  }
}
