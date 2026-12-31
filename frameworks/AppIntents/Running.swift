// How and where an intent runs, what it depends on, and how it fails.
import AppKit
import Foundation

public struct IntentModes: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static var background: IntentModes { return IntentModes(rawValue: 1) }
  public static var foreground: IntentModes { return .foreground(.immediate) }
  public static func foreground(_ mode: IntentModes.ForegroundMode) -> IntentModes { return IntentModes(rawValue: 2 << mode.rank) }

  public struct ForegroundMode: Hashable, Sendable {
    internal let rank: Int
    public static var immediate: ForegroundMode { return ForegroundMode(rank: 0) }
    public static var dynamic: ForegroundMode { return ForegroundMode(rank: 1) }
    public static var deferred: ForegroundMode { return ForegroundMode(rank: 2) }
  }
  public struct Current: Hashable, Sendable {
    internal let inForeground: Bool
    public let canContinueInForeground: Bool
    public static var background: Current { return Current(inForeground: false, canContinueInForeground: false) }
    public static var foreground: Current { return Current(inForeground: true, canContinueInForeground: true) }
    public static func == (a: Current, b: Current) -> Bool { return a.inForeground == b.inForeground }
    public func hash(into hasher: inout Hasher) { hasher.combine(inForeground) }
  }
}

public struct IntentExecutionTargets: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static var main: IntentExecutionTargets { return IntentExecutionTargets(rawValue: 1) }
  public static var appIntentsExtension: IntentExecutionTargets { return IntentExecutionTargets(rawValue: 2) }
  public static var widgetKitExtension: IntentExecutionTargets { return IntentExecutionTargets(rawValue: 4) }
  public static var `default`: IntentExecutionTargets { return [.main, .appIntentsExtension, .widgetKitExtension] }
}

public struct IntentSystemContext: Sendable {
  public let currentMode: IntentModes.Current
  public var isVoiceOnly: Bool { return false }
  public var locale: Locale { return Locale.current }
  public let preciseTimestamp: Date?
}

public protocol CustomAppIntentErrorConvertible: Error {
  var appIntentError: AppIntentError { get }
}
public struct AppIntentError: Error, CustomLocalizedStringResourceConvertible, @unchecked Sendable {
  internal enum Kind { case described, restart, needsValue }
  internal let kind: Kind
  /// The error this one stands for, when it was made from one.
  internal let underlying: (any Error)?
  public let localizedStringResource: LocalizedStringResource

  internal init(kind: Kind, _ text: LocalizedStringResource, underlying: (any Error)? = nil) {
    self.kind = kind
    self.underlying = underlying
    localizedStringResource = text
  }
  public init(description: LocalizedStringResource) { self.init(kind: .described, description) }
  public init(predefinedError: AppIntentError, description: LocalizedStringResource) {
    self.init(kind: predefinedError.kind, description, underlying: predefinedError.underlying)
  }
  public init(wrapping error: some CustomAppIntentErrorConvertible) { self = error.appIntentError }
  public init(wrapping error: some CustomLocalizedStringResourceConvertible & Error) {
    self.init(kind: .described, error.localizedStringResource, underlying: error)
  }
  public static var restartPerform: AppIntentError { return AppIntentError(kind: .restart, "The action has to start again.") }
}
extension AppIntentError: LocalizedError {
  public var errorDescription: String? { return String(localized: localizedStringResource) }
}

extension AppIntent {
  /// Intents only run here when the program itself performs them.
  public var systemContext: IntentSystemContext { return IntentSystemContext(currentMode: .foreground, preciseTimestamp: Date()) }

  /// Asking is the system's part, and no system asks here, so nothing is confirmed.
  public func requestConfirmation() async throws { throw AppIntentError(description: "There is no way to ask for confirmation.") }

  public func continueInForeground(_ dialog: IntentDialog? = nil, alwaysConfirm: Bool = true) async throws {
    await MainActor.run { NSApplication.shared.activate() }
  }
}

// ---- dependencies --------------------------------------------------------------------

/// The objects intents ask for, made when first needed.
public final class AppDependencyManager: @unchecked Sendable {
  public static let shared = AppDependencyManager()
  public enum Error: Swift.Error {
    case missingDependency
  }
  internal enum Provider {
    case ready(Any)
    case make(() throws -> Any)
    case makeLater(() async throws -> Any)
  }
  private let lock = NSRecursiveLock()
  private var providers: [AnyHashable: Provider] = [:]

  public init() {}

  internal static func _key<D>(_ key: AnyHashable?, _: D.Type) -> AnyHashable { return key ?? AnyHashable(ObjectIdentifier(D.self)) }
  private func set(_ key: AnyHashable, _ provider: Provider) {
    lock.lock()
    defer { lock.unlock() }
    providers[key] = provider
  }
  public func add<Dependency: Sendable>(key: AnyHashable? = nil, dependency: @autoclosure @escaping () -> Dependency) {
    set(AppDependencyManager._key(key, Dependency.self), .make(dependency))
  }
  @_disfavoredOverload
  public func add<Dependency: Sendable>(key: AnyHashable? = nil, dependency: @autoclosure @escaping () -> () throws -> Dependency) {
    set(AppDependencyManager._key(key, Dependency.self), .make { try dependency()() })
  }
  public func add<Dependency: Sendable>(key: AnyHashable? = nil, dependency: @escaping () async throws -> Dependency) {
    set(AppDependencyManager._key(key, Dependency.self), .makeLater(dependency))
  }

