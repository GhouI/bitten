// AnySequence and AnyIterator over sequences and closures, the codes of errors
// with raw values, and lines of standard input.

enum Whole: Int, Error { case first = 7, second = -3 }
enum Small: UInt8, Error { case only = 200 }
enum Plain: Error { case zero, one }

/// Knows its own size.
struct Counted: Sequence {
  let n: Int
  var underestimatedCount: Int { return n }
  func makeIterator() -> AnyIterator<Int> {
    var i = 0
    return AnyIterator { i += 1; return i <= self.n ? i : nil }
  }
}

struct Stop: Error {}

@_silgen_name("swl_erased_sequences") public func sequences() -> Int {
  var bad = 0
  // One reference each, as programs' compiled code has them.
  if MemoryLayout<AnyIterator<Int>>.size != 8 || MemoryLayout<AnySequence<Int>>.size != 8 { bad |= 1 }
  let all: [AnySequence<Int>] = [AnySequence([1, 2, 3]), AnySequence(Counted(n: 3)), AnySequence { [1, 2, 3].makeIterator() }]
  for s in all {
    if Array(s) != [1, 2, 3] || s.map({ $0 * 2 }) != [2, 4, 6] || s.filter({ $0 != 2 }) != [1, 3] { bad |= 2 }
    var sum = 0
    s.forEach { sum += $0 }
    if sum != 6 || !s.contains(3) || s.contains(4) || s.reduce(0, +) != 6 { bad |= 4 }
  }
  if all[0].underestimatedCount != 3 || all[1].underestimatedCount != 3 { bad |= 8 }
  let it = AnyIterator([5, 6].makeIterator())
  let other = it   // the same place in the same sequence
  if it.next() != 5 || other.next() != 6 || it.next() != nil { bad |= 16 }
  do {
    _ = try all[1].map { (x: Int) throws -> Int in if x == 2 { throw Stop() }; return x }
    bad |= 32
  } catch is Stop {} catch { bad |= 64 }
  return bad
}

@_silgen_name("swl_erased_codes") public func codes() -> Int {
  let errors: [any Error] = [Whole.first, Whole.second, Small.only, Plain.zero, Plain.one]
  return errors.map({ $0._code }) == [7, -3, 200, 0, 1] ? 0 : 1
}

@_silgen_name("swl_erased_lines") public func lines() -> Int {
  var bad = 0
  if readLine() != "one" || readLine() != "" { bad |= 1 }
  if readLine(strippingNewline: false) != "two\r\n" || readLine() != "thr\u{e9}e" { bad |= 2 }
  if readLine() != "last" || readLine() != nil { bad |= 4 }
  return bad
}
