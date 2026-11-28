// Grapheme breaking, Unicode scalar and Character properties, comparison
// under canonical equivalence, case mapping, string views and transcoding,
// against Swift 6.3 on Linux (expected strings made by running the same cases
// there).
func unicodeCases() -> [String] {
  var out: [String] = []
  func add(_ s: String) { out.append(s) }
  // grapheme clusters
  let samples = ["e\u{301}", "🇺🇸🇬🇧", "👨‍👩‍👧‍👦", "👍🏽", "\r\n", "क्षि", "각", "각", "a\u{200D}b", "🏳️‍🌈", "#️⃣", "\u{1F1E6}", "🇦🇧🇨", "ẛ̣", "x\u{308}\u{301}", "\u{0915}\u{094D}\u{0937}", "ऄ\u{903}", "\u{600}a", "😀\u{FE0F}", "\u{1F469}\u{1F3FB}\u{200D}\u{1F9B0}"]
  for s in samples { add("\(s.unicodeScalars.map { String($0.value, radix: 16) }) count=\(s.count) utf16=\(s.utf16.count) utf8=\(s.utf8.count)") }
  // scalar properties
  let scalars: [Unicode.Scalar] = ["A", "a", "ß", "Σ", "ς", "1", "٣", "½", "Ⅻ", " ", "\u{A0}", "\t", "\u{2028}", "😀", "\u{FE0F}", "\u{200D}", "中", "あ", "ア", "ｱ", "Ａ", "€", "©", "\u{301}", "ǅ", "İ", "ﬁ", "\u{E000}", "\u{10FFFF}", "-", "_", "$", "\u{1F1E6}", "#", "©"]
  for u in scalars {
    let p = u.properties
    add("\(String(u.value, radix: 16)) \(p.generalCategory) alpha=\(p.isAlphabetic) up=\(p.isUppercase) low=\(p.isLowercase) ws=\(p.isWhitespace) emoji=\(p.isEmoji) epres=\(p.isEmojiPresentation) num=\(p.numericType.map { "\($0)" } ?? "-") nv=\(p.numericValue.map { "\($0)" } ?? "-") upper=\(p.uppercaseMapping) lower=\(p.lowercaseMapping) title=\(p.titlecaseMapping) ccc=\(p.canonicalCombiningClass.rawValue)")
  }
  // Character properties
  let chars: [Character] = ["a", "Z", "5", "٣", "½", " ", "\n", "\r\n", "😀", "👍🏽", "🇺🇸", "e\u{301}", "$", "€", "!", "_", "中", "\u{A0}", "ǅ", "ß", "#️⃣", "Ⅻ", "\u{2028}"]
  for c in chars {
    add("\(c.unicodeScalars.map { String($0.value, radix: 16) }) letter=\(c.isLetter) num=\(c.isNumber) wn=\(c.wholeNumberValue.map(String.init) ?? "-") hex=\(c.hexDigitValue.map(String.init) ?? "-") ws=\(c.isWhitespace) nl=\(c.isNewline) punct=\(c.isPunctuation) sym=\(c.isSymbol) cur=\(c.isCurrencySymbol) math=\(c.isMathSymbol) up=\(c.isUppercase) low=\(c.isLowercase) cased=\(c.isCased) ascii=\(c.isASCII) asciiv=\(c.asciiValue.map(String.init) ?? "-") \(c.uppercased()) \(c.lowercased())")
  }
  // comparison and normalization equivalence
  add("\("e\u{301}" == "é") \("Å" == "A\u{30A}") \("ﬁ" == "fi") \("K" == "\u{212A}") \(["é", "e", "f", "E", "ê", "Z", "a"].sorted()) \("é" < "f") \("\u{301}e" == "e\u{301}")")
  add("\("café".count) \("café".unicodeScalars.count) \("e\u{301}".hasPrefix("e")) \("é".hasPrefix("e")) \("e\u{301}x".contains("x")) \(Set(["é", "e\u{301}"]).count)")
  // case mapping
  add("\("straße".uppercased()) \("ΣΑΣ".lowercased()) \("İstanbul".lowercased().unicodeScalars.count) \("ﬁx".uppercased()) \("ŉ".uppercased()) \("ΐ".uppercased().unicodeScalars.count)")
  // string views and index conversion
  let s = "a😀é\u{301}🇺🇸z"
  let i = s.firstIndex(of: "z")!
  add("\(s.distance(from: s.startIndex, to: i)) \(i.utf16Offset(in: s)) \(s.utf8.distance(from: s.utf8.startIndex, to: i)) \(s.unicodeScalars.distance(from: s.unicodeScalars.startIndex, to: i)) \(String(s.reversed())) \(s.utf16.map { String($0, radix: 16) }.joined(separator: ","))")
  add("\(String(s.utf16.prefix(3)) as Any) \(String(s.unicodeScalars.prefix(2))) \(Array(s.utf8.prefix(5))) \(s.utf8.count) \(s.utf16.count)")
  var t = "abc"; t.unicodeScalars.append("\u{301}"); t.insert(contentsOf: "XY", at: t.index(after: t.startIndex))
  add("\(t) \(t.count) \(t.unicodeScalars.count) \(t.last!.unicodeScalars.count)")
  // Unicode.Scalar init and transcoding
  add("\(Unicode.Scalar(0xD800) as Any) \(Unicode.Scalar(0x1F600)!) \(Unicode.Scalar(UInt8(65))) \(String(decoding: [0xF0, 0x9F, 0x98, 0x80], as: UTF8.self)) \(String(decoding: [0xC0, 0x80, 0x41], as: UTF8.self).unicodeScalars.map { $0.value }) \(String(decoding: [0xD83D, 0xDE00, 0xD800], as: UTF16.self).unicodeScalars.map { $0.value })")
  add("\(String(validatingCString: [0x61, -1, 0]) as Any) \(UTF8.width("é")) \(UTF16.width("😀")) \("😀".utf16.first!) \(Unicode.Scalar("é").escaped(asASCII: true)) \(Unicode.Scalar("\n").escaped(asASCII: true)) \("a\"\n\u{7}é😀".debugDescription)")
  return out
}

