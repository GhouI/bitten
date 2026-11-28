// RegexBuilder: regexes written as Swift values. Components build the same
// trees as regex literals (see _StringProcessing), through _RegexFactory.
@_exported import _StringProcessing

public func makeFactory() -> _RegexFactory { return _RegexFactory() }

@resultBuilder
public enum RegexComponentBuilder {
  public static func buildExpression<R: RegexComponent>(_ r: R) -> R { return r }
  public static func buildPartialBlock<R: RegexComponent>(first: R) -> Regex<R.RegexOutput> { return first.regex }
  public static func buildPartialBlock<R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<Substring> where R0.RegexOutput == Substring, R1.RegexOutput == Substring
  {
    return makeFactory().accumulate(accumulated, next)
  }
  // Captures accumulate: (Substring, A...) then (Substring, B...) is
  // (Substring, A..., B...), up to six captures.
  public static func buildPartialBlock<B0, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, B0)> where R0.RegexOutput == Substring, R1.RegexOutput == (Substring, B0)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<B0, B1, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, B0, B1)> where R0.RegexOutput == Substring, R1.RegexOutput == (Substring, B0, B1)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<B0, B1, B2, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, B0, B1, B2)> where R0.RegexOutput == Substring, R1.RegexOutput == (Substring, B0, B1, B2)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<B0, B1, B2, B3, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, B0, B1, B2, B3)> where R0.RegexOutput == Substring, R1.RegexOutput == (Substring, B0, B1, B2, B3)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<B0, B1, B2, B3, B4, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, B0, B1, B2, B3, B4)> where R0.RegexOutput == Substring, R1.RegexOutput == (Substring, B0, B1, B2, B3, B4)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<B0, B1, B2, B3, B4, B5, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, B0, B1, B2, B3, B4, B5)> where R0.RegexOutput == Substring, R1.RegexOutput == (Substring, B0, B1, B2, B3, B4, B5)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0)> where R0.RegexOutput == (Substring, A0), R1.RegexOutput == Substring
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, B0, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, B0)> where R0.RegexOutput == (Substring, A0), R1.RegexOutput == (Substring, B0)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, B0, B1, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, B0, B1)> where R0.RegexOutput == (Substring, A0), R1.RegexOutput == (Substring, B0, B1)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, B0, B1, B2, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, B0, B1, B2)> where R0.RegexOutput == (Substring, A0), R1.RegexOutput == (Substring, B0, B1, B2)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, B0, B1, B2, B3, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, B0, B1, B2, B3)> where R0.RegexOutput == (Substring, A0), R1.RegexOutput == (Substring, B0, B1, B2, B3)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, B0, B1, B2, B3, B4, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, B0, B1, B2, B3, B4)> where R0.RegexOutput == (Substring, A0), R1.RegexOutput == (Substring, B0, B1, B2, B3, B4)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1)> where R0.RegexOutput == (Substring, A0, A1), R1.RegexOutput == Substring
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, B0, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, B0)> where R0.RegexOutput == (Substring, A0, A1), R1.RegexOutput == (Substring, B0)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, B0, B1, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, B0, B1)> where R0.RegexOutput == (Substring, A0, A1), R1.RegexOutput == (Substring, B0, B1)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, B0, B1, B2, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, B0, B1, B2)> where R0.RegexOutput == (Substring, A0, A1), R1.RegexOutput == (Substring, B0, B1, B2)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, B0, B1, B2, B3, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, B0, B1, B2, B3)> where R0.RegexOutput == (Substring, A0, A1), R1.RegexOutput == (Substring, B0, B1, B2, B3)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2)> where R0.RegexOutput == (Substring, A0, A1, A2), R1.RegexOutput == Substring
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, B0, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, B0)> where R0.RegexOutput == (Substring, A0, A1, A2), R1.RegexOutput == (Substring, B0)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, B0, B1, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, B0, B1)> where R0.RegexOutput == (Substring, A0, A1, A2), R1.RegexOutput == (Substring, B0, B1)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, B0, B1, B2, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, B0, B1, B2)> where R0.RegexOutput == (Substring, A0, A1, A2), R1.RegexOutput == (Substring, B0, B1, B2)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, A3, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, A3)> where R0.RegexOutput == (Substring, A0, A1, A2, A3), R1.RegexOutput == Substring
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, A3, B0, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, A3, B0)> where R0.RegexOutput == (Substring, A0, A1, A2, A3), R1.RegexOutput == (Substring, B0)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, A3, B0, B1, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, A3, B0, B1)> where R0.RegexOutput == (Substring, A0, A1, A2, A3), R1.RegexOutput == (Substring, B0, B1)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, A3, A4, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, A3, A4)> where R0.RegexOutput == (Substring, A0, A1, A2, A3, A4), R1.RegexOutput == Substring
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, A3, A4, B0, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, A3, A4, B0)> where R0.RegexOutput == (Substring, A0, A1, A2, A3, A4), R1.RegexOutput == (Substring, B0)
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildPartialBlock<A0, A1, A2, A3, A4, A5, R0: RegexComponent, R1: RegexComponent>(accumulated: R0, next: R1)
    -> Regex<(Substring, A0, A1, A2, A3, A4, A5)> where R0.RegexOutput == (Substring, A0, A1, A2, A3, A4, A5), R1.RegexOutput == Substring
  {
    return makeFactory().accumulate(accumulated, next)
  }
  public static func buildBlock() -> Regex<Substring> { return "".regex }
  public static func buildOptional<R: RegexComponent>(_ component: R?) -> Regex<Substring> where R.RegexOutput == Substring {
    return component?.regex ?? "".regex
  }
  public static func buildEither<R: RegexComponent>(first component: R) -> Regex<R.RegexOutput> { return component.regex }
  public static func buildEither<R: RegexComponent>(second component: R) -> Regex<R.RegexOutput> { return component.regex }
  public static func buildLimitedAvailability<R: RegexComponent>(_ component: R) -> Regex<R.RegexOutput> { return component.regex }
}

