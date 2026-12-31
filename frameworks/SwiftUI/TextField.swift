// TextField, its styles and what submitting does.

import CoreGraphics
import Foundation

/// Where a field's text is from: a string, or a value shown as text that is
/// read back when editing ends.
internal enum _TextSource {
  case text(Binding<String>)
  case value(show: () -> String, read: (String) -> Void)
}

public struct TextField<Label: View>: View {
  let source: _TextSource
  let label: Label
  let prompt: String
  var editing: (Bool) -> Void = { _ in }
  /// The old initializers' `onCommit`: Return in the field, before
  /// `onSubmit`'s action.
  var commit: (() -> Void)?
  /// Grows with its lines instead of scrolling sideways.
  var isVertical = false
  var secure = false
  internal init(source: _TextSource, label: Label, prompt: String?) {
    self.source = source
    self.label = label
    self.prompt = prompt ?? (label as? Text)?._string ?? ""
  }
  internal init(source: _TextSource, label: Label, prompt: Text?, axis: Axis = .horizontal) {
    self.init(source: source, label: label, prompt: prompt?._string)
    isVertical = axis == .vertical
  }
  public typealias Body = Never
  public var body: Never { return fatalError("TextField has no body") }
  nonisolated public static func _makeView(view: _GraphValue<TextField>, inputs: _ViewInputs) -> _ViewOutputs {
    return _makeTextField(view.value, inputs)
  }
}
internal func _makeTextField<Label: View>(_ v: TextField<Label>, _ inputs: _ViewInputs) -> _ViewOutputs {
  func plain() -> TextField<_TextFieldStyleLabel> {
    var f = TextField(source: v.source, label: _TextFieldStyleLabel(make: _part(v.label)), prompt: v.prompt)
    (f.editing, f.commit, f.isVertical, f.secure) = (v.editing, v.commit, v.isVertical, v.secure)
    return f
  }
  if let o = inputs._styled(plain()) { return o }
  let context = inputs.base.context
  let state = context.store(inputs.base.path + "#field") { _TextFieldState() }
  let text: Binding<String>
  var keep: (() -> Void)?
  switch v.source {
  case .text(let b): text = b
  case .value(let show, let read):
    text = Binding(get: { state.draft ?? show() }, set: { [weak context] in
      state.draft = $0
      context?.invalidate()
    })
    // (Text that is no value leaves the value, which is shown again.)
    keep = { [weak context] in
      guard let s = state.draft else { return }
      state.draft = nil
      read(s)
      context?.invalidate()
    }
  }
  let editing = v.editing
  state.changed = { on in
    if !on { keep?() }
    editing(on)
  }
  let node = _TextFieldNode(text: text, prompt: v.prompt, font: inputs.environment.font ?? .body,
                            focus: inputs.environment._focus, state: state, environment: inputs.environment)
  node.secure = v.secure
  node.isPlain = inputs.environment._fieldStyle == .plain
  node.grows = v.isVertical
  let submit = inputs.environment._onSubmit, commit = v.commit
  if keep != nil || commit != nil || submit != nil {
    node.onSubmit = {
      keep?()
      commit?()
      submit?()
    }
  }
  return _ViewOutputs(node)
}
extension TextField where Label == Text {
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>) {
    self.init(source: .text(text), label: Text(titleKey), prompt: nil as String?)
  }
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?) {
    self.init(source: .text(text), label: Text(titleKey), prompt: prompt)
  }
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, axis: Axis) {
    self.init(source: .text(text), label: Text(titleKey), prompt: nil, axis: axis)
  }
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?, axis: Axis) {
    self.init(source: .text(text), label: Text(titleKey), prompt: prompt, axis: axis)
  }
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, onEditingChanged: @escaping (Bool) -> Void,
              onCommit: @escaping () -> Void = {}) {
    self.init(titleKey, text: text)
    (editing, commit) = (onEditingChanged, onCommit)
  }
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, onCommit: @escaping () -> Void) {
    self.init(titleKey, text: text)
    commit = onCommit
  }
  public init<F: ParseableFormatStyle>(_ titleKey: LocalizedStringKey, value: Binding<F.FormatInput>, format: F, prompt: Text? = nil)
  where F.FormatOutput == String {
    self.init(value: value, format: format, prompt: prompt) { Text(titleKey) }
  }
  public init<F: ParseableFormatStyle>(_ titleKey: LocalizedStringKey, value: Binding<F.FormatInput?>, format: F, prompt: Text? = nil)
  where F.FormatOutput == String {
    self.init(value: value, format: format, prompt: prompt) { Text(titleKey) }
  }
  public init<V>(_ titleKey: LocalizedStringKey, value: Binding<V>, formatter: Formatter, prompt: Text?) {
    self.init(value: value, formatter: formatter, prompt: prompt) { Text(titleKey) }
  }
  public init<V>(_ titleKey: LocalizedStringKey, value: Binding<V>, formatter: Formatter) {
    self.init(value: value, formatter: formatter, prompt: nil) { Text(titleKey) }
  }
  public init<V>(_ titleKey: LocalizedStringKey, value: Binding<V>, formatter: Formatter,
                 onEditingChanged: @escaping (Bool) -> Void, onCommit: @escaping () -> Void = {}) {
    self.init(value: value, formatter: formatter, prompt: nil) { Text(titleKey) }
    (editing, commit) = (onEditingChanged, onCommit)
  }
}
extension TextField where Label == Text {
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>) {
    self.init(source: .text(text), label: Text(title), prompt: nil as String?)
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?) {
    self.init(source: .text(text), label: Text(title), prompt: prompt)
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>, axis: Axis) {
    self.init(source: .text(text), label: Text(title), prompt: nil, axis: axis)
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?, axis: Axis) {
    self.init(source: .text(text), label: Text(title), prompt: prompt, axis: axis)
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>, onEditingChanged: @escaping (Bool) -> Void,
              onCommit: @escaping () -> Void = {}) {
    self.init(title, text: text)
    (editing, commit) = (onEditingChanged, onCommit)
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>, onCommit: @escaping () -> Void) {
    self.init(title, text: text)
    commit = onCommit
  }
  @_disfavoredOverload
  public init<S: StringProtocol, F: ParseableFormatStyle>(_ title: S, value: Binding<F.FormatInput>, format: F, prompt: Text? = nil)
  where F.FormatOutput == String {
    self.init(value: value, format: format, prompt: prompt) { Text(title) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol, F: ParseableFormatStyle>(_ title: S, value: Binding<F.FormatInput?>, format: F, prompt: Text? = nil)
  where F.FormatOutput == String {
    self.init(value: value, format: format, prompt: prompt) { Text(title) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V>(_ title: S, value: Binding<V>, formatter: Formatter, prompt: Text?) {
    self.init(value: value, formatter: formatter, prompt: prompt) { Text(title) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V>(_ title: S, value: Binding<V>, formatter: Formatter) {
    self.init(value: value, formatter: formatter, prompt: nil) { Text(title) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V>(_ title: S, value: Binding<V>, formatter: Formatter,
                 onEditingChanged: @escaping (Bool) -> Void, onCommit: @escaping () -> Void = {}) {
    self.init(value: value, formatter: formatter, prompt: nil) { Text(title) }
    (editing, commit) = (onEditingChanged, onCommit)
  }
}
extension TextField {
  public init(text: Binding<String>, prompt: Text? = nil, @ViewBuilder label: () -> Label) {
    self.init(source: .text(text), label: label(), prompt: prompt)
  }
  public init(text: Binding<String>, prompt: Text? = nil, axis: Axis, @ViewBuilder label: () -> Label) {
    self.init(source: .text(text), label: label(), prompt: prompt, axis: axis)
  }
  public init<F: ParseableFormatStyle>(value: Binding<F.FormatInput>, format: F, prompt: Text? = nil, @ViewBuilder label: () -> Label)
  where F.FormatOutput == String {
    self.init(source: .value(show: { format.format(value.wrappedValue) }, read: {
      if let v = try? format.parseStrategy.parse($0) { value.wrappedValue = v }
    }), label: label(), prompt: prompt)
  }
  /// (An empty field is no value.)
  public init<F: ParseableFormatStyle>(value: Binding<F.FormatInput?>, format: F, prompt: Text? = nil, @ViewBuilder label: () -> Label)
  where F.FormatOutput == String {
    self.init(source: .value(show: { value.wrappedValue.map { format.format($0) } ?? "" }, read: {
      if $0.isEmpty { value.wrappedValue = nil } else if let v = try? format.parseStrategy.parse($0) { value.wrappedValue = v }
    }), label: label(), prompt: prompt)
  }
  public init<V>(value: Binding<V>, formatter: Formatter, prompt: Text? = nil, @ViewBuilder label: () -> Label) {
    self.init(source: .value(show: { formatter.string(for: value.wrappedValue) ?? "" }, read: {
      var object: AnyObject?
      if formatter.getObjectValue(&object, for: $0, errorDescription: nil), let v = object as? V { value.wrappedValue = v }
    }), label: label(), prompt: prompt)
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
  /// How far several lines are scrolled up.
  var scrollY: CGFloat = 0
  /// What is being typed for a value that is read when editing ends.
  var draft: String?
  /// Editing began (true) or ended.
  var changed: ((Bool) -> Void)?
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
  /// A field that grows with its lines (Return submits, with Option it
  /// starts a new one).
  var grows = false
  /// Without a box around it.
  var isPlain = false
  private var wraps: Bool { return multiline || grows }
  private var insetX: CGFloat { return isPlain ? 0 : 6 }
  private var insetY: CGFloat { return isPlain ? 0 : 4 }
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
      let i = !wasFocused && !self.multiline ? self.characters.count : self.wraps ? self.index(atPoint: p) : self.index(atX: p.x)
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
    let local = x - (frame._minX + insetX) + state.scroll
    var best = 0, bestD = CGFloat.infinity
    for i in 0...chars.count {
      let d = abs(width(of: chars[0..<i]) - local)
      if d < bestD { bestD = d; best = i }
    }
    return best
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    if multiline { return CGSize(width: proposal.width ?? 200, height: proposal.height ?? 100) }
    var lines = 1
    if grows {
      lines = proposal.width.map { lineRanges(in: $0 - insetX * 2).count } ?? self.lineRanges(in: .infinity).count
      lines = Swift.max(environment._leastLines ?? 1, Swift.min(lines, environment.lineLimit ?? .max))
    }
    return CGSize(width: proposal.width ?? 160, height: _TextRenderer.metrics(font).lineHeight * CGFloat(lines) + insetY * 2)
  }
  /// The text's lines as ranges of character offsets.
  var lineRanges: [Range<Int>] { return lineRanges(in: frame._width - insetX * 2) }
  private var wrapped: (text: String, width: CGFloat, lines: [Range<Int>])?
  private func lineRanges(in width: CGFloat) -> [Range<Int>] {
    let s = text.wrappedValue
    if let w = wrapped, w.width == width, w.text == s { return w.lines }
    let node = _TextNode(string: s, font: font, paint: _Paint(r: 0, g: 0, b: 0, a: 1), environment: environment)
    var out: [Range<Int>] = [], at = s.startIndex, offset = 0
    for line in node.lines(in: Swift.max(1, width), limited: false) {
      let start = offset + s.distance(from: at, to: line.startIndex)
      at = line.endIndex
      offset = start + line.count
      out.append(start..<offset)
    }
    wrapped = (s, width, out)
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
    let l = Swift.max(0, Swift.min(lines.count - 1, Int((p.y - frame._minY - insetY + state.scrollY) / lineHeight)))
    let r = lines[l]
    let local = p.x - (frame._minX + insetX)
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
  private func drawBox(_ context: CGContext) {
    if isPlain { return }
    let box = CGPathCreateWithRoundedRect(frame, 4, 4, nil)
    let dark = environment.colorScheme == .dark
    (dark ? _Paint(r: 0.16, g: 0.16, b: 0.17, a: 1) : _Paint(r: 1, g: 1, b: 1, a: 1)).fill(box, in: context)
    (isFocused ? (environment.tintColor ?? .accentColor).resolve(in: environment).paint : Color.primary.opacity(0.2).resolve(in: environment).paint)
      .stroke(box, in: context, width: 1)
  }
  private var promptPaint: _Paint { return Color.primary.opacity(0.35).resolve(in: environment).paint }
  private var caretPaint: _Paint { return Color.primary.opacity(0.8).resolve(in: environment).paint }
  func drawMultiline(_ context: CGContext) {
    drawBox(context)
    let focused = isFocused, chars = characters, lines = lineRanges
    let lineHeight = _TextRenderer.metrics(font).lineHeight
    let (caretLine, caretColumn) = lineAndColumn(Swift.min(state.caret, chars.count))
    // Scrolled so the line with the insertion point is shown.
    let room = frame._height - insetY * 2, whole = CGFloat(lines.count) * lineHeight
    if focused {
      let y = CGFloat(caretLine) * lineHeight
      state.scrollY = Swift.min(y, Swift.max(state.scrollY, y + lineHeight - room))
    }
    state.scrollY = Swift.max(0, Swift.min(state.scrollY, whole - room))
    let x0 = frame._minX + insetX, y0 = frame._minY + insetY - state.scrollY
    CGContextSaveGState(context)
    let edge: CGFloat = isPlain ? 0 : 2
    CGContextClipToRect(context, CGRect(_x: frame._minX + edge, y: frame._minY + edge, width: frame._width - edge * 2 + 1,
                                        height: frame._height - edge * 2))
    let paint = ForegroundStyle()._paint(in: environment)
    if chars.isEmpty && !prompt.isEmpty {
      _TextRenderer.draw(prompt, font: font, paint: promptPaint, at: CGPoint(x: x0, y: y0), lineHeight: lineHeight, in: context)
    }
    let sel = selection
    for (l, r) in lines.enumerated() {
      let y = y0 + CGFloat(l) * lineHeight
      if y + lineHeight < frame._minY || y > frame._maxY { continue }
      let from = Swift.max(sel.lowerBound, r.lowerBound), to = Swift.min(sel.upperBound, r.upperBound)
      if focused && !sel.isEmpty && from <= to && sel.upperBound > r.lowerBound {
        let lo = width(of: chars[r.lowerBound..<from])
        // (a selected line break shows as a little more)
        let hi = width(of: chars[r.lowerBound..<to]) + (sel.upperBound > r.upperBound ? 4 : 0)
        (environment.tintColor ?? .accentColor).resolve(in: environment).paint.with(opacity: 0.3)
          .fill(CGPathCreateWithRect(CGRect(_x: x0 + lo, y: y, width: hi - lo, height: lineHeight), nil), in: context)
      }
      _TextRenderer.draw(String(chars[r]), font: font, paint: paint, at: CGPoint(x: x0, y: y), lineHeight: lineHeight, in: context)
    }
    if focused && sel.isEmpty {
      let start = lines[caretLine].lowerBound
      let x = x0 + width(of: chars[start..<(start + caretColumn)])
      caretPaint.fill(CGPathCreateWithRect(CGRect(_x: x, y: y0 + CGFloat(caretLine) * lineHeight, width: 1, height: lineHeight), nil), in: context)
    }
    CGContextRestoreGState(context)
  }
  override func draw(_ context: CGContext) {
    if wraps { return drawMultiline(context) }
    drawBox(context)
    let focused = isFocused
    let chars = shown
    let s = String(chars)
    let inner = frame._width - insetX * 2
    let lineHeight = _TextRenderer.metrics(font).lineHeight
    // Scrolled so the insertion point stays inside the field.
    if focused {
      let caretX = width(of: chars[0..<min(state.caret, chars.count)])
      if caretX - state.scroll > inner { state.scroll = caretX - inner }
      if caretX < state.scroll { state.scroll = caretX }
    } else {
      state.scroll = 0
    }
    let x0 = frame._minX + insetX - state.scroll, edge: CGFloat = isPlain ? 0 : 2
    CGContextSaveGState(context)
    CGContextClipToRect(context, CGRect(_x: frame._minX + edge, y: frame._minY, width: frame._width - edge * 2 + 1, height: frame._height))
    let sel = selection
    if focused && !sel.isEmpty {
      let lo = width(of: chars[0..<sel.lowerBound]), hi = width(of: chars[0..<sel.upperBound])
      (environment.tintColor ?? .accentColor).resolve(in: environment).paint.with(opacity: 0.3)
        .fill(CGPathCreateWithRect(CGRect(_x: x0 + lo, y: frame._minY + insetY, width: hi - lo, height: frame._height - insetY * 2), nil),
              in: context)
    }
    let paint = s.isEmpty ? promptPaint : ForegroundStyle()._paint(in: environment)
    _TextRenderer.draw(s.isEmpty ? prompt : s, font: font, paint: paint,
                       at: CGPoint(x: s.isEmpty ? frame._minX + insetX : x0, y: frame._minY + insetY), lineHeight: lineHeight, in: context)
    if focused && sel.isEmpty {
      let x = x0 + width(of: chars[0..<min(state.caret, chars.count)])
      caretPaint.fill(CGPathCreateWithRect(CGRect(_x: x, y: frame._minY + insetY, width: 1, height: frame._height - insetY * 2), nil), in: context)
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
    case 126 where wraps && !cmd: move(to: verticalMove(-1), extending: shift)   // up a line
    case 125 where wraps && !cmd: move(to: verticalMove(1), extending: shift)    // down a line
    case 126, 115: move(to: 0, extending: shift)   // up, home
    case 125, 119: move(to: n, extending: shift)   // down, end
    case 36, 76: if multiline || (grows && opt) { replaceSelection(with: "\n") } else { onSubmit?() }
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
          if wraps, let s = NSPasteboard.general.string(forType: .string) { replaceSelection(with: s) }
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
  nonisolated(unsafe) static weak var field: _TextFieldState? {
    didSet {
      if oldValue === field { return }
      oldValue?.changed?(false)
      field?.changed?(true)
    }
  }
  /// The modifier keys of the key event being handled.
  nonisolated(unsafe) static var modifiers: NSEvent.ModifierFlags = []
}

extension View {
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
