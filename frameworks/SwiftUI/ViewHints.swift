// Badges, the size buttons take, and backgrounds that reach past a view.

import CoreGraphics

/// How wide a button is beside its label.
public struct ButtonSizing: Hashable, Sendable {
  let id: Int
  public static let automatic = ButtonSizing(id: 0)
  /// As wide as the label needs.
  public static let fitted = ButtonSizing(id: 1)
  /// As wide as there is room.
  public static let flexible = ButtonSizing(id: 2)
}
struct _ButtonSizingKey: EnvironmentKey { static let defaultValue = ButtonSizing.automatic }
extension EnvironmentValues {
  public var buttonSizing: ButtonSizing {
    get { return self[_ButtonSizingKey.self] }
    set { self[_ButtonSizingKey.self] = newValue }
  }
}

/// (Shown at the end of list rows; a tab strip or menu here leaves it out.)
struct _BadgeTraitKey: _ViewTraitKey { static var defaultValue: Text? { return nil } }

extension View {
  public func buttonSizing(_ sizing: ButtonSizing) -> some View { return environment(\.buttonSizing, sizing) }
  /// (0 shows none.)
  public func badge(_ count: Int) -> some View { return _trait(_BadgeTraitKey.self, count == 0 ? nil : Text(verbatim: String(count))) }
  public func badge(_ label: Text?) -> some View { return _trait(_BadgeTraitKey.self, label) }
  public func badge(_ key: LocalizedStringKey?) -> some View { return _trait(_BadgeTraitKey.self, key.map { Text($0) }) }
  @_disfavoredOverload
  public func badge<S: StringProtocol>(_ label: S?) -> some View { return _trait(_BadgeTraitKey.self, label.map { Text($0) }) }
  /// Copies of the view fill the edges a safe area keeps free. Windows here
  /// have none, so there is nothing to fill.
  public func backgroundExtensionEffect() -> some View { return clipped() }
  public func backgroundExtensionEffect(isEnabled: Bool) -> some View { return clipped(antialiased: !isEnabled) }
}

extension View {
  // (Under the name it has where the closure's being Sendable is part of it.)
  @_silgen_name("$s7SwiftUI4ViewPAAE4task2id8priority_Qrqd___ScPyyYaYbctSQRd__lF")
  public func _sendableTask<T: Equatable>(id value: T, priority: TaskPriority, _ action: @escaping @Sendable () async -> Void) -> some View {
    return task(id: value, priority: priority, action)
  }
}
