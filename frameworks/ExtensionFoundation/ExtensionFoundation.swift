// ExtensionFoundation: app extensions, which run in processes of their own
// for the app that hosts them. bitten starts none, so a host finds no
// extensions: its queries answer with empty lists and go on waiting.

import Foundation
import Observation

/// An extension on this system. (Only the system makes these.)
public struct AppExtensionIdentity: Hashable, Identifiable, Sendable {
  public let bundleIdentifier: String
  public let extensionPointIdentifier: String
  public let localizedName: String
  public var id: String { return bundleIdentifier }

  /// How many extensions the host could use, by what the user decided.
  public struct Availability: CustomStringConvertible, Sendable {
    public let enabledCount: Int
    public let disabledCount: Int
    public let unapprovedCount: Int
    public init() {
      enabledCount = 0
      disabledCount = 0
      unapprovedCount = 0
    }
    public var totalCount: Int { return enabledCount + disabledCount + unapprovedCount }
    public var description: String { return "enabled: \(enabledCount), disabled: \(disabledCount), unapproved: \(unapprovedCount)" }
  }
  /// The counts now, and again whenever they change.
  public static var availabilityUpdates: AsyncStream<Availability> {
    return AsyncStream { $0.yield(Availability()) }
  }

  /// The enabled extensions for some extension points: all of them each time
  /// they change, starting with those there are now.
  public struct Identities: AsyncSequence {
    public typealias Element = [AppExtensionIdentity]
    public struct AsyncIterator: AsyncIteratorProtocol {
      var updates = AsyncStream<[AppExtensionIdentity]> { $0.yield([]) }.makeAsyncIterator()
      public mutating func next() async -> [AppExtensionIdentity]? { return await updates.next() }
    }
    public func makeAsyncIterator() -> AsyncIterator { return AsyncIterator() }
  }
  public static func matching(appExtensionPointIDs: String...) throws -> Identities { return Identities() }
}

/// How an extension answers its host.
@MainActor @preconcurrency
public protocol AppExtensionConfiguration: Sendable {
  func accept(connection: NSXPCConnection) -> Bool
}
@MainActor @preconcurrency
public struct ConnectionHandler: AppExtensionConfiguration {
  let onConnection: @Sendable (NSXPCConnection) -> Bool
  public init(onConnection: @escaping @Sendable (NSXPCConnection) -> Bool) { self.onConnection = onConnection }
  public func accept(connection: NSXPCConnection) -> Bool { return onConnection(connection) }
}

/// An extension's main type.
public protocol AppExtension {
  associatedtype Configuration: AppExtensionConfiguration
  var configuration: Configuration { get }
  var extensionPoint: AppExtensionPoint { get }
  init()
}
extension AppExtension {
  public typealias Bind = AppExtensionPoint.Bind
  public typealias Identifier = AppExtensionPoint.Identifier
  public var extensionPoint: AppExtensionPoint { return AppExtensionPoint(name: "") }
  /// (An extension is started by its host. As a program of its own there is
  /// nobody it could answer.)
  public static func main() throws { throw CocoaError(.featureUnsupported) }
}

/// A place in a host app that extensions can fill.
public struct AppExtensionPoint: Hashable, Identifiable, Sendable {
  let name: String
  public var id: String { return name }
  init(name: String) { self.name = name }
  public init(identifier: StaticString) throws { name = "\(identifier)" }

  public enum Error: Swift.Error, Sendable {
    case hostMustBeApplicationOrAppExtension
    case hostMustHaveBundleIdentifier
    case hostMustDefineAppExtensionPoint(String)
    case invalidAppExtensionPoint
    case unspecifiedAppExtensionPointName
  }

  /// What a point says about itself beside its name.
  public protocol Attribute {}
  public struct Name {
    let value: String
    public init(_ value: StaticString) { self.value = "\(value)" }
  }
  public struct UserInterface: Attribute {
    public let value: Bool
    public init(_ value: Bool) { self.value = value }
  }
  public struct EnhancedSecurity: Attribute {
    public let value: Bool
    public init(_ value: Bool) { self.value = value }
  }
  public struct Scope: Attribute {
    public enum Restriction: Sendable { case none, application, team }
    let restriction: Restriction
    public init(restriction: Restriction) { self.restriction = restriction }
  }
  /// Declares a point. Its full name starts with the host's.
  @resultBuilder
  public struct Definition {
    public static func buildBlock<each T: Attribute>(_ name: Name, _ attributes: repeat each T) -> AppExtensionPoint {
      return AppExtensionPoint(name: [Bundle.main.bundleIdentifier, name.value].compactMap { $0 }.joined(separator: "."))
    }
  }
  public struct Identifier {
    let value: String
    public init(_ identifier: StaticString) { value = "\(identifier)" }
    public init(host: StaticString, name: StaticString) { value = "\(host).\(name)" }
  }
  /// Names the point an extension is for.
  @resultBuilder
  public struct Bind {
    public static func buildBlock(_ identifier: Identifier) -> AppExtensionPoint { return AppExtensionPoint(name: identifier.value) }
  }

  /// Follows the extensions for some points.
  public final class Monitor: Observable, @unchecked Sendable {
    public struct State: Equatable, Sendable {
      public let identities: [AppExtensionIdentity]
      public let disabledCount: Int
      public let unapprovedCount: Int
    }
    private let lock = NSLock()
    private var points: Set<AppExtensionPoint> = []
    public init() {}
    private func change(_ body: (inout Set<AppExtensionPoint>) -> Void) {
      lock.lock()
      body(&points)
      lock.unlock()
    }
    public convenience init(appExtensionPoint: AppExtensionPoint) async throws {
      self.init()
      try await addAppExtensionPoint(appExtensionPoint)
    }
    public func addAppExtensionPoint(_ point: AppExtensionPoint) async throws { change { $0.insert(point) } }
    public func removeAppExtensionPoint(_ point: AppExtensionPoint) async throws { change { $0.remove(point) } }
    public var identities: [AppExtensionIdentity] { return state.identities }
    public var state: State { return State(identities: [], disabledCount: 0, unapprovedCount: 0) }
  }
}

/// A running extension. (None can be started.)
public struct AppExtensionProcess: Sendable {
  public struct Configuration: @unchecked Sendable {
    public var appExtensionIdentity: AppExtensionIdentity
    public var onInterruption: () -> Void
    public init(appExtensionIdentity: AppExtensionIdentity, onInterruption: @escaping () -> Void = {}) {
      self.appExtensionIdentity = appExtensionIdentity
      self.onInterruption = onInterruption
    }
  }
  public init(configuration: Configuration) async throws { throw CocoaError(.featureUnsupported) }
  public init(configuration: Configuration) throws { throw CocoaError(.featureUnsupported) }
  public func makeXPCConnection() throws -> NSXPCConnection { throw CocoaError(.featureUnsupported) }
  public func invalidate() {}
}
