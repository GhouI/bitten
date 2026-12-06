// Predicate(all:) and Predicate(any:) (not in swift-foundation on Linux, so
// checked here by hand): every and some of the subpredicates, true and
// false for none; and .true and .false.
import Foundation
#if canImport(FoundationEssentials)
import FoundationEssentials
#endif

struct Person { var name: String; var age: Int; var nick: String? }

@_silgen_name("swl_predall_all") public func predAll() -> Int {
  let people = [Person(name: "alice", age: 31, nick: "al"), Person(name: "bob", age: 17, nick: nil),
                Person(name: "carol", age: 45, nick: "")]
  func run(_ p: Predicate<Person>) -> String {
    return people.map { (try? p.evaluate($0)) == true ? "T" : "F" }.joined()
  }
  let adult = #Predicate<Person> { $0.age >= 18 }, long = #Predicate<Person> { $0.name.count > 3 }
  var bad = 0
  func check(_ got: String, _ want: String, _ what: String) {
    if got != want { print("predall \(what): \(got), want \(want)"); bad += 1 }
  }
  check(run(Predicate(all: [adult, long])), "TFT", "all")
  check(run(Predicate(any: [#Predicate<Person> { $0.age > 40 }, #Predicate<Person> { $0.nick == nil }])), "FTT", "any")
  check(run(Predicate(all: [Predicate<Person>]())), "TTT", "all of none")
  check(run(Predicate(any: [Predicate<Person>]())), "FFF", "any of none")
  check(run(.true) + run(.false), "TTTFFF", "true false")
  // nested: a joined predicate inside another join
  check(run(Predicate(any: [Predicate(all: [adult, long]), #Predicate<Person> { $0.nick == nil }])), "TTT", "nested")
  return bad
}
