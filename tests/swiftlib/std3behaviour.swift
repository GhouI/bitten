// The standard library's text and chance: every Unicode scalar's properties,
// random numbers from a generator with a known sequence, text in any
// encoding, dynamic functions and their replacements, descriptions of
// dictionary views, against Swift 6.3 on Linux (expected strings made by
// running the same cases there).
struct Known: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
/// A sum of all scalars a property holds for, and how many there are.
func held(_ p: (Unicode.Scalar.Properties) -> Bool) -> String {
  var n = 0, sum: UInt64 = 0
  for v in (0 as UInt32)...0x10FFFF {
    guard let s = Unicode.Scalar(v), p(s.properties) else { continue }
    n += 1
    sum = (sum &* 31) &+ UInt64(v)
  }
  return "\(n):\(sum)"
}
func weighed(_ p: (Unicode.Scalar.Properties) -> Int) -> UInt64 {
  var sum: UInt64 = 0
  for v in (0 as UInt32)...0x10FFFF {
    guard let s = Unicode.Scalar(v) else { continue }
    sum = (sum &* 31) &+ UInt64(truncatingIfNeeded: p(s.properties))
  }
  return sum
}
func random<T: BinaryFloatingPoint>(_ r: Range<T>, _ g: inout Known) -> T where T.RawSignificand: FixedWidthInteger { return T.random(in: r, using: &g) }

dynamic func greeting(_ n: Int) -> String { return "first \(n)" }
struct Box { dynamic var size: Int { return 3 } }
@_dynamicReplacement(for: greeting(_:)) func newGreeting(_ n: Int) -> String { return "second, was " + greeting(n + 1) }
extension Box { @_dynamicReplacement(for: size) var newSize: Int { return size * 10 } }

