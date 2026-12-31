// TextField, its styles and what submitting does.

import CoreGraphics

public struct TextField<Label: View>: View {
  let text: Binding<String>
  let label: Label
  let prompt: String
  let editing: (Bool) -> Void
  /// The old initializers' `onCommit`: Return in the field, before
  /// `onSubmit`'s action.
  let commit: (() -> Void)?
  public typealias Body = Never
  public var body: Never { return fatalError("TextField has no body") }
  nonisolated public static func _makeView(view: _GraphValue<TextField>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let focus = inputs.environment._focus
    let state = inputs.base.context.store(inputs.base.path + "#field") { _TextFieldState() }
    let node = _TextFieldNode(text: v.text, prompt: v.prompt, font: inputs.environment.font ?? .body,
                              focus: focus, state: state, environment: inputs.environment)
    let submit = inputs.environment._onSubmit
    if let commit = MainActor.assumeIsolated({ _UncheckedSendable(v.commit) }).value {
      node.onSubmit = {
        commit()
        submit?()
      }
    } else {
      node.onSubmit = submit
    }
    return _ViewOutputs(node)
  }
}
extension TextField where Label == Text {
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>) {
    self.text = text
    label = Text(titleKey)
    prompt = Text(titleKey)._string
    editing = { _ in }
    commit = nil
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>) {
    self.text = text
    label = Text(title)
    prompt = String(title)
    editing = { _ in }
    commit = nil
  }
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, onEditingChanged: @escaping (Bool) -> Void,
              onCommit: @escaping () -> Void = {}) {
    self.text = text
    label = Text(titleKey)
    prompt = Text(titleKey)._string
    editing = onEditingChanged
    commit = onCommit
  }
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?) {
    self.text = text
    label = Text(titleKey)
    self.prompt = prompt?._string ?? Text(titleKey)._string
    editing = { _ in }
    commit = nil
  }
}

/// A value handed out of a main-actor section (views are built on the
/// main thread).
internal struct _UncheckedSendable<T>: @unchecked Sendable {
  let value: T
  init(_ v: T) { value = v }
}

/// Typing goes to the text field that has keyboard focus.
/// A text field's editing state, kept by the render context under the
/// field's path, so the insertion point and selection outlive the rebuild
/// each keystroke causes. Offsets count characters.
final class _TextFieldState: _PrunableState {
  var caret = 0
  /// The other end of the selection, when there is one.
  var anchor: Int?
  /// How far the text is scrolled left to keep the insertion point shown.
  var scroll: CGFloat = 0
}

