// AttributedString(markdown:): Markdown's inline syntax (emphasis, strong,
// code, strikethrough, links and autolinks, images, escapes, line breaks)
// as InlinePresentationIntent, link and image URL attributes; with the
// full syntax, blocks too (paragraphs, headers, lists, quotes, code blocks,
// thematic breaks) as presentation intents, the blocks' text run together
// as Foundation runs it.

/// The block structure a run of text belongs to (its innermost block
/// first).
public struct PresentationIntent: Hashable, Codable, CustomDebugStringConvertible, Sendable {
  public enum Kind: Hashable, Codable, CustomDebugStringConvertible, Sendable {
    case paragraph
    case header(level: Int)
    case orderedList
    case unorderedList
    case listItem(ordinal: Int)
    case codeBlock(languageHint: String?)
    case blockQuote
    case thematicBreak
    case table(columns: [PresentationIntent.TableColumn])
    case tableHeaderRow
    case tableRow(rowIndex: Int)
    case tableCell(columnIndex: Int)
    public var debugDescription: String {
      switch self {
      case .paragraph: return "paragraph"
      case .header(let l): return "header \(l)"
      case .orderedList: return "orderedList"
      case .unorderedList: return "unorderedList"
      case .listItem(let o): return "listItem \(o)"
      case .codeBlock(let h): return "codeBlock '\(h ?? "")'"
      case .blockQuote: return "blockQuote"
      case .thematicBreak: return "thematicBreak"
      case .table(let columns): return "table \(columns.map { $0.alignment })"
      case .tableHeaderRow: return "tableHeaderRow"
      case .tableRow(let r): return "tableRow \(r)"
      case .tableCell(let c): return "tableCell \(c)"
      }
    }
  }
  public struct TableColumn: Hashable, Codable, Sendable {
    public enum Alignment: Int, Hashable, Codable, Sendable { case left, center, right }
    public var alignment: Alignment
    public init(alignment: Alignment) { self.alignment = alignment }
  }
  public struct IntentType: Hashable, Codable, CustomDebugStringConvertible, Sendable {
    public var kind: Kind
    public var identity: Int
    public var debugDescription: String { return "\(kind.debugDescription) (id \(identity))" }
  }
  /// The blocks, innermost first.
  public var components: [IntentType]
  public init() { components = [] }
  public init(_ kind: Kind, identity: Int, parent: PresentationIntent? = nil) {
    components = [IntentType(kind: kind, identity: identity)] + (parent?.components ?? [])
  }
  public init(types: [IntentType]) { components = types }
  public var debugDescription: String { return components.map { $0.debugDescription }.joined(separator: ", ") }
}

extension AttributeScopes.FoundationAttributes {
  public enum PresentationIntentAttribute: AttributedStringKey {
    public typealias Value = PresentationIntent
    public static var name: String { return "NSPresentationIntent" }
  }
  public enum ImageURLAttribute: AttributedStringKey {
    public typealias Value = URL
    public static var name: String { return "NSImageURL" }
  }
}
extension AttributedString {
  public struct MarkdownParsingOptions: Hashable, Sendable {
    public enum InterpretedSyntax: Hashable, Sendable {
      case full
      case inlineOnly
      case inlineOnlyPreservingWhitespace
    }
    public enum FailurePolicy: Hashable, Sendable {
      case throwError
      case returnPartiallyParsedIfPossible
    }
    public var allowsExtendedAttributes: Bool
    public var interpretedSyntax: InterpretedSyntax
    public var failurePolicy: FailurePolicy
    public var languageCode: String?
    public var appliesSourcePositionAttributes: Bool = false
    public init(allowsExtendedAttributes: Bool = false, interpretedSyntax: InterpretedSyntax = .full,
                failurePolicy: FailurePolicy = .throwError, languageCode: String? = nil) {
      self.allowsExtendedAttributes = allowsExtendedAttributes
      self.interpretedSyntax = interpretedSyntax
      self.failurePolicy = failurePolicy
      self.languageCode = languageCode
    }
    public init(allowsExtendedAttributes: Bool = false, interpretedSyntax: InterpretedSyntax = .full,
                failurePolicy: FailurePolicy = .throwError, languageCode: String? = nil,
                appliesSourcePositionAttributes: Bool) {
      self.init(allowsExtendedAttributes: allowsExtendedAttributes, interpretedSyntax: interpretedSyntax,
                failurePolicy: failurePolicy, languageCode: languageCode)
      self.appliesSourcePositionAttributes = appliesSourcePositionAttributes
    }
  }

