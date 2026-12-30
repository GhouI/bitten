// StoreKit's Swift API where there is no App Store: nothing can be bought, no
// purchase is known, and what is asked of the store fails. Products,
// transactions and the like only ever come from the store, so their types
// have no values here (a field of type Never); what programs make themselves
// (purchase options, signatures, periods) is real. The views for stores,
// which are SwiftUI's, are not here.
@_exported import StoreKit
import AppKit
import Foundation
import _Concurrency

private func noStore() -> StoreKitError { return .networkError(URLError(.cannotConnectToHost)) }

public enum StoreKitError: Error, LocalizedError {
  case unknown
  case userCancelled
  case networkError(URLError)
  case systemError(any Error)
  case notAvailableInStorefront
  case notEntitled
  case unsupported
  public var errorDescription: String? {
    switch self {
    case .unknown: return "An unknown error occurred."
    case .userCancelled: return "The request was canceled."
    case .networkError(let error): return error.localizedDescription
    case .systemError(let error): return error.localizedDescription
    case .notAvailableInStorefront: return "This is not available in the current storefront."
    case .notEntitled: return "The app does not have the entitlements for this."
    case .unsupported: return "The product does not support this."
    }
  }
}

// A value of a product's or transaction's JSON, which code compiled into
// programs reads for properties newer than the system.
public enum BackingValue: Hashable, Sendable {
  case `nil`
  case bool(Bool)
  case number(Decimal)
  case string(String)
  case array([BackingValue])
  case object([String: BackingValue])
  public subscript(key: String) -> BackingValue {
    if case .object(let members) = self { return members[key] ?? .nil }
    return .nil
  }
}
extension String {
  public init?(_ value: BackingValue) {
    guard case .string(let string) = value else { return nil }
    self = string
  }
}

// ---- the store ----

public enum AppStore {
  public struct Environment: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let production = Environment(rawValue: "Production")
    public static let sandbox = Environment(rawValue: "Sandbox")
    public static let xcode = Environment(rawValue: "Xcode")
  }
  public static var canMakePayments: Bool { return SKPaymentQueue.canMakePayments() }
  public static var deviceVerificationID: UUID? { return nil }
  public static func sync() async throws { throw noStore() }
  public static func showManageSubscriptions(from window: NSWindow) async throws { throw noStore() }
  public static func showManageSubscriptions(from window: NSWindow, subscriptionGroupID: String) async throws { throw noStore() }
  public static func presentOfferCodeRedeemSheet(from controller: NSViewController) async throws { throw noStore() }
  // Asks only "if appropriate"; here it never is.
  @MainActor public static func requestReview(in controller: NSViewController) {}
}

public struct Storefront: Identifiable, Sendable {
  internal let none: Never
  public var id: String { switch none {} }
  public var countryCode: String { switch none {} }
  public var currency: Locale.Currency? { switch none {} }
  public static var current: Storefront? { get async { return nil } }
  public static var updates: Storefronts { return Storefronts() }
  public struct Storefronts: AsyncSequence, Sendable {
    public typealias Element = Storefront
    public struct AsyncIterator: AsyncIteratorProtocol {
      internal var waiting = Waiting<Storefront>()
      public mutating func next() async -> Storefront? { return await waiting.next() }
    }
    public func makeAsyncIterator() -> AsyncIterator { return AsyncIterator() }
  }
}

// News that never comes: next() returns when its task is cancelled.
internal struct Waiting<Element: Sendable> {
  private let news: AsyncStream<Element>.Continuation
  private var iterator: AsyncStream<Element>.Iterator
  init() {
    let made = AsyncStream<Element>.makeStream()
    news = made.continuation
    iterator = made.stream.makeAsyncIterator()
  }
  mutating func next() async -> Element? { return await iterator.next() }
}

// ---- what the store signs ----

@frozen public enum VerificationResult<SignedType> {
  case unverified(SignedType, VerificationError)
  case verified(SignedType)

