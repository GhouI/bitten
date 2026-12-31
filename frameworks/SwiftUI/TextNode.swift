// How Text is measured and drawn.

import CoreGraphics
import CoreText
import Foundation

/// Text layout without glyph outlines: each character is a fixed fraction
/// of the point size wide. Drawing goes through CoreText when the target
/// has it (see _TextRenderer).
internal final class _TextNode: _ViewNode {
  override func hitsContent(_ point: CGPoint) -> Bool { return frame._contains(point) }
  let string: String
  let font: Font
  let paint: _Paint
  /// Styled runs over the string (concatenated Text, Markdown, an
  /// AttributedString); nil for text in one style.
  var runs: [_TextRun]?
  /// The text without the characters images stand on.
  var _words: String { return runs?.contains { $0.image != nil } == true ? string.replacingOccurrences(of: "\u{FFFC}", with: "") : string }
  init(string: String, font: Font, paint: _Paint, environment: EnvironmentValues) {
    self.string = string
    self.font = font
    self.paint = paint
    super.init(environment: environment)
  }
  var lineHeight: CGFloat { return _TextRenderer.metrics(font).lineHeight }
  /// From the top of a line to the top of the next.
  var lineAdvance: CGFloat { return lineHeight + Swift.max(0, environment.lineSpacing) }