  public init(markdown: String, options: MarkdownParsingOptions = MarkdownParsingOptions(), baseURL: URL? = nil) throws {
    self = _Markdown(options: options, baseURL: baseURL).parse(markdown)
    if let code = options.languageCode, !code.isEmpty {
      var c = AttributeContainer()
      c[AttributeScopes.FoundationAttributes.LanguageIdentifierAttribute.self] = code
      mergeAttributes(c, mergePolicy: .keepCurrent)
    }
  }
  public init(markdown: Data, options: MarkdownParsingOptions = MarkdownParsingOptions(), baseURL: URL? = nil) throws {
    guard let s = String(data: markdown, encoding: .utf8) else {
      throw CocoaError(.fileReadInapplicableStringEncoding)
    }
    try self.init(markdown: s, options: options, baseURL: baseURL)
  }
  public init(markdown: URL, options: MarkdownParsingOptions = MarkdownParsingOptions(), baseURL: URL? = nil) throws {
    try self.init(markdown: try Data(contentsOf: markdown), options: options, baseURL: baseURL ?? markdown)
  }
}

/// The parser: blocks (full syntax), then each block's inline text.
internal struct _Markdown {
  let options: AttributedString.MarkdownParsingOptions
  let baseURL: URL?
  private var nextIdentity = 1

  init(options: AttributedString.MarkdownParsingOptions, baseURL: URL?) {
    self.options = options
    self.baseURL = baseURL
  }

