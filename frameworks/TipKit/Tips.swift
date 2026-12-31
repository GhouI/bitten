// TipKit: hints about a program's features, and when each is to be seen. What a
// tip says and its conditions are the program's; the store (TipStore.swift) keeps
// what happened, and the views (TipView.swift, TipAppKit.swift) show it.
import Foundation
import Observation
import SwiftUI

public protocol TipOption: Sendable {}

public protocol Tip: Identifiable, Sendable {
  typealias Rule = Tips.Rule
  typealias Event = Tips.Event
  typealias Option = TipOption
  typealias IgnoresDisplayFrequency = Tips.IgnoresDisplayFrequency
  typealias MaxDisplayCount = Tips.MaxDisplayCount
  typealias MaxDisplayDuration = Tips.MaxDisplayDuration
  typealias Action = Tips.Action
  typealias Status = Tips.Status
  typealias InvalidationReason = Tips.InvalidationReason

  var id: String { get }
  var title: Text { get }
  var message: Text? { get }
  var image: Image? { get }
  @Tips.RuleBuilder var rules: [Tips.Rule] { get }
  @Tips.OptionsBuilder var options: [any TipOption] { get }
  @Tips.ActionBuilder var actions: [Tips.Action] { get }
}
extension Tip {
  public var id: String { return String(describing: Self.self) }
  public var message: Text? { return nil }
  public var image: Image? { return nil }
  public var rules: [Tips.Rule] { return [] }
  public var options: [any TipOption] { return [] }
  public var actions: [Tips.Action] { return [] }

  public var status: Tips.Status { return Store.shared.status(of: self) }
  public var shouldDisplay: Bool { return status == .available }
  /// The status now, and then each time it becomes another.
  public var statusUpdates: AsyncStream<Tips.Status> {
    return Store.shared.updates { status }
  }
  public var shouldDisplayUpdates: AsyncMapSequence<AsyncStream<Tips.Status>, Bool> { return statusUpdates.map { $0 == .available } }
  public func invalidate(reason: Tips.InvalidationReason) { Store.shared.invalidate(id, reason) }
  public func resetEligibility() async { Store.shared.reset(id) }
}

public struct AnyTip: Tip {
  let tip: any Tip
  public init(_ tip: any Tip) { self.tip = (tip as? AnyTip)?.tip ?? tip }
  public var id: String { return tip.id }
  public var title: Text { return tip.title }
  public var message: Text? { return tip.message }
  public var image: Image? { return tip.image }
  public var rules: [Tips.Rule] { return tip.rules }
  public var options: [any TipOption] { return tip.options }
  public var actions: [Tips.Action] { return tip.actions }
}

public struct TipKitError: Error, Hashable, Sendable, CustomStringConvertible, LocalizedError {
  public let description: String
  public var errorDescription: String? { return description }
  public static let invalidPredicateValueType = TipKitError(description: "The rule compares values of a type that rules cannot use.")
  public static let missingGroupContainerEntitlements = TipKitError(description: "The program has no container for this app group.")
  public static let tipsDatastoreAlreadyConfigured = TipKitError(description: "The tips datastore is already configured.")
}

@frozen public enum Tips {
  public enum InvalidationReason: Hashable, Codable, Sendable { case actionPerformed, displayCountExceeded, displayDurationExceeded, tipClosed }
  public enum Status: Hashable, Codable, Sendable {
    case pending
    case available
    case invalidated(Tips.InvalidationReason)
  }

  /// Reads what the program's tips did before. Until this is called no tip is available.
  public static func configure(_ configuration: [Tips.ConfigurationOption] = []) throws { try Store.shared.configure(configuration) }
  public static func resetDatastore() throws { try Store.shared.resetAll() }
  public static func showAllTipsForTesting() { Store.shared.test { $0 = Store.Testing(all: true) } }
  public static func showTipsForTesting(_ tips: [any Tip.Type]) {
    Store.shared.test { t in tips.forEach { t.each[ObjectIdentifier($0)] = true } }
  }
  public static func hideAllTipsForTesting() { Store.shared.test { $0 = Store.Testing(all: false) } }
  public static func hideTipsForTesting(_ tips: [any Tip.Type]) {
    Store.shared.test { t in tips.forEach { t.each[ObjectIdentifier($0)] = false } }
  }

