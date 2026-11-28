// dump(_:): a value's contents through its mirror, one line per child, as
// Swift's library writes them. "▿" opens a value with children, "▹" one cut
// off by maxDepth, "-" a leaf. Class instances (and metatypes) are numbered
// with "#n" the first time they are reached; later visits print only that
// number. maxItems caps the lines; what is left is counted at the end.

@discardableResult
public func dump<T, TargetStream: TextOutputStream>(
  _ value: T, to target: inout TargetStream, name: String? = nil, indent: Int = 0,
  maxDepth: Int = .max, maxItems: Int = .max
) -> T {
  var maxItemCounter = maxItems
  var visitedItems = [ObjectIdentifier: Int]()
  _dump_unlocked(value, to: &target, name: name, indent: indent, maxDepth: maxDepth,
                 maxItemCounter: &maxItemCounter, visitedItems: &visitedItems)
  return value
}

@discardableResult
public func dump<T>(_ value: T, name: String? = nil, indent: Int = 0, maxDepth: Int = .max,
                    maxItems: Int = .max) -> T {
  var stdoutStream = _Stdout()
  return dump(value, to: &stdoutStream, name: name, indent: indent, maxDepth: maxDepth, maxItems: maxItems)
}

internal func _dumpBullet(_ count: Int, _ maxDepth: Int) -> String {
  return count == 0 ? "-" : maxDepth <= 0 ? "▹" : "▿"
}

internal func _dumpRemainder<TargetStream: TextOutputStream>(_ count: Int, _ i: Int, _ indent: Int,
                                                              _ target: inout TargetStream) {
  for _ in 0..<(indent + 4) { target.write(" ") }
  let remainder = count - i
  target.write("(")
  target.write(String(remainder))
  if i > 0 { target.write(" more") }
  target.write(remainder == 1 ? " child)\n" : " children)\n")
}

internal func _dump_unlocked<TargetStream: TextOutputStream>(
  _ value: Any, to target: inout TargetStream, name: String?, indent: Int, maxDepth: Int,
  maxItemCounter: inout Int, visitedItems: inout [ObjectIdentifier: Int]
) {
  guard maxItemCounter > 0 else { return }
  maxItemCounter -= 1
  for _ in 0..<indent { target.write(" ") }
  let mirror = Mirror(reflecting: value)
  let count = mirror.children.count
  target.write(_dumpBullet(count, maxDepth))
  target.write(" ")
  if let name = name {
    target.write(name)
    target.write(": ")
  }
  _dumpPrint_unlocked(value, mirror, &target)

  var id: ObjectIdentifier? = nil
  if type(of: value) is AnyObject.Type {
    id = ObjectIdentifier(value as AnyObject)
  } else if let metatype = value as? Any.Type {
    id = ObjectIdentifier(metatype)
  }
  if let theId = id {
    if let previous = visitedItems[theId] {
      target.write(" #")
      target.write(String(previous))
      target.write("\n")
      return
    }
    let identifier = visitedItems.count
    visitedItems[theId] = identifier
    target.write(" #")
    target.write(String(identifier))
  }
  target.write("\n")

  guard maxDepth > 0 else { return }
  if let superclassMirror = mirror.superclassMirror {
    _dumpSuperclass_unlocked(mirror: superclassMirror, to: &target, indent: indent + 2, maxDepth: maxDepth - 1,
                             maxItemCounter: &maxItemCounter, visitedItems: &visitedItems)
  }
  var i = 0
  for (childName, child) in mirror.children {
    if maxItemCounter <= 0 {
      _dumpRemainder(count, i, indent, &target)
      return
    }
    _dump_unlocked(child, to: &target, name: childName, indent: indent + 2, maxDepth: maxDepth - 1,
                   maxItemCounter: &maxItemCounter, visitedItems: &visitedItems)
    i += 1
  }
}

internal func _dumpSuperclass_unlocked<TargetStream: TextOutputStream>(
  mirror: Mirror, to target: inout TargetStream, indent: Int, maxDepth: Int,
  maxItemCounter: inout Int, visitedItems: inout [ObjectIdentifier: Int]
) {
  guard maxItemCounter > 0 else { return }
  maxItemCounter -= 1
  for _ in 0..<indent { target.write(" ") }
  let count = mirror.children.count
  target.write(_dumpBullet(count, maxDepth))
  target.write(" super: ")
  _debugPrint_unlocked(mirror.subjectType, &target)
  target.write("\n")
  guard maxDepth > 0 else { return }
  if let superclassMirror = mirror.superclassMirror {
    _dumpSuperclass_unlocked(mirror: superclassMirror, to: &target, indent: indent + 2, maxDepth: maxDepth - 1,
                             maxItemCounter: &maxItemCounter, visitedItems: &visitedItems)
  }
  var i = 0
  for (childName, child) in mirror.children {
    if maxItemCounter <= 0 {
      _dumpRemainder(count, i, indent, &target)
      return
    }
    _dump_unlocked(child, to: &target, name: childName, indent: indent + 2, maxDepth: maxDepth - 1,
                   maxItemCounter: &maxItemCounter, visitedItems: &visitedItems)
    i += 1
  }
}

/// A value's one-line summary in a dump: element counts for containers,
/// its own descriptions, else its type (and an enum's case).
internal func _dumpPrint_unlocked<TargetStream: TextOutputStream>(_ value: Any, _ mirror: Mirror,
                                                                   _ target: inout TargetStream) {
  if let style = mirror.displayStyle {
    let count = mirror.children.count
    switch style {
    case .tuple:
      target.write(count == 1 ? "(1 element)" : "(\(count) elements)")
      return
    case .collection:
      target.write(count == 1 ? "1 element" : "\(count) elements")
      return
    case .dictionary:
      target.write(count == 1 ? "1 key/value pair" : "\(count) key/value pairs")
      return
    case .set:
      target.write(count == 1 ? "1 member" : "\(count) members")
      return
    default:
      break
    }
  }
  if let d = value as? CustomDebugStringConvertible {
    d.debugDescription.write(to: &target)
    return
  }
  if let p = value as? CustomStringConvertible {
    p.description.write(to: &target)
    return
  }
  if let s = value as? TextOutputStreamable {
    s.write(to: &target)
    return
  }
  if let style = mirror.displayStyle {
    switch style {
    case .class, .struct:
      target.write(_typeName(mirror.subjectType, qualified: true))
      return
    case .enum:
      target.write(_typeName(mirror.subjectType, qualified: true))
      if let caseName = _enumCaseNameOf(value) {
        target.write(".")
        target.write(caseName)
      }
      return
    default:
      break
    }
  }
  _debugPrint_unlocked(value, &target)
}