extension Regex {
  public init<R: RegexComponent>(@RegexComponentBuilder _ content: () -> R) where R.RegexOutput == Output {
    self = content().regex
  }
}

public struct Capture<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init(_ regex: Regex<Output>) { self.regex = regex }
  public init<R: RegexComponent, W>(_ component: R) where Output == (Substring, W), R.RegexOutput == W {
    self.init(makeFactory().capture(component))
  }
  public init<R: RegexComponent, W>(@RegexComponentBuilder _ component: () -> R)
    where Output == (Substring, W), R.RegexOutput == W
  {
    self.init(makeFactory().capture(component()))
  }
}

public struct One<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init<R: RegexComponent>(_ component: R) where R.RegexOutput == Output { regex = component.regex }
}

public struct OneOrMore<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init<R: RegexComponent>(_ component: R) where Output == Substring { regex = makeFactory().oneOrMore(component) }
  public init<R: RegexComponent>(@RegexComponentBuilder _ component: () -> R) where Output == Substring {
    regex = makeFactory().oneOrMore(component())
  }
}

public struct ZeroOrMore<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init<R: RegexComponent>(_ component: R) where Output == Substring { regex = makeFactory().zeroOrMore(component) }
  public init<R: RegexComponent>(@RegexComponentBuilder _ component: () -> R) where Output == Substring {
    regex = makeFactory().zeroOrMore(component())
  }
}

public struct Optionally<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init<R: RegexComponent>(_ component: R) where Output == Substring { regex = makeFactory().optionally(component) }
  public init<R: RegexComponent>(@RegexComponentBuilder _ component: () -> R) where Output == Substring {
    regex = makeFactory().optionally(component())
  }
}

public struct Repeat<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init<R: RegexComponent>(_ component: R, count: Int) where Output == Substring {
    regex = makeFactory().repeating(component, min: count, max: count)
  }
  public init<R: RegexComponent>(_ component: R, _ range: ClosedRange<Int>) where Output == Substring {
    regex = makeFactory().repeating(component, min: range.lowerBound, max: range.upperBound)
  }
}

extension StringProtocol where SubSequence == Substring {
  /// Split at each occurrence of a string.
  public func split(separator: String, maxSplits: Int = .max, omittingEmptySubsequences: Bool = true) -> [Substring] {
    let whole = self[...]
    guard !separator.isEmpty else { return [whole] }
    var out: [Substring] = []
    var start = whole.startIndex
    var i = whole.startIndex
    let sep = Array(separator)
    while i < whole.endIndex, out.count < maxSplits {
      var j = i, k = 0
      while k < sep.count, j < whole.endIndex, whole[j] == sep[k] {
        j = whole.index(after: j)
        k += 1
      }
      if k == sep.count {
        let piece = whole[start..<i]
        if !(omittingEmptySubsequences && piece.isEmpty) { out.append(piece) }
        start = j
        i = j
      } else {
        i = whole.index(after: i)
      }
    }
    let last = whole[start..<whole.endIndex]
    if !(omittingEmptySubsequences && last.isEmpty) { out.append(last) }
    return out
  }
}

