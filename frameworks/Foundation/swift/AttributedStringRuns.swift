// AttributedString's runs (`s.runs`, `s.runs[\.link]`), attribute
// transforms and replacement, the unicode scalar view, character-offset
// indexing and searching. Runs are computed from the string's run list
// when asked for; a substring's runs are clipped to its range.

extension AttributedString {
  public enum AttributeMergePolicy: Sendable {
    case keepNew
    case keepCurrent
  }

  /// The runs between two character offsets, as (lo, hi, attributes).
  internal func _spans(_ lo: Int, _ hi: Int) -> [(lo: Int, hi: Int, attrs: _Attributes)] {
    var out: [(lo: Int, hi: Int, attrs: _Attributes)] = []
    var pos = 0
    for run in _runs {
      let s = Swift.max(pos, lo), e = Swift.min(pos + run.count, hi)
      if s < e { out.append((s, e, run.attributes)) }
      pos += run.count
      if pos >= hi { break }
    }
    return out
  }

  /// Character offset to index.
  internal func _index(_ offset: Int) -> Index {
    return Index(_string.index(_string.startIndex, offsetBy: offset))
  }

  public var runs: Runs { return Runs(self, 0, _string.count) }

  public struct Runs: BidirectionalCollection, Equatable, CustomStringConvertible, @unchecked Sendable {
    public struct Index: Comparable, Hashable, Strideable, Sendable {
      internal let _i: Int
      internal init(_ i: Int) { _i = i }
      public static func < (a: Index, b: Index) -> Bool { return a._i < b._i }
      public func distance(to other: Index) -> Int { return other._i - _i }
      public func advanced(by n: Int) -> Index { return Index(_i + n) }
    }
    public typealias Element = Run

    internal let _runs: [Run]
    internal init(_ s: AttributedString, _ lo: Int, _ hi: Int) {
      var runs: [Run] = []
      for span in s._spans(lo, hi) {
        runs.append(Run(_attributes: span.attrs, range: s._index(span.lo)..<s._index(span.hi)))
      }
      _runs = runs
    }

    public var startIndex: Index { return Index(0) }
    public var endIndex: Index { return Index(_runs.count) }
    public func index(after i: Index) -> Index { return Index(i._i + 1) }
    public func index(before i: Index) -> Index { return Index(i._i - 1) }
    public subscript(position: Index) -> Run { return _runs[position._i] }
    /// The run containing a string index.
    public subscript(position: AttributedString.Index) -> Run {
      return _runs.first { $0.range.contains(position) } ?? _runs[_runs.count - 1]
    }
    public var description: String {
      return _runs.map { $0.description }.joined(separator: "\n")
    }

    public subscript<T: AttributedStringKey>(_ keyPath: KeyPath<AttributeDynamicLookup, T>) -> AttributesSlice1<T> {
      return AttributesSlice1(self)
    }
    public subscript<T: AttributedStringKey>(_ key: T.Type) -> AttributesSlice1<T> {
      return AttributesSlice1(self)
    }
    public subscript<T: AttributedStringKey, U: AttributedStringKey>(
      _ t: KeyPath<AttributeDynamicLookup, T>, _ u: KeyPath<AttributeDynamicLookup, U>
    ) -> AttributesSlice2<T, U> {
      return AttributesSlice2(self)
    }

    /// Runs grouped where the values of the given keys stay the same.
    internal func _grouped(_ keys: [String]) -> [(attrs: _Attributes, range: Range<AttributedString.Index>)] {
      var out: [(attrs: _Attributes, range: Range<AttributedString.Index>)] = []
      for run in _runs {
        var picked: _Attributes = [:]
        for k in keys { picked[k] = run._attributes[k] }
        if let last = out.last, last.attrs == picked, last.range.upperBound == run.range.lowerBound {
          out[out.count - 1].range = last.range.lowerBound..<run.range.upperBound
        } else {
          out.append((picked, run.range))
        }
      }
      return out
    }

    public static func == (a: Runs, b: Runs) -> Bool { return a._runs == b._runs }
  }

  // ---- transforming and replacing attributes ----

  public struct SingleAttributeTransformer<T: AttributedStringKey> {
    public var range: Range<AttributedString.Index>
    internal var _value: AnyHashable?
    internal var _replacement: (name: String, value: AnyHashable)?
    public var value: T.Value? {
      get { return _value?.base as? T.Value }
      set { _value = newValue.map { AnyHashable($0) } }
    }
    public mutating func replace<U: AttributedStringKey>(with key: U.Type, value: U.Value) {
      _replacement = (U.name, AnyHashable(value))
    }
    public mutating func replace<U: AttributedStringKey>(with keyPath: KeyPath<AttributeDynamicLookup, U>, value: U.Value) {
      replace(with: U.self, value: value)
    }
  }