  public enum VerificationError: Error, LocalizedError, Hashable, Sendable {
    case revokedCertificate
    case invalidCertificateChain
    case invalidDeviceVerification
    case invalidEncoding
    case invalidSignature
    case missingRequiredProperties
    public var errorDescription: String? {
      switch self {
      case .revokedCertificate: return "The certificate chain includes a revoked certificate."
      case .invalidCertificateChain: return "The certificate chain is not valid."
      case .invalidDeviceVerification: return "The value was not signed for this device."
      case .invalidEncoding: return "Part of the value has an invalid encoding."
      case .invalidSignature: return "The signature does not match the value."
      case .missingRequiredProperties: return "Properties needed for verifying are missing."
      }
    }
  }
  public var unsafePayloadValue: SignedType {
    switch self {
    case .unverified(let value, _), .verified(let value): return value
    }
  }
  public var payloadValue: SignedType {
    get throws {
      switch self {
      case .unverified(_, let error): throw error
      case .verified(let value): return value
      }
    }
  }
}
extension VerificationResult: Equatable where SignedType: Equatable {}
extension VerificationResult: Hashable where SignedType: Hashable {}
extension VerificationResult: Sendable where SignedType: Sendable {}

extension VerificationResult where SignedType == Transaction {
  public var jwsRepresentation: String { switch unsafePayloadValue.none {} }
  public var headerData: Data { switch unsafePayloadValue.none {} }
  public var payloadData: Data { switch unsafePayloadValue.none {} }
  public var signedData: Data { switch unsafePayloadValue.none {} }
  public var signatureData: Data { switch unsafePayloadValue.none {} }
  public var signedDate: Date { switch unsafePayloadValue.none {} }
  public var deviceVerification: Data { switch unsafePayloadValue.none {} }
  public var deviceVerificationNonce: UUID { switch unsafePayloadValue.none {} }
}
extension VerificationResult where SignedType == Product.SubscriptionInfo.RenewalInfo {
  public var jwsRepresentation: String { switch unsafePayloadValue.none {} }
  public var headerData: Data { switch unsafePayloadValue.none {} }
  public var payloadData: Data { switch unsafePayloadValue.none {} }
  public var signedData: Data { switch unsafePayloadValue.none {} }
  public var signatureData: Data { switch unsafePayloadValue.none {} }
  public var signedDate: Date { switch unsafePayloadValue.none {} }
  public var deviceVerification: Data { switch unsafePayloadValue.none {} }
  public var deviceVerificationNonce: UUID { switch unsafePayloadValue.none {} }
}
extension VerificationResult where SignedType == AppTransaction {
  public var jwsRepresentation: String { switch unsafePayloadValue.none {} }
  public var headerData: Data { switch unsafePayloadValue.none {} }
  public var payloadData: Data { switch unsafePayloadValue.none {} }
  public var signedData: Data { switch unsafePayloadValue.none {} }
  public var signatureData: Data { switch unsafePayloadValue.none {} }
  public var signedDate: Date { switch unsafePayloadValue.none {} }
  public var deviceVerification: Data { switch unsafePayloadValue.none {} }
  public var deviceVerificationNonce: UUID { switch unsafePayloadValue.none {} }
}

public struct AppTransaction: Hashable, Sendable {
  internal let none: Never
  public var jsonRepresentation: Data { switch none {} }
  public var appID: UInt64? { switch none {} }
  public var appVersion: String { switch none {} }
  public var appVersionID: UInt64? { switch none {} }
  public var bundleID: String { switch none {} }
  public var environment: AppStore.Environment { switch none {} }
  public var originalAppVersion: String { switch none {} }
  public var originalPurchaseDate: Date { switch none {} }
  public var preorderDate: Date? { switch none {} }
  public var deviceVerification: Data { switch none {} }
  public var deviceVerificationNonce: UUID { switch none {} }
  public var signedDate: Date { switch none {} }
  public static var shared: VerificationResult<AppTransaction> { get async throws { throw noStore() } }
  public static func refresh() async throws -> VerificationResult<AppTransaction> { throw noStore() }
}