// ---- repetition behaviour ----

public struct RegexRepetitionBehavior: Hashable, Sendable {
  internal let code: Int
  public static var eager: RegexRepetitionBehavior { .init(code: 0) }
  public static var reluctant: RegexRepetitionBehavior { .init(code: 1) }
  public static var possessive: RegexRepetitionBehavior { .init(code: 2) }
}

extension OneOrMore {
  public init<R: RegexComponent>(_ component: R, _ behavior: RegexRepetitionBehavior?) where Output == Substring {
    regex = makeFactory().repeating(component, min: 1, max: nil, behavior: behavior?.code ?? 0)
  }
  public init<R: RegexComponent>(_ behavior: RegexRepetitionBehavior?, @RegexComponentBuilder _ component: () -> R) where Output == Substring {
    regex = makeFactory().repeating(component(), min: 1, max: nil, behavior: behavior?.code ?? 0)
  }
}
extension ZeroOrMore {
  public init<R: RegexComponent>(_ component: R, _ behavior: RegexRepetitionBehavior?) where Output == Substring {
    regex = makeFactory().repeating(component, min: 0, max: nil, behavior: behavior?.code ?? 0)
  }
  public init<R: RegexComponent>(_ behavior: RegexRepetitionBehavior?, @RegexComponentBuilder _ component: () -> R) where Output == Substring {
    regex = makeFactory().repeating(component(), min: 0, max: nil, behavior: behavior?.code ?? 0)
  }
}
extension Optionally {
  public init<R: RegexComponent>(_ component: R, _ behavior: RegexRepetitionBehavior?) where Output == Substring {
    regex = makeFactory().repeating(component, min: 0, max: 1, behavior: behavior?.code ?? 0)
  }
}
extension Repeat {
  public init<R: RegexComponent>(count: Int, @RegexComponentBuilder _ component: () -> R) where Output == Substring {
    regex = makeFactory().repeating(component(), min: count, max: count)
  }
  public init<R: RegexComponent>(_ component: R, _ range: ClosedRange<Int>, _ behavior: RegexRepetitionBehavior?) where Output == Substring {
    regex = makeFactory().repeating(component, min: range.lowerBound, max: range.upperBound, behavior: behavior?.code ?? 0)
  }
  public init<R: RegexComponent>(_ range: ClosedRange<Int>, @RegexComponentBuilder _ component: () -> R) where Output == Substring {
    regex = makeFactory().repeating(component(), min: range.lowerBound, max: range.upperBound)
  }
  public init<R: RegexComponent>(_ component: R, _ range: PartialRangeFrom<Int>) where Output == Substring {
    regex = makeFactory().repeating(component, min: range.lowerBound, max: nil)
  }
  public init<R: RegexComponent>(_ component: R, _ range: PartialRangeThrough<Int>) where Output == Substring {
    regex = makeFactory().repeating(component, min: 0, max: range.upperBound)
  }
}

// ---- alternatives ----

@resultBuilder
public enum AlternationBuilder {
  public static func buildPartialBlock<R: RegexComponent>(first: R) -> [Regex<Substring>] where R.RegexOutput == Substring {
    return [first.regex]
  }
  public static func buildPartialBlock<R: RegexComponent>(accumulated: [Regex<Substring>], next: R) -> [Regex<Substring>]
    where R.RegexOutput == Substring { return accumulated + [next.regex] }
  public static func buildExpression<R: RegexComponent>(_ r: R) -> R { return r }
}

/// The first of the alternatives that matches.
public struct ChoiceOf<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init(@AlternationBuilder _ builder: () -> [Regex<Substring>]) where Output == Substring {
    regex = makeFactory().choice(builder())
  }
}

// ---- lookahead and anchors ----

public struct Lookahead<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init<R: RegexComponent>(_ component: R) where R.RegexOutput == Output {
    regex = makeFactory().lookahead(component, negated: false)
  }
  public init<R: RegexComponent>(@RegexComponentBuilder _ component: () -> R) where R.RegexOutput == Output {
    regex = makeFactory().lookahead(component(), negated: false)
  }
}
public struct NegativeLookahead<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init<R: RegexComponent>(_ component: R) where Output == Substring {
    regex = makeFactory().lookahead(component, negated: true)
  }
  public init<R: RegexComponent>(@RegexComponentBuilder _ component: () -> R) where Output == Substring {
    regex = makeFactory().lookahead(component(), negated: true)
  }
}