let expected_unibehaviour: [String] = [
  "[\"65\", \"301\"] count=1 utf16=2 utf8=3",
  "[\"1f1fa\", \"1f1f8\", \"1f1ec\", \"1f1e7\"] count=2 utf16=8 utf8=16",
  "[\"1f468\", \"200d\", \"1f469\", \"200d\", \"1f467\", \"200d\", \"1f466\"] count=1 utf16=11 utf8=25",
  "[\"1f44d\", \"1f3fd\"] count=1 utf16=4 utf8=8",
  "[\"d\", \"a\"] count=1 utf16=2 utf8=2",
  "[\"915\", \"94d\", \"937\", \"93f\"] count=1 utf16=4 utf8=12",
  "[\"ac01\"] count=1 utf16=1 utf8=3",
  "[\"1100\", \"1161\", \"11a8\"] count=1 utf16=3 utf8=9",
  "[\"61\", \"200d\", \"62\"] count=2 utf16=3 utf8=5",
  "[\"1f3f3\", \"fe0f\", \"200d\", \"1f308\"] count=1 utf16=6 utf8=14",
  "[\"23\", \"fe0f\", \"20e3\"] count=1 utf16=3 utf8=7",
  "[\"1f1e6\"] count=1 utf16=2 utf8=4",
  "[\"1f1e6\", \"1f1e7\", \"1f1e8\"] count=2 utf16=6 utf8=12",
  "[\"1e9b\", \"323\"] count=1 utf16=2 utf8=5",
  "[\"78\", \"308\", \"301\"] count=1 utf16=3 utf8=5",
  "[\"915\", \"94d\", \"937\"] count=1 utf16=3 utf8=9",
  "[\"904\", \"903\"] count=1 utf16=2 utf8=6",
  "[\"600\", \"61\"] count=1 utf16=2 utf8=3",
  "[\"1f600\", \"fe0f\"] count=1 utf16=3 utf8=7",
  "[\"1f469\", \"1f3fb\", \"200d\", \"1f9b0\"] count=1 utf16=7 utf8=15",
  "41 uppercaseLetter alpha=true up=true low=false ws=false emoji=false epres=false num=- nv=- upper=A lower=a title=A ccc=0",
  "61 lowercaseLetter alpha=true up=false low=true ws=false emoji=false epres=false num=- nv=- upper=A lower=a title=A ccc=0",
  "df lowercaseLetter alpha=true up=false low=true ws=false emoji=false epres=false num=- nv=- upper=SS lower=ß title=Ss ccc=0",
  "3a3 uppercaseLetter alpha=true up=true low=false ws=false emoji=false epres=false num=- nv=- upper=Σ lower=σ title=Σ ccc=0",
  "3c2 lowercaseLetter alpha=true up=false low=true ws=false emoji=false epres=false num=- nv=- upper=Σ lower=ς title=Σ ccc=0",
  "31 decimalNumber alpha=false up=false low=false ws=false emoji=true epres=false num=decimal nv=1.0 upper=1 lower=1 title=1 ccc=0",
  "663 decimalNumber alpha=false up=false low=false ws=false emoji=false epres=false num=decimal nv=3.0 upper=٣ lower=٣ title=٣ ccc=0",
  "bd otherNumber alpha=false up=false low=false ws=false emoji=false epres=false num=numeric nv=0.5 upper=½ lower=½ title=½ ccc=0",
  "216b letterNumber alpha=true up=true low=false ws=false emoji=false epres=false num=numeric nv=12.0 upper=Ⅻ lower=ⅻ title=Ⅻ ccc=0",
  "20 spaceSeparator alpha=false up=false low=false ws=true emoji=false epres=false num=- nv=- upper=  lower=  title=  ccc=0",
  "a0 spaceSeparator alpha=false up=false low=false ws=true emoji=false epres=false num=- nv=- upper=  lower=  title=  ccc=0",
  "9 control alpha=false up=false low=false ws=true emoji=false epres=false num=- nv=- upper=\t lower=\t title=\t ccc=0",
  "2028 lineSeparator alpha=false up=false low=false ws=true emoji=false epres=false num=- nv=- upper=  lower=  title=  ccc=0",
  "1f600 otherSymbol alpha=false up=false low=false ws=false emoji=true epres=true num=- nv=- upper=😀 lower=😀 title=😀 ccc=0",
  "fe0f nonspacingMark alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper=️ lower=️ title=️ ccc=0",
  "200d format alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper=‍ lower=‍ title=‍ ccc=0",
  "4e2d otherLetter alpha=true up=false low=false ws=false emoji=false epres=false num=- nv=- upper=中 lower=中 title=中 ccc=0",
  "3042 otherLetter alpha=true up=false low=false ws=false emoji=false epres=false num=- nv=- upper=あ lower=あ title=あ ccc=0",
  "30a2 otherLetter alpha=true up=false low=false ws=false emoji=false epres=false num=- nv=- upper=ア lower=ア title=ア ccc=0",
  "ff71 otherLetter alpha=true up=false low=false ws=false emoji=false epres=false num=- nv=- upper=ｱ lower=ｱ title=ｱ ccc=0",
  "ff21 uppercaseLetter alpha=true up=true low=false ws=false emoji=false epres=false num=- nv=- upper=Ａ lower=ａ title=Ａ ccc=0",
  "20ac currencySymbol alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper=€ lower=€ title=€ ccc=0",
  "a9 otherSymbol alpha=false up=false low=false ws=false emoji=true epres=false num=- nv=- upper=© lower=© title=© ccc=0",
  "301 nonspacingMark alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper=́ lower=́ title=́ ccc=230",
  "1c5 titlecaseLetter alpha=true up=false low=false ws=false emoji=false epres=false num=- nv=- upper=Ǆ lower=ǆ title=ǅ ccc=0",
  "130 uppercaseLetter alpha=true up=true low=false ws=false emoji=false epres=false num=- nv=- upper=İ lower=i̇ title=İ ccc=0",
  "fb01 lowercaseLetter alpha=true up=false low=true ws=false emoji=false epres=false num=- nv=- upper=FI lower=ﬁ title=Fi ccc=0",
  "e000 privateUse alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper= lower= title= ccc=0",
  "10ffff unassigned alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper=􏿿 lower=􏿿 title=􏿿 ccc=0",
  "2d dashPunctuation alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper=- lower=- title=- ccc=0",
  "5f connectorPunctuation alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper=_ lower=_ title=_ ccc=0",
  "24 currencySymbol alpha=false up=false low=false ws=false emoji=false epres=false num=- nv=- upper=$ lower=$ title=$ ccc=0",
  "1f1e6 otherSymbol alpha=false up=false low=false ws=false emoji=true epres=true num=- nv=- upper=🇦 lower=🇦 title=🇦 ccc=0",
  "23 otherPunctuation alpha=false up=false low=false ws=false emoji=true epres=false num=- nv=- upper=# lower=# title=# ccc=0",
  "a9 otherSymbol alpha=false up=false low=false ws=false emoji=true epres=false num=- nv=- upper=© lower=© title=© ccc=0",
  "[\"61\"] letter=true num=false wn=- hex=10 ws=false nl=false punct=false sym=false cur=false math=false up=false low=true cased=true ascii=true asciiv=97 A a",
  "[\"5a\"] letter=true num=false wn=- hex=- ws=false nl=false punct=false sym=false cur=false math=false up=true low=false cased=true ascii=true asciiv=90 Z z",
  "[\"35\"] letter=false num=true wn=5 hex=5 ws=false nl=false punct=false sym=false cur=false math=false up=false low=false cased=false ascii=true asciiv=53 5 5",
  "[\"663\"] letter=false num=true wn=3 hex=- ws=false nl=false punct=false sym=false cur=false math=false up=false low=false cased=false ascii=false asciiv=- ٣ ٣",
  "[\"bd\"] letter=false num=true wn=- hex=- ws=false nl=false punct=false sym=false cur=false math=false up=false low=false cased=false ascii=false asciiv=- ½ ½",
  "[\"20\"] letter=false num=false wn=- hex=- ws=true nl=false punct=false sym=false cur=false math=false up=false low=false cased=false ascii=true asciiv=32    ",
  "[\"a\"] letter=false num=false wn=- hex=- ws=true nl=true punct=false sym=false cur=false math=false up=false low=false cased=false ascii=true asciiv=10 \n \n",
  "[\"d\", \"a\"] letter=false num=false wn=- hex=- ws=true nl=true punct=false sym=false cur=false math=false up=false low=false cased=false ascii=true asciiv=10 \r\n \r\n",
  "[\"1f600\"] letter=false num=false wn=- hex=- ws=false nl=false punct=false sym=true cur=false math=false up=false low=false cased=false ascii=false asciiv=- 😀 😀",
  "[\"1f44d\", \"1f3fd\"] letter=false num=false wn=- hex=- ws=false nl=false punct=false sym=true cur=false math=false up=false low=false cased=false ascii=false asciiv=- 👍🏽 👍🏽",
  "[\"1f1fa\", \"1f1f8\"] letter=false num=false wn=- hex=- ws=false nl=false punct=false sym=true cur=false math=false up=false low=false cased=false ascii=false asciiv=- 🇺🇸 🇺🇸",
  "[\"65\", \"301\"] letter=true num=false wn=- hex=- ws=false nl=false punct=false sym=false cur=false math=false up=false low=true cased=true ascii=false asciiv=- É é",
  "[\"24\"] letter=false num=false wn=- hex=- ws=false nl=false punct=false sym=true cur=true math=false up=false low=false cased=false ascii=true asciiv=36 $ $",
  "[\"20ac\"] letter=false num=false wn=- hex=- ws=false nl=false punct=false sym=true cur=true math=false up=false low=false cased=false ascii=false asciiv=- € €",
  "[\"21\"] letter=false num=false wn=- hex=- ws=false nl=false punct=true sym=false cur=false math=false up=false low=false cased=false ascii=true asciiv=33 ! !",
  "[\"5f\"] letter=false num=false wn=- hex=- ws=false nl=false punct=true sym=false cur=false math=false up=false low=false cased=false ascii=true asciiv=95 _ _",
  "[\"4e2d\"] letter=true num=false wn=- hex=- ws=false nl=false punct=false sym=false cur=false math=false up=false low=false cased=false ascii=false asciiv=- 中 中",
  "[\"a0\"] letter=false num=false wn=- hex=- ws=true nl=false punct=false sym=false cur=false math=false up=false low=false cased=false ascii=false asciiv=-    ",
  "[\"1c5\"] letter=true num=false wn=- hex=- ws=false nl=false punct=false sym=false cur=false math=false up=false low=false cased=true ascii=false asciiv=- Ǆ ǆ",
  "[\"df\"] letter=true num=false wn=- hex=- ws=false nl=false punct=false sym=false cur=false math=false up=false low=true cased=true ascii=false asciiv=- SS ß",
  "[\"23\", \"fe0f\", \"20e3\"] letter=false num=false wn=- hex=- ws=false nl=false punct=true sym=false cur=false math=false up=false low=false cased=false ascii=false asciiv=- #️⃣ #️⃣",
  "[\"216b\"] letter=true num=true wn=12 hex=- ws=false nl=false punct=false sym=false cur=false math=false up=true low=false cased=true ascii=false asciiv=- Ⅻ ⅻ",
  "[\"2028\"] letter=false num=false wn=- hex=- ws=true nl=true punct=false sym=false cur=false math=false up=false low=false cased=false ascii=false asciiv=-    ",
  "true true false true [\"E\", \"Z\", \"a\", \"e\", \"f\", \"é\", \"ê\"] false false",
  "4 4 false false true 1",
  "STRASSE σασ 9 FIX ʼN 3",
  "4 9 17 6 z🇺🇸é́😀a 61,d83d,de00,e9,301,d83c,ddfa,d83c,ddf8,7a",
  "Optional(\"a😀\") a😀 [97, 240, 159, 152, 128] 18 10",
  "aXYbć 5 6 2",
  "nil 😀 A 😀 [65533, 65533, 65] [128512, 65533]",
  "nil 2 2 55357 \\u{00E9} \\n \"a\\\"\\n\\u{07}é😀\"",
]

@_silgen_name("swl_unibehaviour_all") public func unibehaviourAll() -> Int {
  let got = unicodeCases()
  if got.count != expected_unibehaviour.count {
    print("unibehaviour: \(got.count) cases, \(expected_unibehaviour.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expected_unibehaviour).enumerated() where g != e {
    print("unibehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