  func parse(_ text: String) -> AttributedString {
    var me = self
    switch options.interpretedSyntax {
    case .inlineOnlyPreservingWhitespace:
      return me.inline(text, preserve: true, intent: nil)
    case .inlineOnly:
      // whitespace runs (line breaks too) become one space
      let collapsed = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
        .joined(separator: " ")
      return me.inline(collapsed, preserve: true, intent: nil)
    case .full:
      return me.blocks(text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n"), parent: nil)
    }
  }

  // MARK: blocks

  private mutating func identity() -> Int {
    defer { nextIdentity += 1 }
    return nextIdentity
  }

  /// The blocks of some lines, each block's text after the last.
  mutating func blocks(_ lines: [String], parent: PresentationIntent?) -> AttributedString {
    var out = AttributedString()
    var i = 0
    while i < lines.count {
      let line = lines[i]
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty { i += 1; continue }
      // fenced code block
      if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
        let fence = String(trimmed.prefix(3))
        let hint = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        var body: [String] = []
        i += 1
        while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) { body.append(lines[i]); i += 1 }
        i += 1
        let intent = PresentationIntent(.codeBlock(languageHint: hint.isEmpty ? nil : hint), identity: identity(), parent: parent)
        var c = AttributeContainer()
        c[AttributeScopes.FoundationAttributes.PresentationIntentAttribute.self] = intent
        out.append(AttributedString(body.joined(separator: "\n") + "\n", attributes: c))
        continue
      }
      // thematic break
      let bare = trimmed.filter { $0 != " " }
      if bare.count >= 3, let f = bare.first, "-*_".contains(f), bare.allSatisfy({ $0 == f }) {
        i += 1
        let intent = PresentationIntent(.thematicBreak, identity: identity(), parent: parent)
        var c = AttributeContainer()
        c[AttributeScopes.FoundationAttributes.PresentationIntentAttribute.self] = intent
        out.append(AttributedString("", attributes: c))
        continue
      }
      // ATX header
      if trimmed.hasPrefix("#") {
        let level = trimmed.prefix { $0 == "#" }.count
        let rest = trimmed.dropFirst(level)
        if level <= 6 && (rest.isEmpty || rest.first == " ") {
          i += 1
          var title = rest.trimmingCharacters(in: .whitespaces)
          while title.hasSuffix("#") { title.removeLast() }
          let intent = PresentationIntent(.header(level: level), identity: identity(), parent: parent)
          out.append(inline(title.trimmingCharacters(in: .whitespaces), preserve: false, intent: intent))
          continue
        }
      }
      // block quote
      if trimmed.hasPrefix(">") {
        var body: [String] = []
        while i < lines.count {
          let t = lines[i].trimmingCharacters(in: .whitespaces)
          guard t.hasPrefix(">") else { break }
          body.append(String(t.dropFirst(t.hasPrefix("> ") ? 2 : 1)))
          i += 1
        }
        let intent = PresentationIntent(.blockQuote, identity: identity(), parent: parent)
        out.append(blocks(body, parent: intent))
        continue
      }
      // list
      if let first = listMarker(line) {
        let listIntent = PresentationIntent(first.ordered ? .orderedList : .unorderedList, identity: identity(), parent: parent)
        var ordinal = 1
        while i < lines.count, let m = listMarker(lines[i]), m.ordered == first.ordered {
          var body = [m.rest]
          i += 1
          // continuation lines, indented
          while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty, listMarker(lines[i]) == nil,
                lines[i].hasPrefix("  ") || lines[i].hasPrefix("\t") {
            body.append(lines[i].trimmingCharacters(in: .whitespaces))
            i += 1
          }
          let item = PresentationIntent(.listItem(ordinal: ordinal), identity: identity(), parent: listIntent)
          out.append(blocks(body, parent: item))
          ordinal += 1
          while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).isEmpty,
                i + 1 < lines.count, listMarker(lines[i + 1]) != nil { i += 1 }
        }
        continue
      }
      // table: a header row, then a row of dashes that aligns the columns
      if i + 1 < lines.count, let columns = tableColumns(lines[i + 1]), tableCells(line).count == columns.count {
        let table = PresentationIntent(.table(columns: columns), identity: identity(), parent: parent)
        func add(_ line: String, _ kind: PresentationIntent.Kind) {
          let row = PresentationIntent(kind, identity: identity(), parent: table)
          for (c, text) in tableCells(line).prefix(columns.count).enumerated() {
            out.append(inline(text, preserve: false, intent: PresentationIntent(.tableCell(columnIndex: c), identity: identity(), parent: row)))
          }
        }
        add(line, .tableHeaderRow)
        i += 2
        var row = 1
        while i < lines.count, lines[i].contains("|") {
          add(lines[i], .tableRow(rowIndex: row))
          row += 1
          i += 1
        }
        continue
      }
      // paragraph: up to a blank line or another block
      var para: [String] = []
      while i < lines.count {
        let t = lines[i].trimmingCharacters(in: .whitespaces)
        if t.isEmpty || (!para.isEmpty && (t.hasPrefix("#") || t.hasPrefix(">") || t.hasPrefix("```") || listMarker(lines[i]) != nil)) {
          break
        }
        para.append(lines[i])
        i += 1
      }
      let intent = PresentationIntent(.paragraph, identity: identity(), parent: parent)
      out.append(inline(para.joined(separator: "\n"), preserve: false, intent: intent))
    }
    return out
  }

  /// A table row's cells, between the bars (one escaped is a character).
  func tableCells(_ line: String) -> [String] {
    var cells = [""], escaped = false
    for c in line.trimmingCharacters(in: .whitespaces) {
      if escaped {
        cells[cells.count - 1] += c == "|" ? "|" : "\\" + String(c)
        escaped = false
      } else if c == "\\" { escaped = true
      } else if c == "|" { cells.append("")
      } else { cells[cells.count - 1].append(c) }
    }
    if escaped { cells[cells.count - 1].append("\\") }
    if cells.count > 1, cells.first == "" { cells.removeFirst() }
    if cells.count > 1, cells.last == "" { cells.removeLast() }
    return cells.map { $0.trimmingCharacters(in: .whitespaces) }
  }
  /// The columns "| --- | :-: | --: |" describes.
  func tableColumns(_ line: String) -> [PresentationIntent.TableColumn]? {
    guard line.contains("|"), line.contains("-") else { return nil }
    var columns: [PresentationIntent.TableColumn] = []
    for cell in tableCells(line) {
      let left = cell.hasPrefix(":"), right = cell.count > 1 && cell.hasSuffix(":")
      let dashes = cell.dropFirst(left ? 1 : 0).dropLast(right ? 1 : 0)
      guard !dashes.isEmpty, dashes.allSatisfy({ $0 == "-" }) else { return nil }
      columns.append(PresentationIntent.TableColumn(alignment: right ? (left ? .center : .right) : .left))
    }
    return columns
  }

  /// A list item's marker: "- ", "* ", "+ " or "1. ", "2) ".
  func listMarker(_ line: String) -> (ordered: Bool, rest: String)? {
    let t = line.drop { $0 == " " }
    if let f = t.first, "-*+".contains(f), t.dropFirst().first == " " {
      return (false, String(t.dropFirst(2)))
    }
    let digits = t.prefix { $0.isASCII && $0.isNumber }
    if !digits.isEmpty, digits.count <= 9 {
      let after = t.dropFirst(digits.count)
      if let d = after.first, d == "." || d == ")", after.dropFirst().first == " " { return (true, String(after.dropFirst(2))) }
    }
    return nil
  }

  // MARK: inline

  /// Inline text with its attributes; in a block (not preserving), a line
  /// break inside it is a soft break (a space) unless it is a hard one
  /// (two trailing spaces or a backslash), and the block's intent goes on
  /// every run.
  mutating func inline(_ text: String, preserve: Bool, intent: PresentationIntent?) -> AttributedString {
    var out = AttributedString()
    var base = AttributeContainer()
    if let intent { base[AttributeScopes.FoundationAttributes.PresentationIntentAttribute.self] = intent }
    let chars = Array(text)
    var plain = ""
    var style: InlinePresentationIntent = []

    func flush() {
      guard !plain.isEmpty else { return }
      var c = base
      if !style.isEmpty { c[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] = style }
      out.append(AttributedString(plain, attributes: c))
      plain = ""
    }
    func emit(_ s: String, _ extra: InlinePresentationIntent = [], link: URL? = nil, image: URL? = nil) {
      flush()
      var c = base
      let intents = style.union(extra)
      if !intents.isEmpty { c[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] = intents }
      if let link { c[AttributeScopes.FoundationAttributes.LinkAttribute.self] = link }
      if let image { c[AttributeScopes.FoundationAttributes.ImageURLAttribute.self] = image }
      out.append(AttributedString(s, attributes: c))
    }
    func url(_ s: String) -> URL? {
      let t = s.trimmingCharacters(in: .whitespaces)
      if let u = URL(string: t, relativeTo: baseURL) { return baseURL == nil ? u : u.absoluteURL }
      return nil
    }
    /// The closing delimiter of a run opened at `i` ("**", "_", "~~").
    func closing(_ delim: [Character], from i: Int) -> Int? {
      var j = i
      while j + delim.count <= chars.count {
        if chars[j] == "\\" { j += 2; continue }
        if chars[j] == "`" {   // code spans hide delimiters
          if let k = chars[(j + 1)...].firstIndex(of: "`") { j = k + 1; continue }
        }
        if Array(chars[j..<(j + delim.count)]) == delim, j > i, chars[j - 1] != " " { return j }
        j += 1
      }
      return nil
    }

    var i = 0
    while i < chars.count {
      let c = chars[i]
      // escapes
      if c == "\\", i + 1 < chars.count {
        let n = chars[i + 1]
        if n == "\n" && !preserve { flush(); emit("\n", .lineBreak); i += 2; continue }
        if "\\`*_{}[]()#+-.!~<>|".contains(n) { plain.append(n); i += 2; continue }
      }
      // line breaks inside a block
      if c == "\n" && !preserve {
        if plain.hasSuffix("  ") {
          while plain.hasSuffix(" ") { plain.removeLast() }
          emit("\n", .lineBreak)
        } else {
          while plain.hasSuffix(" ") { plain.removeLast() }
          emit(" ", .softBreak)
        }
        i += 1
        while i < chars.count, chars[i] == " " { i += 1 }
        continue
      }
      // code span
      if c == "`" {
        let ticks = chars[i...].prefix { $0 == "`" }.count
        var j = i + ticks
        var found: Int? = nil
        while j < chars.count {
          if chars[j] == "`" {
            let run = chars[j...].prefix { $0 == "`" }.count
            if run == ticks { found = j; break }
            j += run
          } else { j += 1 }
        }
        if let end = found {
          var code = String(chars[(i + ticks)..<end])
          if code.hasPrefix(" ") && code.hasSuffix(" ") && code.count > 1 { code = String(code.dropFirst().dropLast()) }
          emit(code, .code)
          i = end + ticks
          continue
        }
      }
      // autolink
      if c == "<", let end = chars[i...].firstIndex(of: ">") {
        let inner = String(chars[(i + 1)..<end])
        if inner.contains(":") && !inner.contains(" "), let u = URL(string: inner) {
          emit(inner, link: u)
          i = end + 1
          continue
        }
      }
      // links and images
      if c == "[" || (c == "!" && i + 1 < chars.count && chars[i + 1] == "[") {
        let isImage = c == "!"
        let open = isImage ? i + 1 : i
        var depth = 0, close: Int? = nil
        var j = open
        while j < chars.count {
          if chars[j] == "\\" { j += 2; continue }
          if chars[j] == "[" { depth += 1 }
          if chars[j] == "]" { depth -= 1; if depth == 0 { close = j; break } }
          j += 1
        }
        if let close, close + 1 < chars.count, chars[close + 1] == "(", let end = chars[(close + 1)...].firstIndex(of: ")") {
          var target = String(chars[(close + 2)..<end])
          if let space = target.firstIndex(of: " ") { target = String(target[..<space]) }   // a title after the URL
          if target.hasPrefix("<") && target.hasSuffix(">") { target = String(target.dropFirst().dropLast()) }
          let label = String(chars[(open + 1)..<close])
          flush()
          if isImage {
            emit(label, image: url(target))
          } else {
            var inner = self
            let sub = inner.inline(label, preserve: true, intent: intent)
            self.nextIdentity = inner.nextIdentity
            var linked = sub
            if let u = url(target) {
              var lc = AttributeContainer()
              lc[AttributeScopes.FoundationAttributes.LinkAttribute.self] = u
              linked.mergeAttributes(lc)
            }
            if !style.isEmpty {
              var sc = AttributeContainer()
              sc[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] = style
              linked.mergeAttributes(sc, mergePolicy: .keepCurrent)
              for run in linked.runs {
                let mine = linked[run.range].inlinePresentationIntent ?? []
                linked[run.range].inlinePresentationIntent = mine.union(style)
              }
            }
            out.append(linked)
          }
          i = end + 1
          continue
        }
      }
      // emphasis, strong, strikethrough
      if c == "*" || c == "_" || c == "~" {
        let run = chars[i...].prefix { $0 == c }.count
        let canOpen = i + run < chars.count && chars[i + run] != " " &&
          !(c == "_" && i > 0 && (chars[i - 1].isLetter || chars[i - 1].isNumber))
        if canOpen {
          let n = c == "~" ? (run >= 2 ? 2 : 0) : Swift.min(run, 3)
          if n > 0 {
            let delim = Array(repeating: c, count: n)
            if let end = closing(delim, from: i + n) {
              let kind: InlinePresentationIntent = c == "~" ? .strikethrough
                : n == 1 ? .emphasized : n == 2 ? .stronglyEmphasized : [.emphasized, .stronglyEmphasized]
              flush()
              var inner = self
              let sub = inner.inline(String(chars[(i + n)..<end]), preserve: preserve, intent: intent)
              self.nextIdentity = inner.nextIdentity
              var styled = sub
              let outer = style
              for r in styled.runs {
                let mine = styled[r.range].inlinePresentationIntent ?? []
                styled[r.range].inlinePresentationIntent = mine.union(kind).union(outer)
              }
              out.append(styled)
              i = end + n
              continue
            }
          }
        }
        plain.append(contentsOf: String(repeating: c, count: run))
        i += run
        continue
      }
      plain.append(c)
      i += 1
    }
    flush()
    return out
  }
}

/// -[NSAttributedString initWithMarkdownString:...] (NSPresentationIntent.m).
@_cdecl("_bn_markdown")
public func _bnMarkdown(_ text: NSString, _ syntax: Int, _ language: NSString?, _ base: NSURL?) -> Unmanaged<NSAttributedString>? {
  let options = AttributedString.MarkdownParsingOptions(
    interpretedSyntax: syntax == 1 ? .inlineOnly : syntax == 2 ? .inlineOnlyPreservingWhitespace : .full,
    languageCode: language as String?)
  guard let made = try? AttributedString(markdown: text as String, options: options, baseURL: base as URL?) else { return nil }
  return Unmanaged.passRetained(NSAttributedString(made))
}