func std3Cases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  let all: [(String, (Unicode.Scalar.Properties) -> Bool)] = [
    ("bidiControl", { $0.isBidiControl }), ("ignorable", { $0.isDefaultIgnorableCodePoint }), ("deprecated", { $0.isDeprecated }),
    ("diacritic", { $0.isDiacritic }), ("extender", { $0.isExtender }), ("exclusion", { $0.isFullCompositionExclusion }),
    ("graphemeBase", { $0.isGraphemeBase }), ("graphemeExtend", { $0.isGraphemeExtend }), ("idContinue", { $0.isIDContinue }),
    ("idStart", { $0.isIDStart }), ("ideographic", { $0.isIdeographic }), ("idsBinary", { $0.isIDSBinaryOperator }),
    ("idsTrinary", { $0.isIDSTrinaryOperator }), ("join", { $0.isJoinControl }), ("logical", { $0.isLogicalOrderException }),
    ("patternSyntax", { $0.isPatternSyntax }), ("patternSpace", { $0.isPatternWhitespace }), ("quotation", { $0.isQuotationMark }),
    ("radical", { $0.isRadical }), ("sentence", { $0.isSentenceTerminal }), ("dotted", { $0.isSoftDotted }),
    ("terminal", { $0.isTerminalPunctuation }), ("unified", { $0.isUnifiedIdeograph }), ("variation", { $0.isVariationSelector }),
    ("xidContinue", { $0.isXIDContinue }), ("xidStart", { $0.isXIDStart }), ("caseIgnorable", { $0.isCaseIgnorable }),
    ("dash", { $0.isDash }), ("folded", { $0.changesWhenCaseFolded }), ("titlecased", { $0.changesWhenTitlecased }),
    ("nfkc", { $0.changesWhenNFKCCaseFolded }), ("mirrored", { $0.isBidiMirrored }), ("modifierBase", { $0.isEmojiModifierBase }),
    ("alphabetic", { $0.isAlphabetic }), ("lowercase", { $0.isLowercase }), ("uppercase", { $0.isUppercase }),
    ("cased", { $0.isCased }), ("math", { $0.isMath }), ("whitespace", { $0.isWhitespace }), ("emoji", { $0.isEmoji }),
    ("presentation", { $0.isEmojiPresentation }), ("hex", { $0.isHexDigit }), ("noncharacter", { $0.isNoncharacterCodePoint })]
  for (name, p) in all { add("\(name) \(held(p))") }
  add("age \(weighed { ($0.age?.major ?? 0) * 16 + ($0.age?.minor ?? 0) }) \(("€" as Unicode.Scalar).properties.age!)")
  add("combining \(weighed { Int($0.canonicalCombiningClass.rawValue) }) \(("\u{301}" as Unicode.Scalar).properties.canonicalCombiningClass == .above)")

  var g = Known(state: 42)
  add("\((0..<6).map { _ in Double.random(in: 0..<1, using: &g) })")
  add("\((0..<6).map { _ in Double.random(in: -5...12.5, using: &g) }) \((0..<4).map { _ in Float.random(in: 1..<2, using: &g) }) \((0..<4).map { _ in Float.random(in: 0...3, using: &g) })")
  add("\((0..<8).map { _ in Int.random(in: 0..<100, using: &g) }) \((0..<4).map { _ in Int8.random(in: .min ... .max, using: &g) }) \((0..<4).map { _ in UInt16.random(in: 5...7, using: &g) }) \(Int128.random(in: 0..<1 << 100, using: &g))")
  add("\(random(0.5..<0.75 as Range<Float>, &g)) \(random(0..<1e300, &g)) \(Bool.random(using: &g)) \([1, 2, 3, 4, 5].shuffled(using: &g)) \([1, 2, 3].randomElement(using: &g)!) \(Double.random(in: 7...7, using: &g))")

  let t = "né€😀"
  t.withCString(encodedAs: UTF16.self) { p in add("\((0..<6).map { p[$0] }) \(String(decodingCString: p, as: UTF16.self))") }
  t.withCString(encodedAs: UTF8.self) { p in add("\(String(decodingCString: p, as: UTF8.self) == t) \(String(cString: p))") }
  t.dropFirst().withCString(encodedAs: UTF32.self) { p in add("\((0..<4).map { p[$0] }) \(String(decodingCString: p, as: UTF32.self))") }
  func made<S: StringProtocol>(_: S.Type) -> [S] { return [S(decoding: [104, 105] as [UInt8], as: UTF8.self), S(decoding: [0x20AC] as [UInt16], as: UTF16.self)] }
  add("\(made(String.self)) \(made(Substring.self))")
  add("\(Double("1.5x".dropLast()) as Any) \(Float("abc".dropFirst()) as Any) \(Double("  1") as Any)")
  let u = "a€b"[...].unicodeScalars; var i = u.startIndex; u.formIndex(after: &i); u.formIndex(after: &i); u.formIndex(before: &i); add("\(u[i])")

  add("\(greeting(1)) \(Box().size) \(greeting(5))")
  let d = ["k": 1]
  add("\(d.keys) \(d.values) \(String(reflecting: d.keys)) \(String(reflecting: d.values))")
  let s: Set = [1, 1, 2]; add("\(s.count) \(Set(arrayLiteral: 3, 3, 4, 5).count)")
  add("\(ObjectIdentifier(Int.self).debugDescription.hasPrefix("ObjectIdentifier(0x"))")
  let raw = UnsafeRawPointer(bitPattern: 0x1f0)!, none: UnsafeMutablePointer<Int>? = nil
  add("\(raw) \(OpaquePointer(raw)) \(raw.assumingMemoryBound(to: Int.self)) \(none as Any) \(Mirror(reflecting: raw).children.map { "\($0.label!)=\($0.value)" })")
  add("\(UnsafeRawBufferPointer(start: raw, count: 3)) \(UnsafeBufferPointer<Int>(start: nil, count: 0)) \(UnsafeMutableBufferPointer(start: UnsafeMutablePointer<Int>(bitPattern: 64), count: 2))")
  return out
}