  internal func _resolve<D>(_ key: AnyHashable?, _: D.Type) throws -> D {
    lock.lock()
    defer { lock.unlock() }
    let key = AppDependencyManager._key(key, D.self)
    let value: Any
    switch providers[key] {
    case .ready(let v)?: return try AppDependencyManager._cast(v)
    case .make(let body)?: value = try body()
    case .makeLater(let body)?: value = try AppDependencyManager._wait(body)
    case nil: throw Error.missingDependency
    }
    providers[key] = .ready(value)
    return try AppDependencyManager._cast(value)
  }
  private static func _cast<D>(_ value: Any) throws -> D {
    guard let d = value as? D else { throw Error.missingDependency }
    return d
  }
  private static func _wait(_ body: @escaping () async throws -> Any) throws -> Any {
    final class Box: @unchecked Sendable { var result: Result<Any, any Swift.Error>? }
    let box = Box(), done = DispatchSemaphore(value: 0)
    let work: @Sendable () async -> Void = {
      do { box.result = .success(try await body()) } catch { box.result = .failure(error) }
      done.signal()
    }
    Task.detached(operation: work)
    done.wait()
    return try box.result!.get()
  }
}

@propertyWrapper
public final class AppDependency<Value: Sendable>: @unchecked Sendable {
  internal let _key: AnyHashable?
  internal let _manager: AppDependencyManager
  internal let _default: (() -> Value)?
  internal init(_key: AnyHashable?, _manager: AppDependencyManager, _default: (() -> Value)?) {
    self._key = _key
    self._manager = _manager
    self._default = _default
  }
  public convenience init(key: AnyHashable? = nil, manager: AppDependencyManager = .shared) {
    self.init(_key: key, _manager: manager, _default: nil)
  }
  public convenience init(key: AnyHashable? = nil, manager: AppDependencyManager = .shared, default value: @autoclosure @escaping () -> Value) {
    self.init(_key: key, _manager: manager, _default: value)
  }
  public var wrappedValue: Value {
    do { return try _manager._resolve(_key, Value.self) } catch {
      if let value = _default { return value() }
      fatalError("AppIntents: no \(Value.self) was added to the dependency manager")
    }
  }
  public var projectedValue: AppDependency<Value> { return self }
}

// ---- parameters that depend on others ----------------------------------------------

/// An intent whose chosen parameters all have values.
@dynamicMemberLookup
public final class IntentProjection<Intent: AppIntent>: @unchecked Sendable {
  internal let _intent: Intent
  internal init(_ intent: Intent) { _intent = intent }
  public subscript<Value: _IntentValue>(dynamicMember keyPath: KeyPath<Intent, Value>) -> Value.UnwrappedType {
    guard let v = _intent[keyPath: keyPath] as? Value.UnwrappedType else { fatalError("AppIntents: \(keyPath) has no value") }
    return v
  }
}
/// The intent being filled in, seen by an options provider. Nothing fills
/// intents in here, so there is none.
@propertyWrapper
public final class IntentParameterDependency<Intent: AppIntent>: @unchecked Sendable {
  internal let _parameters: [PartialKeyPath<Intent>]
  internal init(_parameters: [PartialKeyPath<Intent>]) { self._parameters = _parameters }
  public var wrappedValue: IntentProjection<Intent>? { return nil }

  public convenience init<V0: _IntentValue & Sendable, P0: IntentParameter<V0>>(_ p0: KeyPath<Intent, P0>) { self.init(_parameters: [p0]) }
  public convenience init<V0: _IntentValue & Sendable, P0: IntentParameter<V0>, V1: _IntentValue & Sendable, P1: IntentParameter<V1>>(
    _ p0: KeyPath<Intent, P0>, _ p1: KeyPath<Intent, P1>) { self.init(_parameters: [p0, p1]) }
  public convenience init<V0: _IntentValue & Sendable, P0: IntentParameter<V0>, V1: _IntentValue & Sendable, P1: IntentParameter<V1>,
                          V2: _IntentValue & Sendable, P2: IntentParameter<V2>>(
    _ p0: KeyPath<Intent, P0>, _ p1: KeyPath<Intent, P1>, _ p2: KeyPath<Intent, P2>) { self.init(_parameters: [p0, p1, p2]) }
  public convenience init<V0: _IntentValue & Sendable, P0: IntentParameter<V0>, V1: _IntentValue & Sendable, P1: IntentParameter<V1>,
                          V2: _IntentValue & Sendable, P2: IntentParameter<V2>, V3: _IntentValue & Sendable, P3: IntentParameter<V3>>(
    _ p0: KeyPath<Intent, P0>, _ p1: KeyPath<Intent, P1>, _ p2: KeyPath<Intent, P2>, _ p3: KeyPath<Intent, P3>) {
    self.init(_parameters: [p0, p1, p2, p3])
  }
}

// ---- kinds of intent ------------------------------------------------------------------

public protocol SystemIntent: AppIntent {}
public protocol LiveActivityIntent: SystemIntent {}

/// An intent that took over from one of SiriKit's, and answers to its name.
public protocol CustomIntentMigratedAppIntent: AppIntent {
  static var intentClassName: String { get }
}
extension CustomIntentMigratedAppIntent {
  public static var persistentIdentifier: String { return intentClassName }
}

/// Settings of a widget; it is never performed.
public protocol WidgetConfigurationIntent: AppIntent {
  associatedtype NeverResult = Never
}
extension WidgetConfigurationIntent {
  public func perform() async throws -> Never { fatalError("AppIntents: a widget's configuration is not performed") }
}

extension Never: IntentResult {}
extension Never: _IntentValue {
  public typealias ValueType = Never
  public typealias UnwrappedType = Never
  public static var defaultResolverSpecification: EmptyResolverSpecification<Never> { return .init() }
}
extension Never: AppIntent {
  public static var title: LocalizedStringResource { return "Never" }
  public init() { fatalError("Never has no values") }
  public func perform() async throws -> Never { switch self {} }
}