  // MARK: What configure takes
  public struct ConfigurationOption: Sendable {
    enum Kind: Sendable { case frequency(DisplayFrequency), location(DatastoreLocation), cloud(CloudKitContainer?) }
    let kind: Kind

    public struct DisplayFrequency: Sendable {
      let seconds: TimeInterval
      public static var immediate: DisplayFrequency { return DisplayFrequency(seconds: 0) }
      public static var hourly: DisplayFrequency { return DisplayFrequency(seconds: 3600) }
      public static var daily: DisplayFrequency { return DisplayFrequency(seconds: 86400) }
      public static var weekly: DisplayFrequency { return DisplayFrequency(seconds: 7 * 86400) }
      public static var monthly: DisplayFrequency { return DisplayFrequency(seconds: 30 * 86400) }
    }
    public struct DatastoreLocation: Sendable {
      let folder: URL?
      public static var applicationDefault: DatastoreLocation { return DatastoreLocation(folder: nil) }
      public static func url(_ url: URL) -> DatastoreLocation { return DatastoreLocation(folder: url) }
      public static func groupContainer(identifier: String) throws -> DatastoreLocation {
        guard let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) else {
          throw TipKitError.missingGroupContainerEntitlements
        }
        return DatastoreLocation(folder: folder)
      }
    }
    /// Kept, but nothing is synchronized: there is no iCloud here.
    public struct CloudKitContainer: Sendable {
      let name: String?
      public static var automatic: CloudKitContainer { return CloudKitContainer(name: nil) }
      public static func named(_ containerName: String) -> CloudKitContainer { return CloudKitContainer(name: containerName) }
    }
    public static func displayFrequency(_ displayFrequency: DisplayFrequency) -> ConfigurationOption {
      return ConfigurationOption(kind: .frequency(displayFrequency))
    }
    public static func datastoreLocation(_ storeLocation: DatastoreLocation) -> ConfigurationOption {
      return ConfigurationOption(kind: .location(storeLocation))
    }
    public static func cloudKitContainer(_ cloudKitContainer: CloudKitContainer?) -> ConfigurationOption {
      return ConfigurationOption(kind: .cloud(cloudKitContainer))
    }
  }

  // MARK: Options
  public struct IgnoresDisplayFrequency: TipOption {
    let value: Bool
    public init(_ ignoresDisplayFrequency: Bool) { value = ignoresDisplayFrequency }
  }
  public struct MaxDisplayCount: TipOption {
    let value: Int
    public init(_ maxDisplayCount: Int) { value = maxDisplayCount }
  }
  public struct MaxDisplayDuration: TipOption {
    let value: TimeInterval
    public init(_ maxDisplayDuration: TimeInterval) { value = maxDisplayDuration }
  }
  struct Several: TipOption {
    let options: [any TipOption]
    static func flat(_ option: any TipOption) -> [any TipOption] { return (option as? Several)?.options ?? [option] }
  }
  @resultBuilder public struct OptionsBuilder {
    public static func buildExpression<O: TipOption>(_ expression: O) -> some TipOption { return expression }
    public static func buildPartialBlock<O: TipOption>(first: O) -> some TipOption { return first }
    public static func buildPartialBlock<O: TipOption, N: TipOption>(accumulated: O, next: N) -> some TipOption {
      return Several(options: Several.flat(accumulated) + Several.flat(next))
    }
    public static func buildOptional<O: TipOption>(_ component: O?) -> some TipOption {
      return Several(options: component.map { Several.flat($0) } ?? [])
    }
    public static func buildEither<O: TipOption>(first component: O) -> some TipOption { return Several(options: Several.flat(component)) }
    public static func buildEither<O: TipOption>(second component: O) -> some TipOption { return Several(options: Several.flat(component)) }
    public static func buildLimitedAvailability<O: TipOption>(_ component: O) -> some TipOption { return Several(options: Several.flat(component)) }
    public static func buildFinalResult<O: TipOption>(_ component: O) -> [any TipOption] { return Several.flat(component) }
  }

  // MARK: Actions
  public struct Action: Identifiable, Sendable {
    public let id: String
    public let index: Int?
    public let handler: @Sendable () -> Void
    public let label: @Sendable () -> Text
    init(id: String, index: Int?, handler: @escaping @Sendable () -> Void, label: @escaping @Sendable () -> Text) {
      (self.id, self.index, self.handler, self.label) = (id, index, handler, label)
    }
    @preconcurrency public init(id: String? = nil, perform handler: @escaping @Sendable () -> Void = {}, _ label: @escaping @Sendable () -> Text) {
      self.init(id: id ?? UUID().uuidString, index: nil, handler: handler, label: label)
    }
    @preconcurrency public init<S: StringProtocol>(id: String? = nil, title: S, perform handler: @escaping @Sendable () -> Void = {}) {
      let title = String(title)
      self.init(id: id ?? title, index: nil, handler: handler, label: { Text(title) })
    }
    public func with(index: Int) -> Action { return Action(id: id, index: index, handler: handler, label: label) }
  }
  @resultBuilder public struct ActionBuilder {
    @_alwaysEmitIntoClient public static func buildExpression(_ expression: Action) -> [Action] { return [expression] }
    @_alwaysEmitIntoClient public static func buildPartialBlock(first: [Action]) -> [Action] { return first }
    @_alwaysEmitIntoClient public static func buildPartialBlock(accumulated: [Action], next: [Action]) -> [Action] { return accumulated + next }
    @_alwaysEmitIntoClient public static func buildBlock() -> [Action] { return [] }
    @_alwaysEmitIntoClient public static func buildOptional(_ component: [Action]?) -> [Action] { return component ?? [] }
    @_alwaysEmitIntoClient public static func buildEither(first component: [Action]) -> [Action] { return component }
    @_alwaysEmitIntoClient public static func buildEither(second component: [Action]) -> [Action] { return component }
    @_alwaysEmitIntoClient public static func buildArray(_ components: [[Action]]) -> [Action] { return components.flatMap { $0 } }
    @_alwaysEmitIntoClient public static func buildLimitedAvailability(_ component: [Action]) -> [Action] { return component }
    @_alwaysEmitIntoClient public static func buildFinalResult(_ component: [Action]) -> [Action] {
      return component.enumerated().map { $0.element.with(index: $0.offset) }
    }
  }

  // MARK: Rules
  public struct ParameterOption: Hashable, Sendable {
    let name: String
    /// Begins with its first value each time the program starts.
    public static var transient: ParameterOption { return ParameterOption(name: "transient") }
  }
  /// A value that rules look at, kept for the next start.
  public struct Parameter<Value: Codable & Sendable>: Sendable {
    let id: String, initial: Value, kept: Bool
    public init<Owner>(_ type: Owner.Type, _ name: String, _ value: Value, _ options: ParameterOption...) {
      (id, initial, kept) = (String(reflecting: type) + "." + name, value, !options.contains(.transient))
    }
    public var wrappedValue: Value {
      get { return Store.shared.parameter(id, kept: kept) ?? initial }
      nonmutating set { Store.shared.setParameter(id, newValue, kept: kept) }
    }
  }

  public struct EmptyDonation: Codable, Hashable, Sendable { public init() {} }
  public struct DonationTimeRange: Hashable, Sendable {
    let seconds: TimeInterval
    public static var minute: DonationTimeRange { return minutes(1) }
    public static var hour: DonationTimeRange { return hours(1) }
    public static var day: DonationTimeRange { return days(1) }
    public static var week: DonationTimeRange { return weeks(1) }
    public static func minutes(_ value: Int) -> DonationTimeRange { return DonationTimeRange(seconds: Double(value) * 60) }
    public static func hours(_ value: Int) -> DonationTimeRange { return minutes(value * 60) }
    public static func days(_ value: Int) -> DonationTimeRange { return hours(value * 24) }
    public static func weeks(_ value: Int) -> DonationTimeRange { return days(value * 7) }
  }
  public struct DonationLimit: Hashable, Sendable {
    public let maximumCount: Int
    public let maximumAge: DonationTimeRange?
    public init(maximumCount: Int, maximumAge: DonationTimeRange? = nil) { (self.maximumCount, self.maximumAge) = (maximumCount, maximumAge) }
  }
  /// Something that happens in the program, counted each time it is donated.
  public struct Event<DonationInfo: Codable & Sendable>: Identifiable, Sendable {
    public let id: String
    let limit: DonationLimit?
    @dynamicMemberLookup public struct Donation: Sendable {
      public let date: Date
      let info: DonationInfo
      public subscript<Value>(dynamicMember keyPath: KeyPath<DonationInfo, Value>) -> Value { return info[keyPath: keyPath] }
    }
    init(id: String, limit: DonationLimit?) { (self.id, self.limit) = (id, limit) }
    public init(id: String) { self.init(id: id, limit: nil) }
    public init(id: String, donationLimit: DonationLimit) { self.init(id: id, limit: donationLimit) }
    public init(id: String) where DonationInfo == EmptyDonation { self.init(id: id, limit: nil) }
    public init(id: String, donationLimit: DonationLimit) where DonationInfo == EmptyDonation { self.init(id: id, limit: donationLimit) }

    public var donations: [Donation] {
      return Store.shared.donations(id, limit).compactMap { kept in
        (try? JSONDecoder().decode([DonationInfo].self, from: kept.info))?.first.map { Donation(date: kept.date, info: $0) }
      }
    }
    public func donate(_ donation: DonationInfo) async { Store.shared.donate(id, donation, limit) }
    public func donate() async where DonationInfo == EmptyDonation { Store.shared.donate(id, EmptyDonation(), limit) }
    public func sendDonation(_ donation: DonationInfo, _ completion: (@Sendable () -> Void)? = nil) {
      Task {
        await donate(donation)
        completion?()
      }
    }
    public func sendDonation(_ completion: (@Sendable () -> Void)? = nil) where DonationInfo == EmptyDonation { sendDonation(EmptyDonation(), completion) }
    public func deleteDonations() async throws { Store.shared.deleteDonations(id) }
  }

  public struct Rule: Sendable {
    public enum CompoundOperation: Hashable, Sendable { case conjunction, disjunction }
    let holds: @Sendable () -> Bool
    public init<Value: Codable & Sendable>(_ parameter: Parameter<Value>,
                                           _ body: (PredicateExpressions.Variable<Value>) -> any StandardPredicateExpression<Bool>) {
      let variable = PredicateExpressions.Variable<Value>(), expression = body(variable)
      holds = { (try? expression.evaluate(PredicateBindings((variable, parameter.wrappedValue)))) ?? false }
    }
    public init<Info: Codable & Sendable>(_ event: Event<Info>,
                                          _ body: (PredicateExpressions.Variable<Event<Info>>) -> any EventPredicateExpression<Bool>) {
      let variable = PredicateExpressions.Variable<Event<Info>>()
      nonisolated(unsafe) let expression = body(variable)
      holds = { (try? expression.evaluate(PredicateBindings((variable, event)))) ?? false }
    }
  }
  @resultBuilder public struct RuleBuilder {
    public static func buildExpression(_ expression: Rule) -> [Rule] { return [expression] }
    public static func buildPartialBlock(first: [Rule]) -> [Rule] { return first }
    public static func buildPartialBlock(accumulated: [Rule], next: [Rule]) -> [Rule] { return accumulated + next }
    public static func buildBlock() -> [Rule] { return [] }
    public static func buildOptional(_ component: [Rule]?) -> [Rule] { return component ?? [] }
    public static func buildEither(first component: [Rule]) -> [Rule] { return component }
    public static func buildEither(second component: [Rule]) -> [Rule] { return component }
    public static func buildArray(_ components: [[Rule]]) -> [Rule] { return components.flatMap { $0 } }
    public static func buildLimitedAvailability(_ component: [Rule]) -> [Rule] { return component }
  }
  @resultBuilder public struct GroupBuilder {
    public static func buildExpression(_ expression: any Tip) -> [any Tip] { return [expression] }
    public static func buildPartialBlock(first: [any Tip]) -> [any Tip] { return first }
    public static func buildPartialBlock(accumulated: [any Tip], next: [any Tip]) -> [any Tip] { return accumulated + next }
    public static func buildBlock() -> [any Tip] { return [] }
    public static func buildOptional(_ component: [any Tip]?) -> [any Tip] { return component ?? [] }
    public static func buildEither(first component: [any Tip]) -> [any Tip] { return component }
    public static func buildEither(second component: [any Tip]) -> [any Tip] { return component }
    public static func buildArray(_ components: [[any Tip]]) -> [any Tip] { return components.flatMap { $0 } }
    public static func buildLimitedAvailability(_ component: [any Tip]) -> [any Tip] { return component }
  }
}

