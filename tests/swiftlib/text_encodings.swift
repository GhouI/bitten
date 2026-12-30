// String's encodings and transforms, which are NSString's: other encodings
// than Unicode convert, a number that names none converts nothing, and lossy
// conversion takes the nearest character.
import Foundation

@_silgen_name("te_run") public func run() -> Int {
  var r = 0
  if String(data: Data([0x93, 0xfa, 0x96, 0x7b]), encoding: .shiftJIS) == "日本" { r |= 1 }
  if "При".data(using: .windowsCP1251) == Data([0xcf, 0xf0, 0xe8]) { r |= 2 }
  let unknown = String.Encoding(rawValue: 0x7777)
  if String(data: Data([0x61]), encoding: unknown) == nil && "a".data(using: unknown) == nil { r |= 4 }
  if "é".data(using: .ascii) == nil && "é日".data(using: .ascii, allowLossyConversion: true) == Data([0x65, 0x3f]) { r |= 8 }
  if "é中".data(using: .nonLossyASCII) == Data("\\351\\u4e2d".utf8) { r |= 16 }
  if String(bytes: [0xff], encoding: .utf8) == nil && String(bytes: [], encoding: .shiftJIS) == "" { r |= 32 }
  if String.availableStringEncodings.contains(.japaneseEUC) && !String.localizedName(of: .shiftJIS).isEmpty { r |= 64 }
  if "Crème".applyingTransform(.stripDiacritics, reverse: false) == "Creme"
    && "e".applyingTransform(.stripDiacritics, reverse: true) == nil { r |= 128 }
  return r
}