  public func transformingAttributes<K: AttributedStringKey>(
    _ k: K.Type, _ c: (inout SingleAttributeTransformer<K>) -> Void
  ) -> AttributedString {
    var copy = self
    for (_, range) in runs[K.self] {
      let lo = _offset(range.lowerBound), hi = _offset(range.upperBound)
      var t = SingleAttributeTransformer<K>(range: range, _value: _uniformRaw(K.name, lo, hi), _replacement: nil)
      c(&t)
      if let r = t._replacement {
        copy._set(K.name, nil, lo, hi)
        copy._set(r.name, r.value, lo, hi)
      } else {
        copy._set(K.name, t._value, lo, hi)
      }
    }
    return copy
  }
  public func transformingAttributes<K: AttributedStringKey>(
    _ k: KeyPath<AttributeDynamicLookup, K>, _ c: (inout SingleAttributeTransformer<K>) -> Void
  ) -> AttributedString {
    return transformingAttributes(K.self, c)
  }

  private func _transforming(_ names: [String], _ c: ([AnyHashable?], Range<Index>) -> [(name: String, value: AnyHashable?)]) -> AttributedString {
    var copy = self
    for (attrs, range) in runs._grouped(names) {
      let lo = _offset(range.lowerBound), hi = _offset(range.upperBound)
      for (name, value) in c(names.map { attrs[$0] }, range) { copy._set(name, value, lo, hi) }
    }
    return copy
  }
  private static func _result<K: AttributedStringKey>(_ t: SingleAttributeTransformer<K>) -> [(name: String, value: AnyHashable?)] {
    guard let r = t._replacement else { return [(K.name, t._value)] }
    return [(K.name, nil), (r.name, r.value)]
  }
  public func transformingAttributes<K1: AttributedStringKey, K2: AttributedStringKey>(
    _ k: K1.Type, _ k2: K2.Type, _ c: (inout SingleAttributeTransformer<K1>, inout SingleAttributeTransformer<K2>) -> Void
  ) -> AttributedString {
    return _transforming([K1.name, K2.name]) { v, range in
      var a = SingleAttributeTransformer<K1>(range: range, _value: v[0], _replacement: nil)
      var b = SingleAttributeTransformer<K2>(range: range, _value: v[1], _replacement: nil)
      c(&a, &b)
      return AttributedString._result(a) + AttributedString._result(b)
    }
  }
  public func transformingAttributes<K1: AttributedStringKey, K2: AttributedStringKey>(
    _ k: KeyPath<AttributeDynamicLookup, K1>, _ k2: KeyPath<AttributeDynamicLookup, K2>,
    _ c: (inout SingleAttributeTransformer<K1>, inout SingleAttributeTransformer<K2>) -> Void
  ) -> AttributedString {
    return transformingAttributes(K1.self, K2.self, c)
  }
  public func transformingAttributes<K1: AttributedStringKey, K2: AttributedStringKey, K3: AttributedStringKey>(
    _ k: K1.Type, _ k2: K2.Type, _ k3: K3.Type,
    _ c: (inout SingleAttributeTransformer<K1>, inout SingleAttributeTransformer<K2>, inout SingleAttributeTransformer<K3>) -> Void
  ) -> AttributedString {
    return _transforming([K1.name, K2.name, K3.name]) { v, range in
      var a = SingleAttributeTransformer<K1>(range: range, _value: v[0], _replacement: nil)
      var b = SingleAttributeTransformer<K2>(range: range, _value: v[1], _replacement: nil)
      var d = SingleAttributeTransformer<K3>(range: range, _value: v[2], _replacement: nil)
      c(&a, &b, &d)
      return AttributedString._result(a) + AttributedString._result(b) + AttributedString._result(d)
    }
  }
  public func transformingAttributes<K1: AttributedStringKey, K2: AttributedStringKey, K3: AttributedStringKey>(
    _ k: KeyPath<AttributeDynamicLookup, K1>, _ k2: KeyPath<AttributeDynamicLookup, K2>, _ k3: KeyPath<AttributeDynamicLookup, K3>,
    _ c: (inout SingleAttributeTransformer<K1>, inout SingleAttributeTransformer<K2>, inout SingleAttributeTransformer<K3>) -> Void
  ) -> AttributedString {
    return transformingAttributes(K1.self, K2.self, K3.self, c)
  }

