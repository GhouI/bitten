// Objective-C side state on pure Swift objects: an associated object is
// released, and an Objective-C __weak reference cleared, when the object
// goes (the object marks itself when the runtime makes its side entry, so
// its deallocation knows to clear it).
import ObjectiveC

final class Tracked { static var deinits = 0; deinit { Tracked.deinits += 1 } }
final class Owner { var n = 1 }

@_silgen_name("objc_storeWeak") func _storeWeak(_ location: UnsafeMutablePointer<AnyObject?>, _ obj: AnyObject?) -> UnsafeRawPointer?
@_silgen_name("objc_loadWeakRetained") func _loadWeakRetained(_ location: UnsafeMutablePointer<AnyObject?>) -> Unmanaged<AnyObject>?
@_silgen_name("objc_destroyWeak") func _destroyWeak(_ location: UnsafeMutablePointer<AnyObject?>)

private var key: UInt8 = 0

@objc protocol Watching { func seen() }
final class Watcher: Watching { func seen() {} }

@_silgen_name("swl_objcside_all") public func objcSideAll() -> Int {
  var bad = 0
  // associated objects go with their owner
  do {
    var owner: Owner? = Owner()
    objc_setAssociatedObject(owner!, &key, Tracked(), .OBJC_ASSOCIATION_RETAIN)
    if Tracked.deinits != 0 { bad |= 1 }
    owner = nil
    if Tracked.deinits != 1 { bad |= 2 }
  }
  // an Objective-C weak reference to a Swift object is cleared
  do {
    let slot = UnsafeMutablePointer<AnyObject?>.allocate(capacity: 1)
    slot.initialize(to: nil)
    var owner: Owner? = Owner()
    _ = _storeWeak(slot, owner)
    if let r = _loadWeakRetained(slot) { if r.takeRetainedValue() !== owner { bad |= 4 } } else { bad |= 8 }
    owner = nil
    if _loadWeakRetained(slot) != nil { bad |= 16 }
    _destroyWeak(slot)
    slot.deallocate()
  }
  // the type of an @objc protocol declared in Swift, asked for by name
  if String(describing: (any Watching).self) != "Watching" { bad |= 32 }
  if (Watcher() as Any) as? any Watching == nil { bad |= 64 }
  // many plain objects: no side state, nothing to clear
  for _ in 0..<10_000 { _ = Owner() }
  return bad
}
