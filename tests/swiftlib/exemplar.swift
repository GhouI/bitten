// Locale.exemplarCharacterSet: the characters a language is written with
// (CLDR's standard exemplars with case mappings, from the toolchain's ICU).
import Foundation

@_silgen_name("swl_exemplar_all") public func exemplarAll() -> Int {
  var bad = 0
  func check(_ id: String, has: String, lacks: String) {
    guard let set = Locale(identifier: id).exemplarCharacterSet else { print("exemplar \(id): nil"); bad += 1; return }
    for s in has.unicodeScalars where !set.contains(s) { print("exemplar \(id): lacks \(s)"); bad += 1 }
    for s in lacks.unicodeScalars where set.contains(s) { print("exemplar \(id): has \(s)"); bad += 1 }
  }
  check("en_US", has: "abcxyzABCXYZ", lacks: "éß1 ")
  check("de_DE", has: "äöüßÄÖÜ", lacks: "éñ")
  check("fr_FR", has: "éèçœÉÇŒàÀ", lacks: "ñß")
  check("es", has: "ñÑáé", lacks: "ßç")
  check("ja_JP", has: "あアー日本語", lacks: "aA")
  check("ru_RU", has: "абвяАЯё", lacks: "a")
  check("sr_Latn_RS", has: "čćšžđ", lacks: "љ")
  check("sr_RS", has: "љњђ", lacks: "č")
  check("el_GR", has: "αβγΩ", lacks: "a")
  if Locale(identifier: "xx").exemplarCharacterSet != nil { print("exemplar xx: not nil"); bad += 1 }
  return bad
}
