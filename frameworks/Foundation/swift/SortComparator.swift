// Sorting with comparators: SortComparator, SortOrder, KeyPathComparator
// and the sort(using:)/sorted(using:) entry points.

@frozen public enum SortOrder: Hashable, Codable, Sendable {
  case forward
  case reverse
}

public protocol SortComparator<Compared>: Hashable {
  associatedtype Compared
  func compare(_ lhs: Compared, _ rhs: Compared) -> ComparisonResult
  var order: SortOrder { get set }
}

extension ComparisonResult {
  internal func _ordered(_ order: SortOrder) -> ComparisonResult {
    guard order == .reverse else { return self }
    switch self {
    case .orderedAscending: return .orderedDescending
    case .orderedDescending: return .orderedAscending
    default: return self
    }
  }
}

/// Compares values by the Comparable value at a key path.
public struct KeyPathComparator<Compared>: SortComparator {
  public let keyPath: PartialKeyPath<Compared>
  public var order: SortOrder
  private let _compare: (Compared, Compared) -> ComparisonResult
  public init<Value: Comparable>(_ keyPath: KeyPath<Compared, Value>, order: SortOrder = .forward) {
    self.keyPath = keyPath
    self.order = order
    _compare = { a, b in
      let x = a[keyPath: keyPath], y = b[keyPath: keyPath]
      return x < y ? .orderedAscending : (y < x ? .orderedDescending : .orderedSame)
    }
  }
  public init<Value: Comparable>(_ keyPath: KeyPath<Compared, Value?>, order: SortOrder = .forward) {
    self.keyPath = keyPath
    self.order = order
    _compare = { a, b in
      switch (a[keyPath: keyPath], b[keyPath: keyPath]) {
      case let (x?, y?): return x < y ? .orderedAscending : (y < x ? .orderedDescending : .orderedSame)
      case (nil, nil): return .orderedSame
      case (nil, _): return .orderedAscending
      case (_, nil): return .orderedDescending
      }
    }
  }
  /// The value at the key path compared by another comparator (its own
  /// order replaced by this one's).
  public init<Value, C: SortComparator>(_ keyPath: KeyPath<Compared, Value>, comparator: C, order: SortOrder = .forward)
    where C.Compared == Value {
    self.keyPath = keyPath
    self.order = order
    var forward = comparator
    forward.order = .forward
    _compare = { a, b in forward.compare(a[keyPath: keyPath], b[keyPath: keyPath]) }
  }
  public init<Value, C: SortComparator>(_ keyPath: KeyPath<Compared, Value?>, comparator: C, order: SortOrder = .forward)
    where C.Compared == Value {
    self.keyPath = keyPath
    self.order = order
    var forward = comparator
    forward.order = .forward
    _compare = { a, b in
      switch (a[keyPath: keyPath], b[keyPath: keyPath]) {
      case let (x?, y?): return forward.compare(x, y)
      case (nil, nil): return .orderedSame
      case (nil, _): return .orderedAscending
      case (_, nil): return .orderedDescending
      }
    }
  }
  public func compare(_ lhs: Compared, _ rhs: Compared) -> ComparisonResult {
    return _compare(lhs, rhs)._ordered(order)
  }
  public static func == (a: KeyPathComparator, b: KeyPathComparator) -> Bool {
    return a.keyPath == b.keyPath && a.order == b.order
  }
  public func hash(into h: inout Hasher) {
    h.combine(keyPath)
    h.combine(order)
  }
}

extension KeyPathComparator {
  public init<Value, C: SortComparator>(_ keyPath: KeyPath<Compared, Value>, comparator: C) where C.Compared == Value {
    self.init(keyPath, comparator: comparator, order: comparator.order)
  }
  public init<Value, C: SortComparator>(_ keyPath: KeyPath<Compared, Value?>, comparator: C) where C.Compared == Value {
    self.init(keyPath, comparator: comparator, order: comparator.order)
  }
}

extension Sequence {
  public func sorted<C: SortComparator>(using comparator: C) -> [Element] where C.Compared == Element {
    return sorted { comparator.compare($0, $1) == .orderedAscending }
  }
  public func sorted<S: Sequence, C: SortComparator>(using comparators: S) -> [Element]
    where S.Element == C, C.Compared == Element {
    let cs = Array(comparators)
    return sorted { a, b in
      for c in cs {
        let r = c.compare(a, b)
        if r != .orderedSame { return r == .orderedAscending }
      }
      return false
    }
  }
}

extension MutableCollection where Self: RandomAccessCollection {
  public mutating func sort<C: SortComparator>(using comparator: C) where C.Compared == Element {
    sort { comparator.compare($0, $1) == .orderedAscending }
  }
  public mutating func sort<S: Sequence, C: SortComparator>(using comparators: S)
    where S.Element == C, C.Compared == Element {
    let cs = Array(comparators)
    sort { a, b in
      for c in cs {
        let r = c.compare(a, b)
        if r != .orderedSame { return r == .orderedAscending }
      }
      return false
    }
  }
}

