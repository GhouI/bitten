// Accessibility modifiers: kept, not acted on.

public struct AccessibilityTraits: SetAlgebra, Sendable {
  var bits: UInt64
  public init() { bits = 0 }
  init(bits: UInt64) { self.bits = bits }
  public static let isButton = AccessibilityTraits(bits: 1)
  public static let isHeader = AccessibilityTraits(bits: 2)
  public static let isSelected = AccessibilityTraits(bits: 4)
  public static let isLink = AccessibilityTraits(bits: 8)
  public static let isSearchField = AccessibilityTraits(bits: 16)
  public static let isImage = AccessibilityTraits(bits: 32)
  public static let playsSound = AccessibilityTraits(bits: 64)
  public static let isKeyboardKey = AccessibilityTraits(bits: 128)
  public static let isStaticText = AccessibilityTraits(bits: 256)
  public static let isSummaryElement = AccessibilityTraits(bits: 512)
  public static let updatesFrequently = AccessibilityTraits(bits: 1024)
  public static let startsMediaSession = AccessibilityTraits(bits: 2048)
  public static let allowsDirectInteraction = AccessibilityTraits(bits: 4096)
  public static let causesPageTurn = AccessibilityTraits(bits: 8192)
  public static let isModal = AccessibilityTraits(bits: 16384)
  public static let isToggle = AccessibilityTraits(bits: 32768)
  public func contains(_ m: AccessibilityTraits) -> Bool { return bits & m.bits == m.bits }
  public func union(_ o: AccessibilityTraits) -> AccessibilityTraits { return AccessibilityTraits(bits: bits | o.bits) }
  public func intersection(_ o: AccessibilityTraits) -> AccessibilityTraits { return AccessibilityTraits(bits: bits & o.bits) }
  public func symmetricDifference(_ o: AccessibilityTraits) -> AccessibilityTraits { return AccessibilityTraits(bits: bits ^ o.bits) }
  public mutating func insert(_ m: AccessibilityTraits) -> (inserted: Bool, memberAfterInsert: AccessibilityTraits) {
    let had = contains(m)
    bits |= m.bits
    return (!had, m)
  }
  public mutating func remove(_ m: AccessibilityTraits) -> AccessibilityTraits? {
    let had = contains(m)
    bits &= ~m.bits
    return had ? m : nil
  }
  public mutating func update(with m: AccessibilityTraits) -> AccessibilityTraits? {
    let had = contains(m)
    bits |= m.bits
    return had ? m : nil
  }
  public mutating func formUnion(_ o: AccessibilityTraits) { bits |= o.bits }
  public mutating func formIntersection(_ o: AccessibilityTraits) { bits &= o.bits }
  public mutating func formSymmetricDifference(_ o: AccessibilityTraits) { bits ^= o.bits }
  public static func == (a: AccessibilityTraits, b: AccessibilityTraits) -> Bool { return a.bits == b.bits }
}
public struct AccessibilityChildBehavior: Hashable, Sendable {
  let id: Int
  public static let ignore = AccessibilityChildBehavior(id: 0)
  public static let contain = AccessibilityChildBehavior(id: 1)
  public static let combine = AccessibilityChildBehavior(id: 2)
}
public enum AccessibilityAdjustmentDirection: Hashable, Sendable { case increment, decrement }
public struct AccessibilityActionKind: Equatable, Sendable {
  let id: Int
  public static let `default` = AccessibilityActionKind(id: 0)
  public static let escape = AccessibilityActionKind(id: 1)
  public static let magicTap = AccessibilityActionKind(id: 2)
  public init(named name: Text) { id = 3 }
  init(id: Int) { self.id = id }
}

/// The assistive technologies a focus state can be about.
public struct AccessibilityTechnologies: SetAlgebra, Sendable {
  private var bits: UInt
  public init() { bits = 0 }
  private init(bits: UInt) { self.bits = bits }
  public static var voiceOver: AccessibilityTechnologies { return AccessibilityTechnologies(bits: 1) }
  public static var switchControl: AccessibilityTechnologies { return AccessibilityTechnologies(bits: 2) }
  public func contains(_ m: AccessibilityTechnologies) -> Bool { return bits & m.bits == m.bits }
  public func union(_ o: AccessibilityTechnologies) -> AccessibilityTechnologies { return .init(bits: bits | o.bits) }
  public func intersection(_ o: AccessibilityTechnologies) -> AccessibilityTechnologies { return .init(bits: bits & o.bits) }
  public func symmetricDifference(_ o: AccessibilityTechnologies) -> AccessibilityTechnologies { return .init(bits: bits ^ o.bits) }
  public mutating func insert(_ m: AccessibilityTechnologies) -> (inserted: Bool, memberAfterInsert: AccessibilityTechnologies) {
    let had = contains(m)
    bits |= m.bits
    return (!had, m)
  }
  public mutating func remove(_ m: AccessibilityTechnologies) -> AccessibilityTechnologies? {
    let had = intersection(m)
    bits &= ~m.bits
    return had.bits == 0 ? nil : had
  }
  public mutating func update(with m: AccessibilityTechnologies) -> AccessibilityTechnologies? { return insert(m).inserted ? nil : m }
  public mutating func formUnion(_ o: AccessibilityTechnologies) { bits |= o.bits }
  public mutating func formIntersection(_ o: AccessibilityTechnologies) { bits &= o.bits }
  public mutating func formSymmetricDifference(_ o: AccessibilityTechnologies) { bits ^= o.bits }
}