let expected_std3behaviour: [String] = [
  "bidiControl 12:9795486244936548657",
  "ignorable 4174:16150606619860487237",
  "deprecated 15:6689450282499920624",
  "diacritic 1247:15384936517068031889",
  "extender 62:11748083845005817706",
  "exclusion 1120:4446783341749123676",
  "graphemeBase 157494:9897826195044075725",
  "graphemeExtend 2232:2482721124330915685",
  "idContinue 149240:13082418918258098281",
  "idStart 145916:14540614262676841813",
  "ideographic 110943:11416790034613048645",
  "idsBinary 13:8744552703441586537",
  "idsTrinary 2:392769",
  "join 2:262529",
  "logical 19:5020297975102834965",
  "patternSyntax 2760:5807945217283685703",
  "patternSpace 11:7650775586339378",
  "quotation 30:10057548859570924220",
  "radical 329:18203661405531135301",
  "sentence 170:11615101273974821148",
  "dotted 50:3137549853084075533",
  "terminal 291:9037351522978027345",
  "unified 101996:2625973317537483061",
  "variation 260:7151629311712812867",
  "xidContinue 149221:4553610154556842620",
  "xidStart 145893:5430994849315435563",
  "caseIgnorable 2794:1385848725854237330",
  "dash 31:13806944699587427310",
  "folded 1561:13603874277719552013",
  "titlecased 1507:4213058364413381104",
  "nfkc 10583:5303493793392251454",
  "mirrored 554:10373938109269506583",
  "modifierBase 134:1398985591922648126",
  "alphabetic 147421:14600446254399819668",
  "lowercase 2595:14189358803546131683",
  "uppercase 2006:9519410827439425175",
  "cased 4632:10176047925025991734",
  "math 2322:10370003838420206544",
  "whitespace 25:6683082541612398426",
  "emoji 1438:5433589035705776454",
  "presentation 1219:16994931855390697879",
  "hex 44:16900360748747731926",
  "noncharacter 66:3875936359484650977",
  "age 5285255899713005673 (major: 2, minor: 1)",
  "combining 517364632335681425 true",
  "[0.7248717246943267, 0.49648461193240256, 0.575114762524189, 0.9025874404097629, 0.8857851704243542, 0.13110076729830733]",
  "[-1.1779091100367736, 9.011057842486311, 0.9487931810478623, 5.82343616123236, -1.4142179435214284, 3.6273107514071175] [1.2432693, 1.9274554, 1.9045236, 1.4851676] [2.8519926, 2.8886545, 0.8514594, 0.48572016]",
  "[95, 7, 59, 61, 7, 27, 74, 78] [7, 67, 117, 94] [7, 6, 7, 6] 337262027630592283499485888271",
  "0.52868366 3.4834885361395654e+299 true [1, 3, 5, 2, 4] 1 7.0",
  "[110, 233, 8364, 55357, 56832, 0] né€😀",
  "true né€😀",
  "[233, 8364, 128512, 0] é€😀",
  "[\"hi\", \"€\"] [\"hi\", \"€\"]",
  "Optional(1.5) nil nil",
  "€",
  "second, was first 2 30 second, was first 6",
  "[\"k\"] [1] Dictionary.Keys([\"k\"]) Dictionary.Values([1])",
  "2 3",
  "true",
  "0x00000000000001f0 0x00000000000001f0 0x00000000000001f0 nil [\"pointerValue=496\"]",
  "UnsafeRawBufferPointer(start: 0x00000000000001f0, count: 3) UnsafeBufferPointer(start: nil, count: 0) UnsafeMutableBufferPointer(start: 0x0000000000000040, count: 2)",
]

@_silgen_name("swl_std3behaviour_all") public func stdlibAll() -> Int {
  let got = std3Cases()
  if got.count != expected_std3behaviour.count {
    print("std3behaviour: \(got.count) cases, \(expected_std3behaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_std3behaviour).enumerated() where g != e {
    print("std3behaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