internal final class _TextFieldNode: _ControlNode {
  let text: Binding<String>
  let prompt: String
  let font: Font
  let focus: _FocusTarget?
  let state: _TextFieldState
  var onSubmit: (() -> Void)?
  /// A secure field shows a bullet for each character and copies nothing.
  var secure = false
  /// A text editor: several lines (Return starts a new one), as tall as
  /// it is offered.
  var multiline = false
  init(text: Binding<String>, prompt: String, font: Font, focus: _FocusTarget?, state: _TextFieldState,
       environment: EnvironmentValues) {
    self.text = text
    self.prompt = prompt
    self.font = font
    self.focus = focus
    self.state = state
    super.init(environment: environment)
    onTap = { [unowned self] p in
      let wasFocused = self.isFocused
      _KeyboardFocus.current = self
      _KeyboardFocus.field = self.state
      self.focus?.set(true)
      // A click puts the insertion point there (the end when focusing).
      let i = !wasFocused ? self.characters.count : self.multiline ? self.index(atPoint: p) : self.index(atX: p.x)
      self.state.caret = i
      self.state.anchor = nil
    }
  }
  var isFocused: Bool {
    return _KeyboardFocus.field === state || _KeyboardFocus.current === self || focus?.isFocused == true
  }
  var characters: [Character] { return Array(text.wrappedValue) }
  /// What the field shows: the characters, or a bullet for each.
  var shown: [Character] { return secure ? Array(repeating: "\u{2022}", count: text.wrappedValue.count) : characters }
  /// The selection as a range of character offsets (empty: the insertion point).
  var selection: Range<Int> {
    let n = characters.count
    let c = min(state.caret, n)
    guard let a = state.anchor.map({ min($0, n) }), a != c else { return c..<c }
    return min(a, c)..<max(a, c)
  }
  func width(of chars: ArraySlice<Character>) -> CGFloat { return _TextRenderer.width(String(chars), font: font) }
  /// The character offset nearest to `x` (in the node's coordinates).
  func index(atX x: CGFloat) -> Int {
    let chars = shown
    let local = x - (frame._minX + 6) + state.scroll
    var best = 0, bestD = CGFloat.infinity
    for i in 0...chars.count {
      let d = abs(width(of: chars[0..<i]) - local)
      if d < bestD { bestD = d; best = i }
    }
    return best
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    if multiline { return CGSize(width: proposal.width ?? 200, height: proposal.height ?? 100) }
    return CGSize(width: proposal.width ?? 160, height: _TextRenderer.metrics(font).lineHeight + 8)
  }
  /// The text's lines as ranges of character offsets.
  var lineRanges: [Range<Int>] {
    var out: [Range<Int>] = [], start = 0
    for (i, c) in characters.enumerated() where c == "\n" { out.append(start..<i); start = i + 1 }
    out.append(start..<characters.count)
    return out
  }
  /// The line holding a character offset, and the offset within it.
  func lineAndColumn(_ index: Int) -> (Int, Int) {
    let lines = lineRanges
    for (l, r) in lines.enumerated() where index <= r.upperBound { return (l, index - r.lowerBound) }
    return (lines.count - 1, lines[lines.count - 1].count)
  }
  /// The offset nearest a point (several lines).
  func index(atPoint p: CGPoint) -> Int {
    let lines = lineRanges, chars = characters
    let lineHeight = _TextRenderer.metrics(font).lineHeight
    let l = Swift.max(0, Swift.min(lines.count - 1, Int((p.y - frame._minY - 4) / lineHeight)))
    let r = lines[l]
    let local = p.x - (frame._minX + 6)
    var best = r.lowerBound, bestD = CGFloat.infinity
    for i in r.lowerBound...r.upperBound {
      let d = abs(width(of: chars[r.lowerBound..<i]) - local)
      if d < bestD { bestD = d; best = i }
    }
    return best
  }
  /// The offset a line up or down from the insertion point, near its column.
  func verticalMove(_ delta: Int) -> Int {
    let lines = lineRanges, chars = characters
    let (l, c) = lineAndColumn(Swift.min(state.caret, chars.count))
    let target = l + delta
    if target < 0 { return 0 }
    if target >= lines.count { return chars.count }
    let x = width(of: chars[lines[l].lowerBound..<(lines[l].lowerBound + c)])
    let r = lines[target]
    var best = r.lowerBound, bestD = CGFloat.infinity
    for i in r.lowerBound...r.upperBound {
      let d = abs(width(of: chars[r.lowerBound..<i]) - x)
      if d < bestD { bestD = d; best = i }
    }
    return best
  }
  func drawMultiline(_ context: CGContext) {
    let box = CGPathCreateWithRoundedRect(frame, 4, 4, nil)
    _Paint(r: 1, g: 1, b: 1, a: 1).fill(box, in: context)
    let focused = isFocused
    (focused ? Color.accentColor.resolve(in: environment).paint : _Paint(r: 0, g: 0, b: 0, a: 0.2))
      .stroke(box, in: context, width: 1)
    let chars = characters
    let lineHeight = _TextRenderer.metrics(font).lineHeight
    CGContextSaveGState(context)
    CGContextClipToRect(context, CGRect(_x: frame._minX + 2, y: frame._minY + 2, width: frame._width - 4, height: frame._height - 4))
    let paint = ForegroundStyle()._paint(in: environment)
    for (l, r) in lineRanges.enumerated() {
      _TextRenderer.draw(String(chars[r]), font: font, paint: paint,
                         at: CGPoint(x: frame._minX + 6, y: frame._minY + 4 + CGFloat(l) * lineHeight), lineHeight: lineHeight,
                         in: context)
    }
    if focused {
      let (l, c) = lineAndColumn(Swift.min(state.caret, chars.count))
      let start = lineRanges[l].lowerBound
      let x = frame._minX + 6 + width(of: chars[start..<(start + c)])
      _Paint(r: 0, g: 0, b: 0, a: 0.8).fill(CGPathCreateWithRect(CGRect(_x: x, y: frame._minY + 4 + CGFloat(l) * lineHeight, width: 1,
                                                                           height: lineHeight), nil), in: context)
    }
    CGContextRestoreGState(context)
  }
  override func draw(_ context: CGContext) {
    if multiline { return drawMultiline(context) }
    let box = CGPathCreateWithRoundedRect(frame, 4, 4, nil)
    _Paint(r: 1, g: 1, b: 1, a: 1).fill(box, in: context)
    let focused = isFocused
    (focused ? Color.accentColor.resolve(in: environment).paint : _Paint(r: 0, g: 0, b: 0, a: 0.2))
      .stroke(box, in: context, width: 1)
    let chars = shown
    let s = String(chars)
    let inner = frame._width - 12
    let lineHeight = _TextRenderer.metrics(font).lineHeight
    // Scrolled so the insertion point stays inside the field.
    if focused {
      let caretX = width(of: chars[0..<min(state.caret, chars.count)])
      if caretX - state.scroll > inner { state.scroll = caretX - inner }
      if caretX < state.scroll { state.scroll = caretX }
    } else {
      state.scroll = 0
    }
    let x0 = frame._minX + 6 - state.scroll
    CGContextSaveGState(context)
    CGContextClipToRect(context, CGRect(_x: frame._minX + 2, y: frame._minY, width: frame._width - 4, height: frame._height))
    let sel = selection
    if focused && !sel.isEmpty {
      let lo = width(of: chars[0..<sel.lowerBound]), hi = width(of: chars[0..<sel.upperBound])
      Color.accentColor.resolve(in: environment).paint.with(opacity: 0.3)
        .fill(CGPathCreateWithRect(CGRect(_x: x0 + lo, y: frame._minY + 4, width: hi - lo, height: frame._height - 8), nil),
              in: context)
    }
    let paint = s.isEmpty ? _Paint(r: 0, g: 0, b: 0, a: 0.35) : ForegroundStyle()._paint(in: environment)
    _TextRenderer.draw(s.isEmpty ? prompt : s, font: font, paint: paint,
                       at: CGPoint(x: s.isEmpty ? frame._minX + 6 : x0, y: frame._minY + 4), lineHeight: lineHeight, in: context)
    if focused && sel.isEmpty {
      let x = x0 + width(of: chars[0..<min(state.caret, chars.count)])
      _Paint(r: 0, g: 0, b: 0, a: 0.8).fill(CGPathCreateWithRect(CGRect(_x: x, y: frame._minY + 4, width: 1,
                                                                           height: frame._height - 8), nil), in: context)
    }
    CGContextRestoreGState(context)
  }

