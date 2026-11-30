// PersonNameComponents: encoding as the toolchain encodes it (the six
// parts, not the phonetic name); the styles as Apple documents them (short
// the nickname or given name, medium given and family, long every part,
// abbreviated the initials; Han/kana/Hangul family name first); parsing.
import Foundation

@_silgen_name("swl_pncomp_all") public func pncompAll() -> Int {
  var bad = 0
  func check(_ got: String, _ want: String, _ what: String) {
    if got != want { print("pncomp \(what): \(got.debugDescription), want \(want.debugDescription)"); bad += 1 }
  }
  var ada = PersonNameComponents(namePrefix: "Dr.", givenName: "Ada", middleName: "King", familyName: "Lovelace",
                                 nameSuffix: "Jr.", nickname: "Addie")
  var ph = PersonNameComponents()
  ph.givenName = "エイダ"
  ada.phoneticRepresentation = ph
  let e = JSONEncoder()
  e.outputFormatting = .sortedKeys
  check(String(decoding: try! e.encode(ada), as: UTF8.self),
        #"{"familyName":"Lovelace","givenName":"Ada","middleName":"King","namePrefix":"Dr.","nameSuffix":"Jr.","nickname":"Addie"}"#,
        "encode")
  check(String(decoding: try! e.encode(PersonNameComponents()), as: UTF8.self), "{}", "encode empty")
  let back = try! JSONDecoder().decode(PersonNameComponents.self, from: Data(#"{"givenName":"X","familyName":"Y"}"#.utf8))
  check("\(back.givenName ?? "-") \(back.familyName ?? "-") \(back.middleName ?? "-")", "X Y -", "decode")
  check("\(ada == ada) \(ada == PersonNameComponents()) \(ada.phoneticRepresentation?.givenName ?? "-")", "true false エイダ", "equality")

  let f = PersonNameComponentsFormatter()
  for (style, want) in [(PersonNameComponentsFormatter.Style.default, "Ada Lovelace"), (.short, "Addie"), (.medium, "Ada Lovelace"),
                        (.long, "Dr. Ada King Lovelace Jr."), (.abbreviated, "AL")] {
    f.style = style
    check(f.string(from: ada), want, "style \(style.rawValue)")
  }
  f.style = .medium
  f.isPhonetic = true
  check(f.string(from: ada), "エイダ", "phonetic")
  check(PersonNameComponentsFormatter.localizedString(from: ada, style: .short), "Addie", "class method")
  let taro = PersonNameComponents(givenName: "太郎", familyName: "山田")
  check([taro.formatted(), taro.formatted(.name(style: .short)), taro.formatted(.name(style: .long)),
         taro.formatted(.name(style: .abbreviated))].joined(separator: "|"), "山田太郎|山田|山田太郎|山", "east asian")
  check([ada.formatted(), ada.formatted(.name(style: .short)), ada.formatted(.name(style: .abbreviated))].joined(separator: "|"),
        "Ada Lovelace|Addie|AL", "format style")
  let onlyFamily = PersonNameComponents(familyName: "Curie")
  check(onlyFamily.formatted(.name(style: .short)) + "|" + onlyFamily.formatted(.name(style: .abbreviated)), "Curie|C", "family only")

  let parse = PersonNameComponentsFormatter()
  func parsed(_ s: String) -> String {
    guard let c = parse.personNameComponents(from: s) else { return "nil" }
    return [c.namePrefix, c.givenName, c.middleName, c.familyName, c.nameSuffix].map { $0 ?? "-" }.joined(separator: "/")
  }
  check(parsed("Ada Lovelace"), "-/Ada/-/Lovelace/-", "parse two")
  check(parsed("Dr. Ada King Lovelace, Jr."), "Dr./Ada/King/Lovelace/Jr.", "parse all")
  check(parsed("Cher"), "-/Cher/-/-/-", "parse one")
  check(parsed("山田太郎"), "-/太郎/-/山田/-", "parse east asian")
  check(parsed("   "), "nil", "parse empty")
  return bad
}
