// An Optional cast to a protocol type in generic code: what it holds is cast,
// nothing is not, and as Any it stays an Optional.
import Foundation

protocol Named { var name: String { get } }
protocol Kept: AnyObject { var kept: Int { get } }
struct Value: Named { var name: String }
class Object: Named, Kept { let name = "object"; let kept = 7 }

@inline(never) func turned<T, U>(_ v: T, to: U.Type) -> U? { v as? U }

@_silgen_name("swl_optionalcasts_all") public func optionalCastsAll() -> Int {
  var bad = 0
  if turned(Optional(Value(name: "v")), to: (any Named).self)?.name != "v" { bad |= 1 }
  if turned(Optional(Object()), to: (any Named & Kept).self)?.kept != 7 { bad |= 2 }
  if turned(Value?.none, to: (any Named).self) != nil || turned(Object?.none, to: (any Kept).self) != nil { bad |= 4 }
  if turned(Optional(Value(name: "v")), to: (any Kept).self) != nil || turned(Optional(3), to: (any Named).self) != nil { bad |= 8 }
  if turned(Optional(Optional(Value(name: "w"))), to: (any Named).self)?.name != "w" { bad |= 16 }
  let boxed: Any? = NSData(data: Data([1, 2]))
  if turned(boxed, to: (any NSCopying & NSSecureCoding & NSObjectProtocol).self) == nil { bad |= 32 }
  if turned(Optional(3), to: Any.self).map({ $0 is Int? }) != true { bad |= 64 }
  let type: Any.Type? = Value.self
  if turned(type, to: (any Named.Type).self) == nil || turned(Optional(Int.self as Any.Type), to: (any Named.Type).self) != nil { bad |= 128 }
  return bad
}