  // -- editing --

  /// Replaces the selection with `s`, leaving the insertion point after it.
  func replaceSelection(with s: String) {
    var chars = characters
    let sel = selection
    let new = Array(s)
    chars.replaceSubrange(sel, with: new)
    text.wrappedValue = String(chars)
    state.caret = sel.lowerBound + new.count
    state.anchor = nil
  }
  func selectedText() -> String { return secure ? "" : String(characters[selection]) }
  func selectAll() {
    state.anchor = 0
    state.caret = characters.count
  }
  /// Words: runs of letters and digits.
  func wordLeft(from i: Int) -> Int {
    let c = characters
    var i = i
    while i > 0 && !(c[i - 1].isLetter || c[i - 1].isNumber) { i -= 1 }
    while i > 0 && (c[i - 1].isLetter || c[i - 1].isNumber) { i -= 1 }
    return i
  }
  func wordRight(from i: Int) -> Int {
    let c = characters
    var i = i
    while i < c.count && !(c[i].isLetter || c[i].isNumber) { i += 1 }
    while i < c.count && (c[i].isLetter || c[i].isNumber) { i += 1 }
    return i
  }
  /// Moves the insertion point to `to`; with shift the selection grows from its anchor.
  func move(to target: Int, extending: Bool) {
    let n = characters.count
    let t = max(0, min(target, n))
    if extending {
      if state.anchor == nil { state.anchor = min(state.caret, n) }
    } else {
      state.anchor = nil
    }
    state.caret = t
  }
  override func key(_ characters: String, keyCode: UInt16) -> Bool {
    guard isFocused else { return false }
    let mods = _KeyboardFocus.modifiers
    let shift = mods.contains(.shift), cmd = mods.contains(.command), opt = mods.contains(.option)
    let n = self.characters.count
    state.caret = min(state.caret, n)
    let sel = selection
    switch keyCode {
    case 51: // delete
      if !sel.isEmpty { replaceSelection(with: "") } else if state.caret > 0 {
        let from = cmd ? 0 : opt ? wordLeft(from: state.caret) : state.caret - 1
        state.anchor = from
        replaceSelection(with: "")
      }
    case 117: // forward delete
      if !sel.isEmpty { replaceSelection(with: "") } else if state.caret < n {
        state.anchor = opt ? wordRight(from: state.caret) : state.caret + 1
        replaceSelection(with: "")
      }
    case 123: // left
      if !sel.isEmpty && !shift { move(to: sel.lowerBound, extending: false) } else {
        move(to: cmd ? 0 : opt ? wordLeft(from: state.caret) : state.caret - 1, extending: shift)
      }
    case 124: // right
      if !sel.isEmpty && !shift { move(to: sel.upperBound, extending: false) } else {
        move(to: cmd ? n : opt ? wordRight(from: state.caret) : state.caret + 1, extending: shift)
      }
    case 126 where multiline && !cmd: move(to: verticalMove(-1), extending: shift)   // up a line
    case 125 where multiline && !cmd: move(to: verticalMove(1), extending: shift)    // down a line
    case 126, 115: move(to: 0, extending: shift)   // up, home
    case 125, 119: move(to: n, extending: shift)   // down, end
    case 36, 76: if multiline { replaceSelection(with: "\n") } else { onSubmit?() }
    case 53:
      // Escape: the field gives up focus (its focus state too).
      _KeyboardFocus.current = nil
      _KeyboardFocus.field = nil
      focus?.set(false)
    case 48: return false // tab: not the field's
    default:
      if cmd {
        switch characters.lowercased() {
        case "a": selectAll()
        case "c": _TextFieldNode.copyToPasteboard(selectedText())
        case "x":
          _TextFieldNode.copyToPasteboard(selectedText())
          replaceSelection(with: "")
        case "v":
          if multiline, let s = NSPasteboard.general.string(forType: .string) { replaceSelection(with: s) }
          else if let s = _TextFieldNode.pasteboardString() { replaceSelection(with: s) }
        default: return false
        }
        return true
      }
      let printable = characters.unicodeScalars.filter { $0.value >= 32 && $0.value != 127 && ($0.value < 0xF700 || $0.value > 0xF8FF) }
      if printable.isEmpty { return true }
      replaceSelection(with: String(String.UnicodeScalarView(printable)))
    }
    return true
  }
  static func copyToPasteboard(_ s: String) {
    guard !s.isEmpty else { return }
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(s, forType: .string)
  }
  static func pasteboardString() -> String? {
    // a single line: line breaks become spaces, as in a text field
    return NSPasteboard.general.string(forType: .string)?
      .replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ")
  }
}