public struct Anchor: RegexComponent, Sendable {
  internal let kind: Int
  public var regex: Regex<Substring> { return makeFactory().anchor(kind) }
  public static var startOfSubject: Anchor { .init(kind: 0) }
  public static var endOfSubject: Anchor { .init(kind: 1) }
  public static var endOfSubjectBeforeNewline: Anchor { .init(kind: 2) }
  public static var startOfLine: Anchor { .init(kind: 3) }
  public static var endOfLine: Anchor { .init(kind: 4) }
  public static var wordBoundary: Anchor { .init(kind: 5) }
  public static var textSegmentBoundary: Anchor { .init(kind: 7) }
  public static var firstMatchingPositionInSubject: Anchor { .init(kind: 7) }
  public var inverted: Anchor { return kind == 5 ? .init(kind: 6) : kind == 6 ? .init(kind: 5) : self }
}

// ---- references and value captures ----

internal final class _ReferenceBox: @unchecked Sendable {}

/// A capture found again by name: `Capture(as: ref) { ... }`, then
/// `match[ref]`, or used as a component to match the same text again.
public struct Reference<Capture>: RegexComponent, @unchecked Sendable {
  internal let box = _ReferenceBox()
  internal var tag: Int { return Int(bitPattern: UInt(bitPattern: ObjectIdentifier(box).hashValue)) }
  public init(_ captureType: Capture.Type = Capture.self) {}
  public var regex: Regex<Capture> {
    return unsafeBitCast(makeFactory().referenced(tag: tag), to: Regex<Capture>.self)
  }
}

extension Regex.Match {
  public subscript<Capture>(_ reference: Reference<Capture>) -> Capture {
    guard let v = _bittenReferenced(reference.tag) else { fatalError("Reference \(reference) was not captured") }
    if let c = v as? Capture { return c }
    fatalError("Reference's capture is \(type(of: v)), not \(Capture.self)")
  }
}

extension Capture {
  public init<R: RegexComponent, W>(_ component: R, as reference: Reference<W>) where Output == (Substring, W) {
    self.init(makeFactory().tagged(makeFactory().capture(component) as Regex<(Substring, W)>, tag: reference.tag))
  }
  public init<R: RegexComponent, W>(as reference: Reference<W>, @RegexComponentBuilder _ component: () -> R)
    where Output == (Substring, W)
  {
    self.init(makeFactory().tagged(makeFactory().capture(component()) as Regex<(Substring, W)>, tag: reference.tag))
  }
  /// The capture's value is made from its text.
  public init<R: RegexComponent, NewCapture>(_ component: R, transform: @escaping (Substring) throws -> NewCapture)
    where Output == (Substring, NewCapture)
  {
    self.init(makeFactory().capture(component) { try? transform($0) })
  }
  public init<R: RegexComponent, NewCapture>(@RegexComponentBuilder _ component: () -> R,
                                             transform: @escaping (Substring) throws -> NewCapture)
    where Output == (Substring, NewCapture)
  {
    self.init(makeFactory().capture(component()) { try? transform($0) })
  }
  public init<R: RegexComponent, NewCapture>(as reference: Reference<NewCapture>, @RegexComponentBuilder _ component: () -> R,
                                             transform: @escaping (Substring) throws -> NewCapture)
    where Output == (Substring, NewCapture)
  {
    let captured: Regex<(Substring, NewCapture)> = makeFactory().capture(component()) { try? transform($0) }
    self.init(makeFactory().tagged(captured, tag: reference.tag))
  }
}

/// A capture whose transform may reject the match (nil fails it).
public struct TryCapture<Output>: RegexComponent {
  public let regex: Regex<Output>
  public init<R: RegexComponent, NewCapture>(_ component: R, transform: @escaping (Substring) throws -> NewCapture?)
    where Output == (Substring, NewCapture)
  {
    regex = makeFactory().capture(component) { (try? transform($0)) ?? nil }
  }
  public init<R: RegexComponent, NewCapture>(@RegexComponentBuilder _ component: () -> R,
                                             transform: @escaping (Substring) throws -> NewCapture?)
    where Output == (Substring, NewCapture)
  {
    regex = makeFactory().capture(component()) { (try? transform($0)) ?? nil }
  }
}