  internal func _uniformRaw(_ name: String, _ lo: Int, _ hi: Int) -> AnyHashable? {
    for span in _spans(lo, hi) { return span.attrs[name] }
    return nil
  }

  /// Where a run has all of `attributes`, they are replaced by `others`.
  public mutating func replaceAttributes(_ attributes: AttributeContainer, with others: AttributeContainer) {
    guard !attributes._storage.isEmpty else { return }
    for k in _runs.indices {
      let has = attributes._storage.allSatisfy { _runs[k].attributes[$0.key] == $0.value }
      guard has else { continue }
      for key in attributes._storage.keys { _runs[k].attributes.removeValue(forKey: key) }
      for (key, v) in others._storage { _runs[k].attributes[key] = v }
    }
    _coalesce()
  }
  public func replacingAttributes(_ attributes: AttributeContainer, with others: AttributeContainer) -> AttributedString {
    var c = self
    c.replaceAttributes(attributes, with: others)
    return c
  }

  // ---- the characters, replaced as a whole ----

  internal mutating func _replaceCharacters(with new: String) {
    let old = Array(_string), now = Array(new)
    var prefix = 0
    while prefix < old.count && prefix < now.count && old[prefix] == now[prefix] { prefix += 1 }
    var suffix = 0
    while suffix < old.count - prefix && suffix < now.count - prefix
      && old[old.count - 1 - suffix] == now[now.count - 1 - suffix] { suffix += 1 }
    let removedHi = old.count - suffix
    let inserted = String(now[prefix..<(now.count - suffix)])
    // new characters take the attributes of the one before (or after, at the start)
    let attrs = prefix > 0 ? _attributes(prefix - 1, prefix) : _attributes(removedHi, removedHi + 1)
    var head = _slice(0, prefix), tail = _slice(removedHi, old.count)
    if !inserted.isEmpty {
      var piece = AttributedString(inserted)
      if !piece._runs.isEmpty { piece._runs[0].attributes = attrs }
      head._append(piece)
    }
    head._append(tail)
    tail = AttributedString()
    self = head
  }

  // ---- unicode scalars ----

  public var unicodeScalars: UnicodeScalarView {
    return UnicodeScalarView(_string, _string.startIndex, _string.endIndex)
  }
  public struct UnicodeScalarView: BidirectionalCollection, Equatable, Hashable, @unchecked Sendable {
    public typealias Element = Unicode.Scalar
    public typealias Index = AttributedString.Index
    internal let _s: String
    internal let _lo: String.Index, _hi: String.Index
    internal init(_ s: String, _ lo: String.Index, _ hi: String.Index) {
      _s = s
      _lo = lo
      _hi = hi
    }
    public var startIndex: Index { return Index(_lo) }
    public var endIndex: Index { return Index(_hi) }
    public func index(after i: Index) -> Index { return Index(_s.unicodeScalars.index(after: i._i)) }
    public func index(before i: Index) -> Index { return Index(_s.unicodeScalars.index(before: i._i)) }
    public subscript(position: Index) -> Unicode.Scalar { return _s.unicodeScalars[position._i] }
    public static func == (a: UnicodeScalarView, b: UnicodeScalarView) -> Bool {
      return a._s.unicodeScalars[a._lo..<a._hi].elementsEqual(b._s.unicodeScalars[b._lo..<b._hi])
    }
    public func hash(into h: inout Hasher) {
      for u in _s.unicodeScalars[_lo..<_hi] { h.combine(u) }
    }
  }
}

extension AttributedSubstring {
  public var runs: AttributedString.Runs { return AttributedString.Runs(_base, _lo, _hi) }
  public var unicodeScalars: AttributedString.UnicodeScalarView {
    return AttributedString.UnicodeScalarView(_base._string, startIndex._i, endIndex._i)
  }
}

extension AttributedStringProtocol {
  /// Moving an index by characters or by unicode scalars.
  public func index(_ i: AttributedString.Index, offsetByCharacters distance: Int) -> AttributedString.Index {
    return AttributedString.Index(_bnBase.index(i._i, offsetBy: distance))
  }
  public func index(_ i: AttributedString.Index, offsetByUnicodeScalars distance: Int) -> AttributedString.Index {
    return AttributedString.Index(_bnBase.unicodeScalars.index(i._i, offsetBy: distance))
  }

