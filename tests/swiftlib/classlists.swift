// Lists of classes, as Swift programs give them to an unarchiver. A class is
// an object too, and must not be taken for an instance of itself.
import Foundation

@objc(ListedNote) final class ListedNote: NSObject, NSSecureCoding {
  static let supportsSecureCoding = true
  static var made = 0
  let text: String
  init(_ text: String) { self.text = text }
  func encode(with coder: NSCoder) { coder.encode(text as NSString, forKey: "text") }
  init?(coder: NSCoder) {
    ListedNote.made += 1
    guard let text = coder.decodeObject(of: [NSString.self], forKey: "text") as? String else { return nil }
    self.text = text
  }
}

private func read(_ classes: [AnyClass], _ data: Data) -> Any? {
  return (try? NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: data)) ?? nil
}

@_cdecl("swl_classlists") public func swl_classlists() -> Int {
  var bad = 0
  let classes: [AnyClass] = [NSString.self, NSArray.self, ListedNote.self]
  let list = NSSet(array: classes)
  if let set = list as? Set<AnyHashable> {
    if set.count != 3 || !(set as NSSet).isEqual(to: list as! Set<AnyHashable>) { bad |= 1 }
    for c in classes where !(set as NSSet).contains(c) { bad |= 2 }
  } else { bad |= 4 }
  let string: AnyClass = NSString.self
  if (string as AnyObject) !== (NSClassFromString("NSString") as AnyObject) || !((ListedNote.self as Any) as AnyObject is NSObject) { bad |= 2048 }
  if ((ListedNote("a") as Any) as AnyObject) as? ListedNote == nil || ((Int.self as Any) as AnyObject) is NSObject { bad |= 4096 }
  if (string as AnyObject) as? String != nil || (string as AnyObject) as? NSString != nil { bad |= 8 }

  let note = try! NSKeyedArchiver.archivedData(withRootObject: ListedNote("one"), requiringSecureCoding: true)
  let notes = try! NSKeyedArchiver.archivedData(withRootObject: [ListedNote("one"), ListedNote("two")], requiringSecureCoding: true)
  if (read([ListedNote.self], note) as? ListedNote)?.text != "one" { bad |= 16 }
  if (try? NSKeyedUnarchiver.unarchivedObject(ofClass: ListedNote.self, from: note))?.text != "one" { bad |= 32 }
  if (read([NSArray.self, ListedNote.self], notes) as? [ListedNote])?.map({ $0.text }) != ["one", "two"] { bad |= 64 }
  if (try? NSKeyedUnarchiver.unarchivedArrayOfObjects(ofClass: ListedNote.self, from: notes))?.count != 2 { bad |= 128 }
  ListedNote.made = 0
  if read([NSArray.self], notes) != nil || read([NSString.self], note) != nil || ListedNote.made != 0 { bad |= 256 }
  do {
    _ = try NSKeyedUnarchiver.unarchivedObject(ofClasses: [NSArray.self], from: notes)
    bad |= 512
  } catch { if (error as NSError).code != CocoaError.Code.coderReadCorrupt.rawValue { bad |= 1024 } }
  return bad
}
