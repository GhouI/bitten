// ListFormatter as Swift sees it (string(from:), locale) and its English
// joins, with the list format style beside it.
import Foundation

@_silgen_name("swl_listformatter_all") public func listFormatterAll() -> Int {
  var bad = 0
  let lf = ListFormatter()
  lf.locale = Locale(identifier: "en_US")
  if lf.locale.identifier != "en_US" { bad |= 1 }
  let got = [[], ["a"], ["a", "b"], ["a", "b", "c"]].map { lf.string(from: $0) ?? "nil" }
  if got != ["", "a", "a and b", "a, b, and c"] { print(got); bad |= 2 }
  if ListFormatter.localizedString(byJoining: ["x", "y"]) != "x and y" { bad |= 4 }
  if ["x", "y"].formatted(.list(type: .or)) != "x or y" { bad |= 8 }
  return bad
}