// ---- transactions ----

public struct Transaction: Identifiable, Hashable, Sendable {
  internal let none: Never
  public var jsonRepresentation: Data { switch none {} }
  public var id: UInt64 { switch none {} }
  public var originalID: UInt64 { switch none {} }
  public var webOrderLineItemID: String? { switch none {} }
  public var productID: String { switch none {} }
  public var subscriptionGroupID: String? { switch none {} }
  public var appBundleID: String { switch none {} }
  public var purchaseDate: Date { switch none {} }
  public var originalPurchaseDate: Date { switch none {} }
  public var expirationDate: Date? { switch none {} }
  public var purchasedQuantity: Int { switch none {} }
  public var isUpgraded: Bool { switch none {} }
  public var offer: Offer? { switch none {} }
  public var offerType: OfferType? { switch none {} }
  public var offerID: String? { switch none {} }
  public var revocationDate: Date? { switch none {} }
  public var revocationReason: RevocationReason? { switch none {} }
  public var productType: Product.ProductType { switch none {} }
  public var appAccountToken: UUID? { switch none {} }
  public var environment: AppStore.Environment { switch none {} }
  public var environmentStringRepresentation: String { switch none {} }
  public var reason: Reason { switch none {} }
  public var storefront: Storefront { switch none {} }
  public var storefrontCountryCode: String { switch none {} }
  public var price: Decimal? { switch none {} }
  public var currency: Locale.Currency? { switch none {} }
  public var ownershipType: OwnershipType { switch none {} }
  public var deviceVerification: Data { switch none {} }
  public var deviceVerificationNonce: UUID { switch none {} }
  public var signedDate: Date { switch none {} }
  public var subscriptionStatus: Product.SubscriptionInfo.Status? { get async { switch none {} } }
  public func finish() async { switch none {} }

  public struct OfferType: RawRepresentable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let introductory = OfferType(rawValue: 1)
    public static let promotional = OfferType(rawValue: 2)
    public static let code = OfferType(rawValue: 3)
    public static let winBack = OfferType(rawValue: 4)
  }
  public struct RevocationReason: RawRepresentable, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let developerIssue = RevocationReason(rawValue: 1)
    public static let other = RevocationReason(rawValue: 0)
  }
  public struct OwnershipType: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let purchased = OwnershipType(rawValue: "PURCHASED")
    public static let familyShared = OwnershipType(rawValue: "FAMILY_SHARED")
  }
  public struct Reason: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let purchase = Reason(rawValue: "PURCHASE")
    public static let renewal = Reason(rawValue: "RENEWAL")
  }
  public struct Offer: Hashable, Sendable {
    internal let none: Never
    public var id: String? { switch none {} }
    public var type: OfferType { switch none {} }
    public var paymentMode: PaymentMode? { switch none {} }
    public var period: Product.SubscriptionPeriod? { switch none {} }
    public struct PaymentMode: RawRepresentable, Hashable, Sendable {
      public let rawValue: String
      public init(rawValue: String) { self.rawValue = rawValue }
      public static let freeTrial = PaymentMode(rawValue: "FREE_TRIAL")
      public static let payAsYouGo = PaymentMode(rawValue: "PAY_AS_YOU_GO")
      public static let payUpFront = PaymentMode(rawValue: "PAY_UP_FRONT")
      public static let oneTime = PaymentMode(rawValue: "ONE_TIME")
    }
  }

  public struct Transactions: AsyncSequence, Sendable {
    public typealias Element = VerificationResult<Transaction>
    internal let waits: Bool
    public struct AsyncIterator: AsyncIteratorProtocol {
      internal var waiting: Waiting<VerificationResult<Transaction>>?
      public mutating func next() async -> VerificationResult<Transaction>? { return await waiting?.next() }
    }
    public func makeAsyncIterator() -> AsyncIterator { return AsyncIterator(waiting: waits ? Waiting() : nil) }
  }
  public static var all: Transactions { return Transactions(waits: false) }
  public static var currentEntitlements: Transactions { return Transactions(waits: false) }
  public static var unfinished: Transactions { return Transactions(waits: false) }
  public static var updates: Transactions { return Transactions(waits: true) }
  public static func currentEntitlements(for productID: String) -> Transactions { return Transactions(waits: false) }
  public static func currentEntitlement(for productID: String) async -> VerificationResult<Transaction>? { return nil }
  public static func latest(for productID: String) async -> VerificationResult<Transaction>? { return nil }

  public enum RefundRequestStatus: Hashable, Sendable { case userCancelled, success }
  public enum RefundRequestError: Error, LocalizedError, Hashable, Sendable {
    case duplicateRequest, failed
    public var errorDescription: String? {
      return self == .failed ? "The refund request failed." : "A refund was already requested."
    }
  }
  public static func beginRefundRequest(for id: UInt64, in controller: NSViewController) async throws -> RefundRequestStatus {
    throw RefundRequestError.failed
  }
  public func beginRefundRequest(in controller: NSViewController) async throws -> RefundRequestStatus { switch none {} }
}