/// What a rule about an event may be made of.
public protocol EventPredicateExpression<Output>: PredicateExpression {}
extension PredicateExpressions.Variable: EventPredicateExpression {}
extension PredicateExpressions.Value: EventPredicateExpression {}
extension PredicateExpressions.KeyPath: EventPredicateExpression where Root: EventPredicateExpression {}
extension PredicateExpressions.Comparison: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.Equal: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.NotEqual: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.Conjunction: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.Disjunction: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.Negation: EventPredicateExpression where Wrapped: EventPredicateExpression {}
extension PredicateExpressions.Arithmetic: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.Filter: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.SequenceContains: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.SequenceContainsWhere: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}
extension PredicateExpressions.SequenceAllSatisfy: EventPredicateExpression where LHS: EventPredicateExpression, RHS: EventPredicateExpression {}

/// Tips of which one is seen at a time.
public final class TipGroup: Observable, @unchecked Sendable {
  public enum Priority: Hashable, Sendable {
    /// The first that is available.
    case firstAvailable
    /// The first that is not invalidated, once it is available.
    case ordered
  }
  let priority: Priority, tips: [any Tip]
  private let registrar = ObservationRegistrar()
  private var watching: Int?
  public init(_ priority: Priority = .firstAvailable, @Tips.GroupBuilder _ builder: () -> [any Tip]) {
    (self.priority, tips) = (priority, builder())
    watching = Store.shared.observe { [weak self] in
      DispatchQueue.main.async {
        guard let self else { return }
        MainActor.assumeIsolated { self.registrar.withMutation(of: self, keyPath: \.currentTip) {} }
      }
    }
  }
  deinit { if let watching { Store.shared.forget(watching) } }
  var current: (any Tip)? {
    switch priority {
    case .firstAvailable: return tips.first { $0.shouldDisplay }
    case .ordered:
      return tips.first { if case .invalidated = $0.status { return false } else { return true } }.flatMap { $0.shouldDisplay ? $0 : nil }
    }
  }
  @MainActor public var currentTip: (any Tip)? {
    registrar.access(self, keyPath: \.currentTip)
    return current
  }
  @available(macOS 15.0, *)
  public var currentTipUpdates: some AsyncSequence<any Tip, Never> {
    let tips = tips
    return Store.shared.updates { self.current?.id }.compactMap { id in tips.first { $0.id == id } }
  }
}