/// Which element an assistive technology is on. None runs here, so the
/// state is that of no focus, and asking for the focus finds nobody to
/// give it: it stays as it is.
@propertyWrapper @frozen
public struct AccessibilityFocusState<Value: Hashable>: DynamicProperty {
  // Programs copy these themselves, in macOS's order: the technologies, the
  // value, where it is kept (nowhere) and the value it resets to.
  @usableFromInline internal var _technologies: AccessibilityTechnologies?
  @usableFromInline internal var _value: Value
  @usableFromInline internal var _location: AnyLocation<Value>?
  @usableFromInline internal var _reset: Value
  private init(_ technologies: AccessibilityTechnologies?, _ value: Value) {
    _technologies = technologies
    _value = value
    _location = nil
    _reset = value
  }
  // (Programs pass this in registers: it is a SwiftUI Binding and no more.)
  @propertyWrapper @frozen
  public struct Binding {
    @usableFromInline internal var binding: SwiftUI.Binding<Value>
    public var wrappedValue: Value {
      get { return binding.wrappedValue }
      nonmutating set { binding.wrappedValue = newValue }
    }
    public var projectedValue: Binding { return self }
  }
  public var wrappedValue: Value {
    get { return _value }
    nonmutating set {}
  }
  public var projectedValue: Binding { return Binding(binding: .constant(_value)) }
  public init() where Value == Bool { self.init(nil, false) }
  public init(for technologies: AccessibilityTechnologies) where Value == Bool { self.init(technologies, false) }
  public init<T: Hashable>() where Value == T? { self.init(nil, nil) }
  public init<T: Hashable>(for technologies: AccessibilityTechnologies) where Value == T? { self.init(technologies, nil) }
}
extension View {
  public func accessibilityFocused(_ condition: AccessibilityFocusState<Bool>.Binding) -> some View { return self }
  public func accessibilityFocused<V: Hashable>(_ binding: AccessibilityFocusState<V>.Binding, equals value: V) -> some View {
    return self
  }
}

/// Accessibility attributes are accepted and dropped: nothing reads them.
public struct AccessibilityAttachmentModifier: ViewModifier {
  public typealias Body = Never
  public func body(content: Content) -> Never { fatalError("no body") }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return body(_Graph(), inputs)
  }
}

extension View {
  /// (What stands for the view to assistive technology is dropped too.)
  public func accessibilityRepresentation<V: View>(@ViewBuilder representation: () -> V) -> some View { return self }
  public func accessibilityValue<S: StringProtocol>(_ value: S) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityHint<S: StringProtocol>(_ hint: S) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityLabel(_ label: Text) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityLabel(_ label: LocalizedStringKey) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityLabel<S: StringProtocol>(_ label: S) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityHint(_ hint: Text) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityHint(_ hint: LocalizedStringKey) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityValue(_ value: Text) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityValue(_ value: LocalizedStringKey) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityIdentifier(_ identifier: String) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityHidden(_ hidden: Bool) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityAddTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityRemoveTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
  public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View { return self }
  public func accessibilityActions<C: View>(@ViewBuilder _ content: () -> C) -> some View { return self }
  public func accessibilityAction(_ actionKind: AccessibilityActionKind = .default, _ handler: @escaping () -> Void)
    -> ModifiedContent<Self, AccessibilityAttachmentModifier> {
    return modifier(AccessibilityAttachmentModifier())
  }
}
extension ModifiedContent where Modifier == AccessibilityAttachmentModifier {
  public func accessibilityLabel(_ label: Text) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityLabel(_ label: LocalizedStringKey) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityHint(_ hint: Text) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityHint(_ hint: LocalizedStringKey) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityValue(_ value: Text) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityValue(_ value: LocalizedStringKey) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityAddTraits(_ traits: AccessibilityTraits) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityHidden(_ hidden: Bool) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityIdentifier(_ identifier: String) -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityAdjustableAction(_ handler: @escaping (AccessibilityAdjustmentDirection) -> Void)
    -> ModifiedContent<Content, Modifier> { return self }
  public func accessibilityAction(_ actionKind: AccessibilityActionKind = .default, _ handler: @escaping () -> Void)
    -> ModifiedContent<Content, Modifier> { return self }
}