// ---- products ----

public struct Product: Identifiable, Hashable, Sendable {
  internal let none: Never
  public var id: String { switch none {} }
  public var type: ProductType { switch none {} }
  public var displayName: String { switch none {} }
  public var description: String { switch none {} }
  public var price: Decimal { switch none {} }
  public var displayPrice: String { switch none {} }
  public var isFamilyShareable: Bool { switch none {} }
  public var subscription: SubscriptionInfo? { switch none {} }
  public var jsonRepresentation: Data { switch none {} }
  public var priceFormatStyle: Decimal.FormatStyle.Currency { switch none {} }
  public var subscriptionPeriodFormatStyle: Date.ComponentsFormatStyle { switch none {} }
  public var backing: BackingValue { switch none {} }
  public var priceLocaleStorage: Locale { switch none {} }
  public var currentEntitlements: Transaction.Transactions { switch none {} }
  public var latestTransaction: VerificationResult<Transaction>? { get async { switch none {} } }
  public var currentEntitlement: VerificationResult<Transaction>? { get async { switch none {} } }
  public static func products<Identifiers>(for identifiers: Identifiers) async throws -> [Product]
  where Identifiers: Collection, Identifiers.Element == String {
    if identifiers.isEmpty { return [] }
    throw noStore()
  }
  public func purchase(options: Set<PurchaseOption> = []) async throws -> PurchaseResult { switch none {} }
  public func purchase(confirmIn window: NSWindow, options: Set<PurchaseOption> = []) async throws -> PurchaseResult { switch none {} }