/// The click being handled.
enum _Click {
  nonisolated(unsafe) static var modifiers: NSEvent.ModifierFlags = []
  nonisolated(unsafe) static var count = 1
}
enum _KeyboardFocus {
  nonisolated(unsafe) static weak var current: _ViewNode?
  /// The focused text field's state (it survives the field's rebuilds).
  nonisolated(unsafe) static weak var field: _TextFieldState?
  /// The modifier keys of the key event being handled.
  nonisolated(unsafe) static var modifiers: NSEvent.ModifierFlags = []
}

public struct RoundedBorderTextFieldStyle: TextFieldStyle { public init() {} }
public struct PlainTextFieldStyle: TextFieldStyle { public init() {} }
public struct DefaultTextFieldStyle: TextFieldStyle { public init() {} }
public protocol TextFieldStyle {}
extension TextFieldStyle where Self == RoundedBorderTextFieldStyle {
  public static var roundedBorder: RoundedBorderTextFieldStyle { return .init() }
}
extension TextFieldStyle where Self == PlainTextFieldStyle { public static var plain: PlainTextFieldStyle { return .init() } }
extension TextFieldStyle where Self == DefaultTextFieldStyle { public static var automatic: DefaultTextFieldStyle { return .init() } }
extension View {
  public func textFieldStyle<S: TextFieldStyle>(_ style: S) -> some View { return self }
  public func onSubmit(of triggers: SubmitTriggers = .text, _ action: @escaping () -> Void) -> some View {
    return environment(\._onSubmit, action)
  }
}
public struct SubmitTriggers: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let text = SubmitTriggers(rawValue: 1)
  public static let search = SubmitTriggers(rawValue: 2)
}
struct _OnSubmitKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
struct _FocusKey: EnvironmentKey { static let defaultValue: _FocusTarget? = nil }
extension EnvironmentValues {
  internal var _onSubmit: (() -> Void)? {
    get { return self[_OnSubmitKey.self] }
    set { self[_OnSubmitKey.self] = newValue }
  }
  internal var _focus: _FocusTarget? {
    get { return self[_FocusKey.self] }
    set { self[_FocusKey.self] = newValue }
  }
}