  /// This text at other sizes, down to the smallest it may have.
  private var scaled: [_TextNode] = []
  /// The text at the largest size it fits its room at (itself, unless it
  /// may scale down), or the smallest it may have.
  private func fitting(_ width: CGFloat?, _ height: CGFloat?) -> _TextNode {
    let least = Swift.max(0.01, environment.minimumScaleFactor)
    guard least < 1, !string.isEmpty, width != nil || height != nil else { return self }
    if scaled.isEmpty {
      var scale: CGFloat = 0.95
      while scale > least + 0.001 {
        scaled.append(atScale(scale))
        scale -= 0.05
      }
      scaled.append(atScale(least))
    }
    return ([self] + scaled).first { $0.fits(width, height) } ?? scaled[scaled.count - 1]
  }
  private func fits(_ width: CGFloat?, _ height: CGFloat?) -> Bool {
    let ls = lines(in: width, limited: false)
    if let limit = environment.lineLimit, ls.count > Swift.max(1, limit) { return false }
    if let h = height, self.height(ls.count) > h + 0.5 { return false }
    guard let w = width else { return true }
    return ls.allSatisfy { self.width(of: $0) <= w + 0.5 }
  }
  private func atScale(_ s: CGFloat) -> _TextNode {
    var e = environment
    e.minimumScaleFactor = 1
    e.lineSpacing *= s
    let t = _TextNode(string: string, font: font._scaled(s), paint: paint, environment: e)
    t.runs = runs.map { $0.map { r in
      var r = r
      r.font = r.font._scaled(s)
      r.tracking *= s
      r.raised *= s
      r.image = r.image.map { n in
        var e = n.environment
        e.font = r.font
        return (n as? _ImageNode).map { _ImageNode(provider: $0.provider, paint: $0.paint, environment: e) } ?? n
      }
      return r
    } }
    return t
  }
  private func height(_ lines: Int) -> CGFloat {
    let n = Swift.max(lines, environment._leastLines ?? 0)
    return n == 0 ? 0 : CGFloat(n) * lineAdvance - (lineAdvance - lineHeight)
  }
  func width(of s: Substring) -> CGFloat {
    guard let runs else { return _TextRenderer.width(String(s), font: font) }
    var total: CGFloat = 0
    for (part, run) in pieces(of: s, runs) { total += run.width(part) }
    return total
  }
  /// A slice of the string cut where its runs change.
  func pieces(of s: Substring, _ runs: [_TextRun]) -> [(Substring, _TextRun)] {
    var out: [(Substring, _TextRun)] = []
    let start = string.distance(from: string.startIndex, to: s.startIndex), end = start + s.count
    var at = 0
    for run in runs {
      let lo = Swift.max(at, start), hi = Swift.min(at + run.count, end)
      if lo < hi {
        let a = s.index(s.startIndex, offsetBy: lo - start), b = s.index(s.startIndex, offsetBy: hi - start)
        out.append((s[a..<b], run))
      }
      at += run.count
      if at >= end { break }
    }
    return out
  }
  /// Greedy word wrapping into `width`.
  /// The last wrapping asked for (measuring and drawing ask for the same
  /// one several times in a pass).
  /// (All the lines: the line limit only keeps the first ones, so drawing,
  /// which asks for both, wraps once.)
  /// Two widths are kept: measuring proposes one, drawing asks for the
  /// frame's.
  private var _linesMemo: (width: CGFloat?, lines: [Substring])?
  private var _linesMemo2: (width: CGFloat?, lines: [Substring])?
  func lines(in width: CGFloat?, limited: Bool = true) -> [Substring] {
    let all: [Substring]
    if let m = _linesMemo, m.width == width {
      all = m.lines
    } else if let m = _linesMemo2, m.width == width {
      all = m.lines
      _linesMemo2 = _linesMemo
      _linesMemo = m
    } else {
      all = _wrap(in: width)
      _linesMemo2 = _linesMemo
      _linesMemo = (width, all)
    }
    if limited, let limit = environment.lineLimit, all.count > limit { return Array(all.prefix(max(1, limit))) }
    return all
  }
  private func _wrap(in width: CGFloat?) -> [Substring] {
    var out: [Substring] = []
    for para in string.split(separator: "\n", omittingEmptySubsequences: false) {
      guard let w = width, self.width(of: para) > w else {
        out.append(para)
        continue
      }
      var line = para[para.startIndex..<para.startIndex]
      for word in para.split(separator: " ", omittingEmptySubsequences: false) {
        let candidate = line.isEmpty ? word : para[line.startIndex..<word.endIndex]
        if self.width(of: candidate) <= w || line.isEmpty {
          line = candidate
        } else {
          out.append(line)
          line = word
        }
      }
      out.append(line)
    }
    return out
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    if string.isEmpty { return ._zero }
    let t = fitting(proposal.width, proposal.height)
    if t !== self { return t.measure(proposal) }
    let ls = lines(in: proposal.width)
    let w = ls.reduce(0) { max($0, width(of: $1)) }
    return CGSize(width: proposal.width.map { min($0, w) } ?? w, height: height(ls.count))
  }
  override func explicitGuide(_ key: AlignmentKey, in size: CGSize) -> CGFloat? {
    guard _ExplicitGuides.isBaseline(key), !string.isEmpty else { return nil }
    let t = fitting(size.width, size.height)
    if t !== self {
      let h = Swift.min(size.height, t.measure(ProposedViewSize(size)).height)
      return t.explicitGuide(key, in: CGSize(width: size.width, height: h)).map { $0 + (size.height - h) / 2 }
    }
    let ascent = _TextRenderer.metrics(font).ascent
    if key == _ExplicitGuides.firstBaseline { return ascent }
    return CGFloat(Swift.max(0, lines(in: size.width + 0.5).count - 1)) * lineAdvance + ascent
  }
  /// `line` cut to fit `width` with an ellipsis where the truncation mode
  /// says (or at the end when more text follows it).
  func fitted(_ line: Substring, in width: CGFloat, more: Bool) -> String {
    if !more && self.width(of: line) <= width { return String(line) }
    let chars = Array(line)
    let mode: Text.TruncationMode = more ? .tail : environment.truncationMode
    func make(_ k: Int) -> String {
      switch mode {
      case .tail: return String(chars.prefix(k)) + "…"
      case .head: return "…" + String(chars.suffix(k))
      case .middle: return String(chars.prefix((k + 1) / 2)) + "…" + String(chars.suffix(k / 2))
      }
    }
    // The most characters that still fit.
    var lo = 0, hi = chars.count - (more ? 0 : 1)
    while lo < hi {
      let mid = (lo + hi + 1) / 2
      if _TextRenderer.width(make(mid), font: font) <= width { lo = mid } else { hi = mid - 1 }
    }
    return make(lo)
  }
  /// The character offset nearest `p` (the line under it, then the gap
  /// between characters nearest it).
  func index(at p: CGPoint) -> Int {
    let ls = lines(in: frame._width + 0.5)
    guard !ls.isEmpty else { return 0 }
    let row = Swift.max(0, Swift.min(ls.count - 1, Int((p.y - frame._minY) / Swift.max(1, lineAdvance))))
    let line = ls[row]
    let base = string.distance(from: string.startIndex, to: line.startIndex)
    let x = p.x - frame._minX
    var i = line.startIndex, k = 0
    while i < line.endIndex {
      let next = line.index(after: i)
      let left = width(of: line[line.startIndex..<i]), right = width(of: line[line.startIndex..<next])
      if x < (left + right) / 2 { break }
      i = next
      k += 1
    }
    return base + k
  }
  /// The selection's highlight on the lines it covers.
  private func drawSelection(_ r: Range<Int>, lines ls: [Substring], in context: CGContext) {
    var y = frame._minY
    for line in ls {
      let lo = string.distance(from: string.startIndex, to: line.startIndex)
      let hi = lo + line.count
      let a = Swift.max(lo, r.lowerBound), b = Swift.min(hi, r.upperBound)
      if a < b || (r.lowerBound < lo && r.upperBound > hi) {
        let start = line.index(line.startIndex, offsetBy: a - lo), end = line.index(line.startIndex, offsetBy: b - lo)
        let x0 = width(of: line[line.startIndex..<start]), x1 = width(of: line[line.startIndex..<end])
        CGContextSetRGBFillColor(context, 0.70, 0.84, 1.0, 1)
        CGContextFillRect(context, CGRect(_x: frame._minX + x0, y: y, width: Swift.max(x1 - x0, 1), height: lineHeight))
      }
      y += lineAdvance
    }
  }
  override func draw(_ context: CGContext) {
    let t = fitting(frame._width, frame._height)
    if t !== self {
      let h = Swift.min(frame._height, t.measure(ProposedViewSize(frame.size)).height)
      t.frame = CGRect(_x: frame._minX, y: frame._minY + (frame._height - h) / 2, width: frame._width, height: h)
      return t.draw(context)
    }
    var y = frame._minY
    let ls = lines(in: frame._width + 0.5)
    if _TextSelection.node === self, let r = _TextSelection.range { drawSelection(r, lines: ls, in: context) }
    let alignment = ls.count > 1 ? environment.multilineTextAlignment : .leading
    // Lines dropped by the line limit: the last one shown ends in an ellipsis.
    let dropped = environment.lineLimit != nil && ls.count < lines(in: frame._width + 0.5, limited: false).count
    for (i, raw) in ls.enumerated() {
      let line = Substring(fitted(raw, in: frame._width + 0.5, more: dropped && i == ls.count - 1))
      // Lines of wrapped text line up as multilineTextAlignment says.
      var x = frame._minX
      if alignment != .leading {
        let slack = Swift.max(0, frame._width - width(of: line))
        x += alignment == .center ? (slack / 2).rounded(.down) : slack
      }
      if let runs, line == raw {
        // run by run, each in its own font, colour and lines
        let ascent = _TextRenderer.metrics(font).ascent
        for (part, run) in pieces(of: raw, runs) {
          let w = run.width(part)
          let p = run.paint ?? paint
          if let image = run.image {
            // A symbol is centred on the capitals; a picture stands on the line.
            let s = image.measure(.unspecified), isSymbol = (image as? _ImageNode)?.provider is _NamedImageBox
            let top = isSymbol ? y + ascent - run.font._size * 0.36 - s.height / 2 : y + ascent - s.height
            image.place(in: CGRect(_x: x, y: top - run.raised, width: s.width, height: s.height))
            image.draw(context)
            x += w
            continue
          }
          _TextRenderer.draw(String(part), font: run.font, paint: p, at: CGPoint(x: x, y: y - run.raised), lineHeight: lineHeight,
                             tracking: run.tracking, in: context)
          run.strikethrough?.draw(from: CGPoint(x: x, y: y + (ascent * 0.62).rounded() - run.raised), width: w, p, in: context)
          run.underline?.draw(from: CGPoint(x: x, y: y + ascent + 1 - run.raised), width: w, p, in: context)
          x += w
        }
      } else {
        _TextRenderer.draw(String(line), font: font, paint: paint, at: CGPoint(x: x, y: y),
                           lineHeight: lineHeight, in: context)
      }
      y += lineAdvance
    }
  }
}