/// Columns and tables that do not sort use Never.
extension Never: SortComparator {
  public typealias Compared = Never
  public func compare(_ lhs: Never, _ rhs: Never) -> ComparisonResult {}
  public var order: SortOrder {
    get { return .forward }
    set {}
  }
}

/// Compares Comparable values themselves.
public struct ComparableComparator<Compared: Comparable>: SortComparator, Sendable {
  public var order: SortOrder
  public init(order: SortOrder = .forward) { self.order = order }
  public func compare(_ lhs: Compared, _ rhs: Compared) -> ComparisonResult {
    let r: ComparisonResult = lhs < rhs ? .orderedAscending : rhs < lhs ? .orderedDescending : .orderedSame
    return r._ordered(order)
  }
}

extension String {
  /// Strings compared with a set of options, localized or not (the
  /// comparisons a table of strings sorts with).
  public struct StandardComparator: SortComparator, Codable, Sendable {
    public let options: String.CompareOptions
    public let isLocalized: Bool
    public var order: SortOrder

    public static let lexical = StandardComparator(options: [], isLocalized: false)
    public static let localized = StandardComparator(options: [], isLocalized: true)
    public static let localizedStandard = StandardComparator(options: [.caseInsensitive, .numeric, .widthInsensitive,
                                                                       .forcedOrdering], isLocalized: true)

    public init(_ base: StandardComparator, order: SortOrder = .forward) {
      self.options = base.options
      self.isLocalized = base.isLocalized
      self.order = order
    }
    internal init(options: String.CompareOptions, isLocalized: Bool, order: SortOrder = .forward) {
      self.options = options
      self.isLocalized = isLocalized
      self.order = order
    }
    public func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
      let r: ComparisonResult
      if isLocalized && options.contains(.numeric) && options.contains(.caseInsensitive) {
        r = lhs.localizedStandardCompare(rhs)
      } else if isLocalized {
        r = lhs.compare(rhs, options: options, range: nil, locale: Locale.current)
      } else {
        r = lhs.compare(rhs, options: options)
      }
      return r._ordered(order)
    }
    public static func == (a: Self, b: Self) -> Bool {
      return a.options.rawValue == b.options.rawValue && a.isLocalized == b.isLocalized && a.order == b.order
    }
    public func hash(into h: inout Hasher) { h.combine(options.rawValue); h.combine(isLocalized); h.combine(order) }
    enum CodingKeys: String, CodingKey { case options, isLocalized, order }
    public init(from decoder: Decoder) throws {
      let c = try decoder.container(keyedBy: CodingKeys.self)
      options = String.CompareOptions(rawValue: try c.decode(UInt.self, forKey: .options))
      isLocalized = try c.decode(Bool.self, forKey: .isLocalized)
      order = try c.decode(SortOrder.self, forKey: .order)
    }
    public func encode(to encoder: Encoder) throws {
      var c = encoder.container(keyedBy: CodingKeys.self)
      try c.encode(options.rawValue, forKey: .options)
      try c.encode(isLocalized, forKey: .isLocalized)
      try c.encode(order, forKey: .order)
    }
  }

  /// Strings compared with options in a locale (nil: not localized).
  public struct Comparator: SortComparator, Sendable {
    public let options: String.CompareOptions
    public let locale: Locale?
    public var order: SortOrder
    public init(options: String.CompareOptions = [], locale: Locale? = nil, order: SortOrder = .forward) {
      self.options = options
      self.locale = locale
      self.order = order
    }
    public init(_ standardComparator: StandardComparator) {
      self.init(options: standardComparator.options, locale: standardComparator.isLocalized ? .current : nil,
                order: standardComparator.order)
    }
    public func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
      return lhs.compare(rhs, options: options, range: nil, locale: locale)._ordered(order)
    }
    public static func == (a: Self, b: Self) -> Bool {
      return a.options.rawValue == b.options.rawValue && a.locale == b.locale && a.order == b.order
    }
    public func hash(into h: inout Hasher) { h.combine(options.rawValue); h.combine(locale); h.combine(order) }
  }
}

extension SortComparator where Self == String.Comparator {
  @_disfavoredOverload public static var localizedStandard: String.Comparator { return String.Comparator(.localizedStandard) }
  @_disfavoredOverload public static var localized: String.Comparator { return String.Comparator(.localized) }
}
extension SortComparator where Self == String.StandardComparator {
  public static var localizedStandard: String.StandardComparator { return .localizedStandard }
  public static var localized: String.StandardComparator { return .localized }
}