  public struct ProductType: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let consumable = ProductType(rawValue: "Consumable")
    public static let nonConsumable = ProductType(rawValue: "Non-Consumable")
    public static let nonRenewable = ProductType(rawValue: "Non-Renewing Subscription")
    public static let autoRenewable = ProductType(rawValue: "Auto-Renewable Subscription")
    public var localizedDescription: String { return rawValue }
  }

  public enum PurchaseResult: Sendable {
    case success(VerificationResult<Transaction>)
    case userCancelled
    case pending
  }
  public enum PurchaseError: Error, LocalizedError, Hashable, Sendable {
    case invalidQuantity
    case productUnavailable
    case purchaseNotAllowed
    case ineligibleForOffer
    case invalidOfferIdentifier
    case invalidOfferPrice
    case invalidOfferSignature
    case missingOfferParameters
    public var errorDescription: String? {
      switch self {
      case .invalidQuantity: return "The quantity is not valid."
      case .productUnavailable: return "The product is not available."
      case .purchaseNotAllowed: return "Purchases are not allowed."
      case .ineligibleForOffer: return "The offer is not available to this customer."
      case .invalidOfferIdentifier: return "The offer's identifier is not valid."
      case .invalidOfferPrice: return "The offer's price is not valid."
      case .invalidOfferSignature: return "The offer's signature is not valid."
      case .missingOfferParameters: return "The offer lacks parameters."
      }
    }
  }

  public struct PurchaseOption: Hashable, Sendable {
    internal enum Value: Hashable, Sendable {
      case string(String), number(Double), bool(Bool), data(Data), offer(String, SubscriptionOffer.Signature), winBack(SubscriptionOffer)
    }
    internal let key: String
    internal let value: Value
    internal var storefrontChange: (@Sendable (Storefront) -> Bool)? = nil
    public static func == (a: PurchaseOption, b: PurchaseOption) -> Bool { return a.key == b.key && a.value == b.value }
    public func hash(into hasher: inout Hasher) {
      hasher.combine(key)
      hasher.combine(value)
    }
    public static func appAccountToken(_ token: UUID) -> PurchaseOption {
      return PurchaseOption(key: "appAccountToken", value: .string(token.uuidString))
    }
    public static func quantity(_ quantity: Int) -> PurchaseOption { return PurchaseOption(key: "quantity", value: .number(Double(quantity))) }
    public static func promotionalOffer(offerID: String, signature: SubscriptionOffer.Signature) -> PurchaseOption {
      return PurchaseOption(key: "promotionalOffer", value: .offer(offerID, signature))
    }
    public static func promotionalOffer(offerID: String, keyID: String, nonce: UUID, signature: Data, timestamp: Int) -> PurchaseOption {
      return promotionalOffer(offerID: offerID, signature: .init(keyID: keyID, nonce: nonce, timestamp: timestamp, signature: signature))
    }
    public static func winBackOffer(_ offer: SubscriptionOffer) -> PurchaseOption { return PurchaseOption(key: "winBackOffer", value: .winBack(offer)) }
    public static func simulatesAskToBuyInSandbox(_ simulates: Bool) -> PurchaseOption {
      return PurchaseOption(key: "simulatesAskToBuyInSandbox", value: .bool(simulates))
    }
    public static func onStorefrontChange(shouldContinuePurchase: @escaping @Sendable (Storefront) -> Bool) -> PurchaseOption {
      return PurchaseOption(key: "onStorefrontChange", value: .bool(true), storefrontChange: shouldContinuePurchase)
    }
    public static func custom(key: String, value: String) -> PurchaseOption { return PurchaseOption(key: key, value: .string(value)) }
    public static func custom(key: String, value: Double) -> PurchaseOption { return PurchaseOption(key: key, value: .number(value)) }
    public static func custom(key: String, value: Bool) -> PurchaseOption { return PurchaseOption(key: key, value: .bool(value)) }
    public static func custom(key: String, value: Data) -> PurchaseOption { return PurchaseOption(key: key, value: .data(value)) }
  }

  public struct SubscriptionPeriod: Hashable, Sendable, CustomDebugStringConvertible {
    public enum Unit: Hashable, Sendable, CustomDebugStringConvertible {
      case day, week, month, year
      internal var component: Calendar.Component {
        switch self {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
      }
      public var debugDescription: String {
        switch self {
        case .day: return "Day"
        case .week: return "Week"
        case .month: return "Month"
        case .year: return "Year"
        }
      }
      public var localizedDescription: String { return debugDescription }
    }
    public let unit: Unit
    public let value: Int
    internal init(_ value: Int, _ unit: Unit) {
      self.value = value
      self.unit = unit
    }
    public static let weekly = SubscriptionPeriod(1, .week)
    public static let monthly = SubscriptionPeriod(1, .month)
    public static let yearly = SubscriptionPeriod(1, .year)
    public static let everyThreeDays = SubscriptionPeriod(3, .day)
    public static let everyTwoWeeks = SubscriptionPeriod(2, .week)
    public static let everyTwoMonths = SubscriptionPeriod(2, .month)
    public static let everyThreeMonths = SubscriptionPeriod(3, .month)
    public static let everySixMonths = SubscriptionPeriod(6, .month)
    public var debugDescription: String { return "\(value) \(unit)" }
    public func dateRange(referenceDate: Date = .now) -> Range<Date> {
      let end = Calendar.current.date(byAdding: unit.component, value: value, to: referenceDate) ?? referenceDate
      return referenceDate..<max(end, referenceDate)
    }
    public func formatted<S: FormatStyle>(_ format: S, referenceDate: Date = .now) -> S.FormatOutput where S.FormatInput == Range<Date> {
      return format.format(dateRange(referenceDate: referenceDate))
    }
    public func formatted<S: FormatStyle>(_ format: S, referenceDate: Date = .now) -> S.FormatOutput where S.FormatInput == Duration {
      let range = dateRange(referenceDate: referenceDate)
      return format.format(.seconds(range.upperBound.timeIntervalSince(range.lowerBound)))
    }
  }

  public struct SubscriptionOffer: Hashable, Sendable {
    internal let none: Never
    public var id: String? { switch none {} }
    public var type: OfferType { switch none {} }
    public var price: Decimal { switch none {} }
    public var displayPrice: String { switch none {} }
    public var period: SubscriptionPeriod { switch none {} }
    public var periodCount: Int { switch none {} }
    public var paymentMode: PaymentMode { switch none {} }
    public struct OfferType: RawRepresentable, Hashable, Sendable {
      public let rawValue: String
      public init(rawValue: String) { self.rawValue = rawValue }
      public static let introductory = OfferType(rawValue: "introductory")
      public static let promotional = OfferType(rawValue: "promotional")
      public static let winBack = OfferType(rawValue: "winBack")
    }
    public struct PaymentMode: RawRepresentable, Hashable, Sendable {
      public let rawValue: String
      public init(rawValue: String) { self.rawValue = rawValue }
      public static let freeTrial = PaymentMode(rawValue: "FreeTrial")
      public static let payAsYouGo = PaymentMode(rawValue: "PayAsYouGo")
      public static let payUpFront = PaymentMode(rawValue: "PayUpFront")
    }
    public struct Signature: Hashable, Sendable {
      public let keyID: String
      public let nonce: UUID
      public let timestamp: Int
      public let signature: Data
      public init(keyID: String, nonce: UUID, timestamp: Int, signature: Data) {
        self.keyID = keyID
        self.nonce = nonce
        self.timestamp = timestamp
        self.signature = signature
      }
    }
  }

  public struct SubscriptionInfo: Hashable, Sendable {
    internal let none: Never
    public var introductoryOffer: SubscriptionOffer? { switch none {} }
    public var promotionalOffers: [SubscriptionOffer] { switch none {} }
    public var winBackOffers: [SubscriptionOffer] { switch none {} }
    public var subscriptionGroupID: String { switch none {} }
    public var subscriptionPeriod: SubscriptionPeriod { switch none {} }
    public var groupLevel: Int { switch none {} }
    public var groupDisplayName: String { switch none {} }
    public var isEligibleForIntroOffer: Bool { get async { switch none {} } }
    public var status: [Status] { get async throws { switch none {} } }
    public static func isEligibleForIntroOffer(for groupID: String) async -> Bool { return false }
    public static func status(for groupID: String) async throws -> [Status] { return [] }

    public struct Status: Hashable, Sendable {
      internal let none: Never
      public var state: RenewalState { switch none {} }
      public var transaction: VerificationResult<Transaction> { switch none {} }
      public var renewalInfo: VerificationResult<RenewalInfo> { switch none {} }
      public static var updates: Statuses { return Statuses() }
      public static var all: AsyncStream<(groupID: String, statuses: [Status])> { return AsyncStream { $0.finish() } }
      public struct Statuses: AsyncSequence, Sendable {
        public typealias Element = Status
        public struct AsyncIterator: AsyncIteratorProtocol {
          internal var waiting = Waiting<Status>()
          public mutating func next() async -> Status? { return await waiting.next() }
        }
        public func makeAsyncIterator() -> AsyncIterator { return AsyncIterator() }
      }
    }
    public struct RenewalState: RawRepresentable, Hashable, Sendable {
      public let rawValue: Int
      public init(rawValue: Int) { self.rawValue = rawValue }
      public static let subscribed = RenewalState(rawValue: 1)
      public static let expired = RenewalState(rawValue: 2)
      public static let inBillingRetryPeriod = RenewalState(rawValue: 3)
      public static let inGracePeriod = RenewalState(rawValue: 4)
      public static let revoked = RenewalState(rawValue: 5)
      public var localizedDescription: String {
        switch self {
        case .subscribed: return "Subscribed"
        case .expired: return "Expired"
        case .inBillingRetryPeriod: return "In Billing Retry Period"
        case .inGracePeriod: return "In Grace Period"
        case .revoked: return "Revoked"
        default: return "\(rawValue)"
        }
      }
    }
    public struct RenewalInfo: Hashable, Sendable {
      internal let none: Never
      public var jsonRepresentation: Data { switch none {} }
      public var originalTransactionID: UInt64 { switch none {} }
      public var currentProductID: String { switch none {} }
      public var willAutoRenew: Bool { switch none {} }
      public var autoRenewPreference: String? { switch none {} }
      public var expirationReason: ExpirationReason? { switch none {} }
      public var priceIncreaseStatus: PriceIncreaseStatus { switch none {} }
      public var isInBillingRetry: Bool { switch none {} }
      public var gracePeriodExpirationDate: Date? { switch none {} }
      public var offer: Transaction.Offer? { switch none {} }
      public var offerType: Transaction.OfferType? { switch none {} }
      public var offerID: String? { switch none {} }
      public var eligibleWinBackOfferIDs: [String] { switch none {} }
      public var environment: AppStore.Environment { switch none {} }
      public var recentSubscriptionStartDate: Date { switch none {} }
      public var renewalDate: Date? { switch none {} }
      public var renewalPrice: Decimal? { switch none {} }
      public var currency: Locale.Currency? { switch none {} }
      public var deviceVerification: Data { switch none {} }
      public var deviceVerificationNonce: UUID { switch none {} }
      public var signedDate: Date { switch none {} }
      public struct ExpirationReason: RawRepresentable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let autoRenewDisabled = ExpirationReason(rawValue: 1)
        public static let billingError = ExpirationReason(rawValue: 2)
        public static let didNotConsentToPriceIncrease = ExpirationReason(rawValue: 3)
        public static let productUnavailable = ExpirationReason(rawValue: 4)
        public static let unknown = ExpirationReason(rawValue: 5)
      }
      public enum PriceIncreaseStatus: Hashable, Sendable { case noIncreasePending, pending, agreed }
    }
  }
}

// ---- purchases started outside the program ----

public struct PurchaseIntent: Hashable, Sendable {
  internal let none: Never
  public var id: Product.ID { switch none {} }
  public var product: Product { switch none {} }
  public var offer: Product.SubscriptionOffer? { switch none {} }
  public static var intents: PurchaseIntents { return PurchaseIntents() }
  public struct PurchaseIntents: AsyncSequence, Sendable {
    public typealias Element = PurchaseIntent
    public struct AsyncIterator: AsyncIteratorProtocol {
      internal var waiting = Waiting<PurchaseIntent>()
      public mutating func next() async -> PurchaseIntent? { return await waiting.next() }
    }
    public func makeAsyncIterator() -> AsyncIterator { return AsyncIterator() }
  }
}
