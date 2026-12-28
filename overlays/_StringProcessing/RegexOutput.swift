// Writing the elements of a regex's output tuple.

@_silgen_name("_bitten_mirror_count")
internal func _rx_fieldCount(_ value: UnsafeRawPointer, _ type: Any.Type) -> Int
@_silgen_name("_bitten_mirror_child")
internal func _rx_field(_ value: UnsafeRawPointer, _ type: Any.Type, _ index: Int,
                        _ name: UnsafeMutablePointer<UnsafePointer<CChar>?>,
                        _ childType: UnsafeMutablePointer<Any.Type?>) -> UnsafeRawPointer?

internal protocol _RxWriter {
  static func write(_ value: Any?, _ at: UnsafeMutableRawPointer, _ empty: Substring)
}
internal enum _RxWrite<E>: _RxWriter {
  static func write(_ value: Any?, _ at: UnsafeMutableRawPointer, _ empty: Substring) {
    // The value as this element's type (a Double into Double? too); no value
    // makes nil for an optional element, else an empty match.
    if let value = value, let v = value as? E {
      at.initializeMemory(as: E.self, repeating: v, count: 1)
    } else if let none = (Optional<Any>.none as Any) as? E {
      at.initializeMemory(as: E.self, repeating: none, count: 1)
    } else if let v = empty as? E {
      at.initializeMemory(as: E.self, repeating: v, count: 1)
    } else {
      fatalError("Regex: no value for an output element of type \(E.self)")
    }
  }
}
/// Writes `value` at `at` as an element of type `type`.
internal func _rx_write(_ type: Any.Type, _ value: Any?, _ at: UnsafeMutableRawPointer, _ empty: Substring) {
  func writer<E>(_: E.Type) -> _RxWriter.Type { return _RxWrite<E>.self }
  let w = _openExistential(type, do: writer)
  w.write(value, at, empty)
}

extension Regex.Match where Output == AnyRegexOutput {
  /// The whole match (match.0).
  public subscript(dynamicMember keyPath: KeyPath<(Substring, _doNotUse: ()), Substring>) -> Substring { return _matchedText }
}