  /// The range of the first (or with .backwards, last) occurrence of a
  /// string within this one.
  public func range<T: StringProtocol>(of stringToFind: T, options: String.CompareOptions = [],
                                       locale: Locale? = nil) -> Range<AttributedString.Index>? {
    let base = _bnBase
    guard let r = base.range(of: String(stringToFind), options: options,
                             range: startIndex._i..<endIndex._i, locale: locale) else { return nil }
    return AttributedString.Index(r.lowerBound)..<AttributedString.Index(r.upperBound)
  }
}

extension AttributedString.Runs {
  @dynamicMemberLookup
  public struct Run: Equatable, CustomStringConvertible, @unchecked Sendable {
    internal let _attributes: _Attributes
    public let range: Range<AttributedString.Index>
    internal init(_attributes: _Attributes, range: Range<AttributedString.Index>) {
      self._attributes = _attributes
      self.range = range
    }
    public var attributes: AttributeContainer {
      var c = AttributeContainer()
      c._storage = _attributes
      return c
    }
    public subscript<K: AttributedStringKey>(_ key: K.Type) -> K.Value? {
      return _attributes[K.name]?.base as? K.Value
    }
    public subscript<K: AttributedStringKey>(dynamicMember keyPath: KeyPath<AttributeDynamicLookup, K>) -> K.Value? {
      return self[K.self]
    }
    public subscript<S: AttributeScope>(dynamicMember keyPath: KeyPath<AttributeScopes, S.Type>) -> ScopedAttributeContainer<S> {
      return ScopedAttributeContainer(_attributes)
    }
    public var description: String { return _describeContainer(_attributes) }
    public static func == (a: Run, b: Run) -> Bool { return a.range == b.range && a._attributes == b._attributes }
  }

  /// The runs of one attribute's values: (value, range) with adjacent equal
  /// values joined.
  public struct AttributesSlice1<T: AttributedStringKey>: BidirectionalCollection, @unchecked Sendable {
    public typealias Element = (T.Value?, Range<AttributedString.Index>)
    public typealias Index = Int
    internal let _items: [(attrs: _Attributes, range: Range<AttributedString.Index>)]
    internal init(_ runs: AttributedString.Runs) { _items = runs._grouped([T.name]) }
    public struct Iterator: IteratorProtocol {
      internal var _slice: AttributesSlice1
      internal var _at = 0
      public mutating func next() -> Element? {
        guard _at < _slice.endIndex else { return nil }
        defer { _at += 1 }
        return _slice[_at]
      }
      public typealias Element = (T.Value?, Range<AttributedString.Index>)
    }
    public func makeIterator() -> Iterator { return Iterator(_slice: self) }
    public var startIndex: Int { return 0 }
    public var endIndex: Int { return _items.count }
    public func index(after i: Int) -> Int { return i + 1 }
    public func index(before i: Int) -> Int { return i - 1 }
    public subscript(position: Int) -> Element {
      let item = _items[position]
      return (item.attrs[T.name]?.base as? T.Value, item.range)
    }
  }
  public struct AttributesSlice2<T: AttributedStringKey, U: AttributedStringKey>: BidirectionalCollection, @unchecked Sendable {
    public typealias Element = (T.Value?, U.Value?, Range<AttributedString.Index>)
    public typealias Index = Int
    internal let _items: [(attrs: _Attributes, range: Range<AttributedString.Index>)]
    internal init(_ runs: AttributedString.Runs) { _items = runs._grouped([T.name, U.name]) }
    public struct Iterator: IteratorProtocol {
      internal var _slice: AttributesSlice2
      internal var _at = 0
      public mutating func next() -> Element? {
        guard _at < _slice.endIndex else { return nil }
        defer { _at += 1 }
        return _slice[_at]
      }
      public typealias Element = (T.Value?, U.Value?, Range<AttributedString.Index>)
    }
    public func makeIterator() -> Iterator { return Iterator(_slice: self) }
    public var startIndex: Int { return 0 }
    public var endIndex: Int { return _items.count }
    public func index(after i: Int) -> Int { return i + 1 }
    public func index(before i: Int) -> Int { return i - 1 }
    public subscript(position: Int) -> Element {
      let item = _items[position]
      return (item.attrs[T.name]?.base as? T.Value, item.attrs[U.name]?.base as? U.Value, item.range)
    }
  }
}
