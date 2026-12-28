// Value types that cross to and from their Objective-C classes, and the
// Swift-only methods of a few Objective-C classes.

/// A value type that stands for an Objective-C class.
public protocol ReferenceConvertible: _ObjectiveCBridgeable, CustomStringConvertible, CustomDebugStringConvertible, Hashable {
  associatedtype ReferenceType: NSObject, NSCopying
}

extension IndexSet: _ObjectiveCBridgeable {
  public typealias ReferenceType = NSIndexSet
  public init(reference: __shared NSIndexSet) {
    self.init()
    var ranges: [Range<Int>] = []
    reference.enumerateRanges(options: []) { r, _ in ranges.append(r.location..<r.location + r.length) }
    _ranges = ranges
  }
  public func _bridgeToObjectiveC() -> NSIndexSet {
    let out = NSMutableIndexSet()
    for r in _ranges { out.add(in: NSRange(location: r.lowerBound, length: r.count)) }
    return out.copy() as! NSIndexSet
  }
  public static func _forceBridgeFromObjectiveC(_ x: NSIndexSet, result: inout IndexSet?) { result = IndexSet(reference: x) }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ x: NSIndexSet, result: inout IndexSet?) -> Bool {
    result = IndexSet(reference: x)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSIndexSet?) -> IndexSet {
    return source.map { IndexSet(reference: $0) } ?? IndexSet()
  }
}
extension IndexSet: ReferenceConvertible {}

extension IndexPath: _ObjectiveCBridgeable {
  public typealias ReferenceType = NSIndexPath
  public init(reference: __shared NSIndexPath) {
    self.init(indexes: (0..<Int(reference.length)).map { Int(reference.index(atPosition: $0)) })
  }
  public func _bridgeToObjectiveC() -> NSIndexPath {
    let indexes = Array(self)
    return NSIndexPath(indexes: indexes, length: indexes.count)
  }
  public static func _forceBridgeFromObjectiveC(_ x: NSIndexPath, result: inout IndexPath?) { result = IndexPath(reference: x) }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ x: NSIndexPath, result: inout IndexPath?) -> Bool {
    result = IndexPath(reference: x)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSIndexPath?) -> IndexPath {
    return source.map { IndexPath(reference: $0) } ?? IndexPath()
  }
}
extension IndexPath: ReferenceConvertible {}

extension CharacterSet: _ObjectiveCBridgeable {
  public typealias ReferenceType = NSCharacterSet
  internal init(_reference ns: NSCharacterSet) {
    var ranges = CharacterSet._fromNS(ns)._ranges
    // NSCharacterSet holds either all or none of what follows the first plane.
    if ns.longCharacterIsMember(0x10000) { ranges.append(0x10000...0x10FFFF) }
    self.init(_ranges: CharacterSet._normalize(ranges))
  }
  public func _bridgeToObjectiveC() -> NSCharacterSet {
    let beyond = _containsValue(0x10000), out = NSMutableCharacterSet()
    for r in beyond ? inverted._ranges : _ranges { out.addCharacters(in: NSRange(location: Int(r.lowerBound), length: Int(r.upperBound - r.lowerBound) + 1)) }
    if beyond { out.invert() }
    return out
  }
  public static func _forceBridgeFromObjectiveC(_ x: NSCharacterSet, result: inout CharacterSet?) { result = CharacterSet(_reference: x) }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ x: NSCharacterSet, result: inout CharacterSet?) -> Bool {
    result = CharacterSet(_reference: x)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSCharacterSet?) -> CharacterSet {
    return source.map { CharacterSet(_reference: $0) } ?? CharacterSet()
  }
}
extension CharacterSet: ReferenceConvertible {}

extension AffineTransform: _ObjectiveCBridgeable {
  public typealias ReferenceType = NSAffineTransform
  public init(reference: __shared NSAffineTransform) {
    let t = reference.transformStruct
    self.init(m11: t.m11, m12: t.m12, m21: t.m21, m22: t.m22, tX: t.tX, tY: t.tY)
  }
  public func _bridgeToObjectiveC() -> NSAffineTransform {
    let out = NSAffineTransform()
    out.transformStruct = NSAffineTransformStruct(m11: m11, m12: m12, m21: m21, m22: m22, tX: tX, tY: tY)
    return out
  }
  public static func _forceBridgeFromObjectiveC(_ x: NSAffineTransform, result: inout AffineTransform?) {
    result = AffineTransform(reference: x)
  }
  @discardableResult
  public static func _conditionallyBridgeFromObjectiveC(_ x: NSAffineTransform, result: inout AffineTransform?) -> Bool {
    result = AffineTransform(reference: x)
    return true
  }
  public static func _unconditionallyBridgeFromObjectiveC(_ source: NSAffineTransform?) -> AffineTransform {
    return source.map { AffineTransform(reference: $0) } ?? .identity
  }
  public var debugDescription: String { return description }
}
extension AffineTransform: ReferenceConvertible {}

extension NSOrderedSet: Sequence {
  public func makeIterator() -> NSFastEnumerationIterator { return NSFastEnumerationIterator(self) }
}

extension NSPredicate {
  public convenience init(format predicateFormat: __shared String, _ args: CVarArg...) {
    self.init(format: predicateFormat, arguments: getVaList(args))
  }
}

extension NSCoder {
  public func decodeObject<DecodedObjectType>(of cls: DecodedObjectType.Type, forKey key: String) -> DecodedObjectType?
  where DecodedObjectType: NSObject, DecodedObjectType: NSCoding {
    let object: Any? = decodeObject(of: cls as AnyClass, forKey: key)
    return object as? DecodedObjectType
  }
}

@_silgen_name("$s10Foundation22kCFStringEncodingASCIIs6UInt32Vvg")
public func _bn_kCFStringEncodingASCII() -> UInt32 { return 0x0600 }
