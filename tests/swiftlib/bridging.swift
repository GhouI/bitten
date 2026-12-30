// Foundation's value types to and from their Objective-C classes, and the
// Swift-only methods on those classes.
import Foundation

var failures = 0
func check(_ ok: Bool, _ line: Int = #line) {
  if !ok { print("FAIL line \(line)"); failures += 1 }
}

@_silgen_name("swl_bridging_all")
public func bridgingAll() -> Int {
  var set = IndexSet(integersIn: 3..<6)
  set.insert(40)
  let ns = set as NSIndexSet
  check(ns.count == 4 && ns.contains(5) && !ns.contains(6) && ns.contains(40))
  check(IndexSet(reference: ns) == set && (ns as IndexSet) == set)
  check(IndexSet(reference: NSIndexSet(indexesIn: NSRange(location: 2, length: NSNotFound - 2))).contains(1 << 50))

  let path: IndexPath = [1, 4, 2]
  let nsPath = path as NSIndexPath
  check(nsPath.length == 3 && nsPath.index(atPosition: 1) == 4 && (nsPath as IndexPath) == path)

  let letters = CharacterSet(charactersIn: "a"..."f")
  let nsLetters = letters as NSCharacterSet
  check(nsLetters.characterIsMember(0x63) && !nsLetters.characterIsMember(0x67) && (nsLetters as CharacterSet) == letters)
  let others = letters.inverted as NSCharacterSet
  check(!others.characterIsMember(0x63) && others.longCharacterIsMember(0x1F600) && (others as CharacterSet) == letters.inverted)

  let shift = AffineTransform(translationByX: 3, byY: 4)
  let moved = (shift as NSAffineTransform).transform(CGPoint(x: 1, y: 1))
  check(moved.x == 4 && moved.y == 5)
  check(((shift as NSAffineTransform) as AffineTransform) == shift)

  check(NSOrderedSet(array: ["b", "a", "b"]).map { $0 as! String } == ["b", "a"])
  check(NSPredicate(format: "SELF BEGINSWITH %@", "ab").evaluate(with: "abc"))
  check(URLError.cancelled == URLError.Code.cancelled)

  // nil is NSNull among objects, and comes back as nil
  let none: String? = nil, some: String? = "text"
  func answer(_ x: Any?) -> [Any?] { return [x] }
  check((none as AnyObject) is NSNull && ((none as Any) as AnyObject) is NSNull && (some as AnyObject) is NSString)
  let list = [none, some] as NSArray
  check(list[0] is NSNull && list[1] as? String == "text")
  check((answer(none) as NSArray)[0] is NSNull && (answer(some) as NSArray)[0] as? String == "text")
  let table = ["a": none]
  check((table as NSDictionary).object(forKey: "a") is NSNull)
  check((list as? [String?])?[0] == .some(nil) && (list as? [String?])?[1] == "text" && (list as? [String]) == nil)
  check((NSNull() as Any) as? Int? == .some(nil) && ("x" as Any) as? Int? == nil && (list as! [Any?])[0] is NSNull)
  let deep: Int?? = .some(nil), outer: Int?? = nil
  check((deep as AnyObject) is NSNull && !((outer as AnyObject) is NSNull))

  let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("bitten-bridging-\(getpid())")
  try! "text".write(toFile: file.path, atomically: true, encoding: .utf8)
  let mark = try! file.bookmarkData(options: .minimalBookmark)
  check(URL.resourceValues(forKeys: [.fileSizeKey, .volumeIsLocalKey], fromBookmarkData: mark)?.fileSize == 4)
  check(try! file.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == true)
  try! FileManager.default.removeItem(at: file)
  return failures
}
