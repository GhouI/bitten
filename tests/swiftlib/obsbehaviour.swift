// Observation with the @Observable macro: what a tracking reads, when its
// change handler fires (once, on the first write to anything it read),
// ignored and computed properties, nesting, against Swift 6.3 on Linux
// (expected strings made by running the same cases there).
import Observation

@Observable final class Model {
  var a = 1
  var b = "x"
  var items: [Int] = []
  @ObservationIgnored var hidden = 0
  var doubled: Int { a * 2 }
  var child: Child? = nil
}
@Observable final class Child { var value = 10 }

final class Log: @unchecked Sendable { var lines: [String] = [] }

func observationCases() -> [String] {
  var out: [String] = []
  let log = Log()
  let m = Model()
  // a read is tracked; the first write to it fires once
  let r = withObservationTracking({ m.a + 1 }, onChange: { log.lines.append("a changed") })
  out.append("tracked value \(r)")
  m.b = "y"; out.append("after b: \(log.lines)")
  m.a = 5; out.append("after a: \(log.lines)")
  m.a = 6; out.append("after second a: \(log.lines)")
  log.lines = []
  // ignored and computed
  _ = withObservationTracking({ m.hidden }, onChange: { log.lines.append("hidden changed") })
  m.hidden = 3; out.append("ignored: \(log.lines)")
  _ = withObservationTracking({ m.doubled }, onChange: { log.lines.append("doubled changed") })
  m.a = 7; out.append("computed: \(log.lines)")
  log.lines = []
  // several properties: any one fires, once
  _ = withObservationTracking({ (m.a, m.b) }, onChange: { log.lines.append("a or b") })
  m.b = "z"; m.a = 8; out.append("either: \(log.lines)")
  log.lines = []
  // mutating a collection property
  _ = withObservationTracking({ m.items.count }, onChange: { log.lines.append("items") })
  m.items.append(1); out.append("append: \(log.lines) \(m.items)")
  log.lines = []
  // nested objects: only what was read
  m.child = Child()
  _ = withObservationTracking({ m.child?.value }, onChange: { log.lines.append("child value") })
  m.child?.value = 11; out.append("nested: \(log.lines)")
  log.lines = []
  _ = withObservationTracking({ m.child }, onChange: { log.lines.append("child ref") })
  m.child?.value = 12; out.append("ref only: \(log.lines)")
  m.child = nil; out.append("ref replaced: \(log.lines)")
  log.lines = []
  // nested tracking: the outer sees the inner's reads
  let n = Model()
  _ = withObservationTracking({
    withObservationTracking({ n.b }, onChange: { log.lines.append("inner") })
  }, onChange: { log.lines.append("outer") })
  n.b = "q"; out.append("nesting: \(log.lines.sorted())")
  log.lines = []
  // nothing read: nothing fires
  _ = withObservationTracking({ 42 }, onChange: { log.lines.append("never") })
  n.a = 99; out.append("unread: \(log.lines)")
  // setting the same value still notifies (Observation doesn't compare)
  _ = withObservationTracking({ n.a }, onChange: { log.lines.append("same value") })
  n.a = 99; out.append("same: \(log.lines)")
  out.append("values \(m.a) \(m.b) \(m.doubled) \(n.a) \(n.b)")
  return out
}

let expectedObservation: [String] = [
  "tracked value 2",
  "after b: []",
  "after a: [\"a changed\"]",
  "after second a: [\"a changed\"]",
  "ignored: []",
  "computed: [\"doubled changed\"]",
  "either: [\"a or b\"]",
  "append: [\"items\"] [1]",
  "nested: [\"child value\"]",
  "ref only: []",
  "ref replaced: [\"child ref\"]",
  "nesting: [\"inner\", \"outer\"]",
  "unread: []",
  "same: []",
  "values 8 z 16 99 q",
]

@_silgen_name("swl_obsbehaviour_all") public func observationAll() -> Int {
  let got = observationCases()
  if got.count != expectedObservation.count {
    print("obsbehaviour: \(got.count) cases, \(expectedObservation.count) expected")
    for (i, g) in got.enumerated() { print(i, g.debugDescription) }
    return 1
  }
  var bad = 0
  for (i, (g, e)) in zip(got, expectedObservation).enumerated() where g != e {
    print("obsbehaviour case \(i): \(g.debugDescription), want \(e.debugDescription)")
    bad += 1
  }
  return bad
}
