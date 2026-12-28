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