/// Text through CoreText: SwiftUI fonts become CoreText fonts by name
/// (the system font and its weights, Menlo for monospaced), and lines are
/// measured and drawn as CTLines.
internal enum _TextRenderer {
  struct Metrics {
    let ascent: CGFloat, descent: CGFloat, leading: CGFloat
    var lineHeight: CGFloat { return (ascent + descent + leading).rounded(.up) }
  }
  /// A font as the caches know it: its face and size (cheap to make and
  /// hash, unlike a string with the size printed in it).
  struct FontKey: Hashable { let name: String; let size: CGFloat; var stretch: CGFloat = 1 }
  struct WidthKey: Hashable { let font: FontKey; let text: String; var tracking: CGFloat = 0 }
  nonisolated(unsafe) static var fonts: [FontKey: CTFont] = [:]
  nonisolated(unsafe) static var widths: [WidthKey: CGFloat] = [:]
  nonisolated(unsafe) static var metricsCache: [FontKey: Metrics] = [:]
  static func key(_ font: Font) -> FontKey { return FontKey(name: name(font), size: font._size, stretch: font.provider.stretch) }

  static func name(_ font: Font) -> String {
    let w = font.provider.weight.value
    let bold = w >= 0.35, semibold = w >= 0.2 && w < 0.35, light = w <= -0.3
    switch font.provider.design {
    case .monospaced: return bold || semibold ? "Menlo-Bold" : "Menlo-Regular"
    case .serif: return bold || semibold ? "Times-Bold" : "Times-Roman"
    default:
      return bold ? ".AppleSystemUIFont-Bold" : semibold ? ".AppleSystemUIFont-Semibold" :
        light ? ".AppleSystemUIFont-Light" : ".AppleSystemUIFont"
    }
  }
  static func cfString(_ s: String) -> CFString {
    return CFStringCreateWithCString(nil, s, CFStringEncoding(kCFStringEncodingUTF8)) ??
      CFStringCreateWithCString(nil, "", CFStringEncoding(kCFStringEncodingUTF8))!
  }
  static func ctFont(_ font: Font) -> CTFont {
    let key = key(font)
    if let f = fonts[key] { return f }
    let f = CTFontCreateWithName(cfString(key.name), font._size, nil)
    fonts[key] = f
    return f
  }
  /// Lines laid out for drawing, by font and text, taking their colour from
  /// the context: views draw the same text frame after frame, and laying
  /// it out again each time was most of drawing it.
  nonisolated(unsafe) static var drawnLines: [WidthKey: CTLine] = [:]
  static func drawnLine(_ s: String, font: Font, tracking: CGFloat = 0) -> CTLine {
    let key = WidthKey(font: key(font), text: s, tracking: tracking)
    if let l = drawnLines[key] { return l }
    let l = line(s, font: font, color: nil, colorFromContext: true, tracking: tracking)
    if drawnLines.count > 4096 { drawnLines.removeAll() }
    drawnLines[key] = l
    return l
  }
  static func line(_ s: String, font: Font, color: CGColor?, colorFromContext: Bool = false, tracking: CGFloat = 0) -> CTLine {
    var keys: [UnsafeRawPointer?] = [UnsafeRawPointer(Unmanaged.passUnretained(kCTFontAttributeName).toOpaque())]
    var values: [UnsafeRawPointer?] = [UnsafeRawPointer(Unmanaged.passUnretained(ctFont(font)).toOpaque())]
    if colorFromContext {
      keys.append(UnsafeRawPointer(Unmanaged.passUnretained(kCTForegroundColorFromContextAttributeName).toOpaque()))
      values.append(UnsafeRawPointer(Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()))
    }
    if let c = color {
      keys.append(UnsafeRawPointer(Unmanaged.passUnretained(kCTForegroundColorAttributeName).toOpaque()))
      values.append(UnsafeRawPointer(Unmanaged.passUnretained(c).toOpaque()))
    }
    let kern = tracking as NSNumber
    if tracking != 0 {
      keys.append(UnsafeRawPointer(Unmanaged.passUnretained(kCTKernAttributeName).toOpaque()))
      values.append(UnsafeRawPointer(Unmanaged.passUnretained(kern).toOpaque()))
    }
    defer { withExtendedLifetime(kern) {} }
    let n = keys.count
    let dict = keys.withUnsafeMutableBufferPointer { k in
      values.withUnsafeMutableBufferPointer { v in
        withUnsafePointer(to: kCFTypeDictionaryKeyCallBacks) { kcb in
          withUnsafePointer(to: kCFTypeDictionaryValueCallBacks) { vcb in
            CFDictionaryCreate(nil, k.baseAddress, v.baseAddress, n, kcb, vcb)
          }
        }
      }
    }
    let attributed = CFAttributedStringCreate(nil, cfString(s), dict)!
    return CTLineCreateWithAttributedString(attributed)
  }
  static func metrics(_ font: Font) -> Metrics {
    let key = key(font)
    if let m = metricsCache[key] { return m }
    var a: CGFloat = 0, d: CGFloat = 0, l: CGFloat = 0
    _ = CTLineGetTypographicBounds(line("Hg", font: font, color: nil), &a, &d, &l)
    let m = Metrics(ascent: a, descent: d, leading: l)
    metricsCache[key] = m
    return m
  }
  static func width(_ s: String, font: Font, tracking: CGFloat = 0) -> CGFloat {
    if s.isEmpty { return 0 }
    if !font.provider.caps.isEmpty { return smallCaps(s, font).reduce(0) { $0 + width($1.text, font: $1.font, tracking: tracking) } }
    let key = WidthKey(font: key(font), text: s, tracking: tracking)
    if let w = widths[key] { return w }
    let w = (CGFloat(CTLineGetTypographicBounds(line(s, font: font, color: nil, tracking: tracking), nil, nil, nil)) * key.font.stretch).rounded(.up)
    if widths.count > 65536 { widths.removeAll() }
    widths[key] = w
    return w
  }
  /// The parts of `s` in a font with small capitals, each in the font it is
  /// drawn with: capitals four fifths as large stand for them.
  static func smallCaps(_ s: String, _ font: Font) -> [(text: String, font: Font)] {
    let caps = font.provider.caps, full = font._withoutSmallCaps, small = full._scaled(0.8)
    var out: [(text: String, font: Font)] = []
    var wasSmall = false
    for c in s {
      let isSmall = (c.isLowercase && caps.contains(.lowercase)) || (c.isUppercase && caps.contains(.uppercase))
      if out.isEmpty || isSmall != wasSmall { out.append(("", isSmall ? small : full)) }
      wasSmall = isSmall
      out[out.count - 1].text += isSmall ? c.uppercased() : String(c)
    }
    return out
  }
  /// Draws `s` with its top-left at `p` in a flipped context.
  static func draw(_ s: String, font: Font, paint: _Paint, at p: CGPoint, lineHeight: CGFloat, tracking: CGFloat = 0,
                   in context: CGContext) {
    guard !s.isEmpty, paint.a > 0 else { return }
    if !font.provider.caps.isEmpty {
      let ascent = metrics(font).ascent
      var x = p.x
      for part in smallCaps(s, font) {
        draw(part.text, font: part.font, paint: paint, at: CGPoint(x: x, y: p.y + ascent - metrics(part.font).ascent), lineHeight: lineHeight,
             tracking: tracking, in: context)
        x += width(part.text, font: part.font, tracking: tracking)
      }
      return
    }
    let color = CGColorCreateSRGB(paint.r, paint.g, paint.b, paint.a)
    let l = drawnLine(s, font: font, tracking: tracking)
    let m = metrics(font)
    CGContextSaveGState(context)
    CGContextSetFillColorWithColor(context, color)
    CGContextSetTextMatrix(context, CGAffineTransformMake(font.provider.stretch, 0, 0, -1, 0, 0))
    CGContextSetTextPosition(context, p.x, p.y + m.ascent + m.leading / 2)
    CTLineDraw(l, context)
    CGContextRestoreGState(context)
  }
}
