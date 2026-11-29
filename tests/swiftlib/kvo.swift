// Key-value observing from Swift: NSObject.observe(_:options:changeHandler:)
// with old and new values, .initial and .prior, invalidate(), the token
// going away, several observers, and nested key paths (macOS semantics).
import Foundation
import Combine

final class KVOChild: NSObject {
  @objc dynamic var value = 1
}
final class KVOModel: NSObject {
  @objc dynamic var count = 0
  @objc dynamic var name = "a"
  @objc dynamic var child = KVOChild()
}

@_silgen_name("swl_kvo_all") public func kvoAll() -> Int {
  var bad = 0
  let m = KVOModel()
  var seen: [String] = []
  var o: NSKeyValueObservation? = m.observe(\.count, options: [.old, .new]) { _, c in
    seen.append("\(c.kind == .setting) \(c.oldValue.map(String.init) ?? "nil")->\(c.newValue.map(String.init) ?? "nil")")
  }
  m.count = 1
  m.count = 5
  if seen != ["true 0->1", "true 1->5"] { print("kvo old/new: \(seen)"); bad |= 1 }

  // .initial calls at once with the current value; .prior before and after
  seen = []
  let i = m.observe(\.name, options: [.initial, .new]) { _, c in seen.append("initial? \(c.newValue ?? "nil")") }
  if seen != ["initial? a"] { print("kvo initial: \(seen)"); bad |= 2 }
  seen = []
  let p = m.observe(\.name, options: [.prior, .old, .new]) { _, c in
    seen.append("\(c.isPrior) \(c.oldValue ?? "nil") \(c.newValue ?? "nil")")
  }
  m.name = "b"
  // the .initial observer also hears the change; order between observers is not checked
  let priorLines = seen.filter { $0.hasPrefix("true") || $0.hasPrefix("false") }
  if priorLines != ["true a nil", "false a b"] { print("kvo prior: \(seen)"); bad |= 4 }
  if !seen.contains("initial? b") { print("kvo second observer: \(seen)"); bad |= 8 }
  i.invalidate()
  p.invalidate()

  // invalidate stops it; so does letting the token go
  seen = []
  o?.invalidate()
  m.count = 6
  if !seen.isEmpty { print("kvo after invalidate: \(seen)"); bad |= 16 }
  o = m.observe(\.count, options: [.new]) { _, c in seen.append("new \(c.newValue ?? -1)") }
  m.count = 7
  o = nil
  m.count = 8
  if seen != ["new 7"] { print("kvo token released: \(seen)"); bad |= 32 }

  // a nested key path follows the child and the child's value
  seen = []
  let n = m.observe(\.child.value, options: [.new]) { _, c in seen.append("child \(c.newValue ?? -1)") }
  m.child.value = 2
  let other = KVOChild()
  other.value = 9
  m.child = other
  other.value = 10
  if seen != ["child 2", "child 9", "child 10"] { print("kvo nested: \(seen)"); bad |= 64 }
  n.invalidate()

  // Combine: publisher(for:) sends the value now and each new one until
  // cancelled; with .prior also the old value before each change
  var got: [Int] = []
  let sink = m.publisher(for: \.count).sink { got.append($0) }
  m.count = 20
  m.count = 21
  sink.cancel()
  m.count = 22
  if got != [8, 20, 21] { print("kvo publisher: \(got)"); bad |= 128 }
  got = []
  let prior = m.publisher(for: \.count, options: [.prior, .new]).sink { got.append($0) }
  m.count = 30
  prior.cancel()
  if got != [22, 30] { print("kvo publisher prior: \(got)"); bad |= 256 }
  return bad
}
