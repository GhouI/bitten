// ExtensionKit's Swift API: the views an app extension offers its host, and
// which of them a host view controller shows.
@_exported import ExtensionKit
import ExtensionFoundation
import Foundation
import SwiftUI

/// A view an extension offers under a name.
@MainActor @preconcurrency
public protocol AppExtensionScene {
  associatedtype Body: AppExtensionScene
  @AppExtensionSceneBuilder var body: Body { get }
  func _makeScene(with id: String) -> PrimitiveAppExtensionScene?
}
extension AppExtensionScene {
  public func _makeScene(with id: String) -> PrimitiveAppExtensionScene? { return body._makeScene(with: id) }
}
extension Never: AppExtensionScene {
  public func _makeScene(with id: String) -> PrimitiveAppExtensionScene? { return nil }
}

@MainActor @preconcurrency
public struct PrimitiveAppExtensionScene: AppExtensionScene, @preconcurrency CustomDebugStringConvertible {
  let id: String
  let content: () -> AnyView
  let onConnection: (NSXPCConnection) -> Bool
  public init<Content: View>(id: String, @ViewBuilder content: @escaping () -> Content, onConnection: @escaping (NSXPCConnection) -> Bool) {
    self.id = id
    self.content = { AnyView(content()) }
    self.onConnection = onConnection
  }
  public var body: Never { return fatalError("PrimitiveAppExtensionScene has no body") }
  public func _makeScene(with id: String) -> PrimitiveAppExtensionScene? { return id == self.id ? self : nil }
  public var debugDescription: String { return "PrimitiveAppExtensionScene(id: \(id))" }
}

struct _SceneGroup: AppExtensionScene {
  let scenes: [any AppExtensionScene]
  var body: Never { return fatalError("no body") }
  func _makeScene(with id: String) -> PrimitiveAppExtensionScene? {
    for s in scenes { if let found = s._makeScene(with: id) { return found } }
    return nil
  }
}
@MainActor @preconcurrency @resultBuilder
public struct AppExtensionSceneBuilder {
  public static func buildBlock<Content: AppExtensionScene>(_ content: Content) -> some AppExtensionScene { return content }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene>(_ c0: C0, _ c1: C1) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1])
  }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene, C2: AppExtensionScene>(_ c0: C0, _ c1: C1, _ c2: C2) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1, c2])
  }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene, C2: AppExtensionScene, C3: AppExtensionScene>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1, c2, c3])
  }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene, C2: AppExtensionScene, C3: AppExtensionScene, C4: AppExtensionScene>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1, c2, c3, c4])
  }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene, C2: AppExtensionScene, C3: AppExtensionScene, C4: AppExtensionScene, C5: AppExtensionScene>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1, c2, c3, c4, c5])
  }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene, C2: AppExtensionScene, C3: AppExtensionScene, C4: AppExtensionScene, C5: AppExtensionScene, C6: AppExtensionScene>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1, c2, c3, c4, c5, c6])
  }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene, C2: AppExtensionScene, C3: AppExtensionScene, C4: AppExtensionScene, C5: AppExtensionScene, C6: AppExtensionScene, C7: AppExtensionScene>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1, c2, c3, c4, c5, c6, c7])
  }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene, C2: AppExtensionScene, C3: AppExtensionScene, C4: AppExtensionScene, C5: AppExtensionScene, C6: AppExtensionScene, C7: AppExtensionScene, C8: AppExtensionScene>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1, c2, c3, c4, c5, c6, c7, c8])
  }
  public static func buildBlock<C0: AppExtensionScene, C1: AppExtensionScene, C2: AppExtensionScene, C3: AppExtensionScene, C4: AppExtensionScene, C5: AppExtensionScene, C6: AppExtensionScene, C7: AppExtensionScene, C8: AppExtensionScene, C9: AppExtensionScene>(_ c0: C0, _ c1: C1, _ c2: C2, _ c3: C3, _ c4: C4, _ c5: C5, _ c6: C6, _ c7: C7, _ c8: C8, _ c9: C9) -> some AppExtensionScene {
    return _SceneGroup(scenes: [c0, c1, c2, c3, c4, c5, c6, c7, c8, c9])
  }
}

/// Gives a host the extension's scenes.
@MainActor @preconcurrency
public struct AppExtensionSceneConfiguration: AppExtensionConfiguration {
  let scene: (String) -> PrimitiveAppExtensionScene?
  let configuration: (any AppExtensionConfiguration)?
  public init<Content: AppExtensionScene>(_ content: @autoclosure @escaping () -> Content) {
    let content = content()
    scene = { content._makeScene(with: $0) }
    configuration = nil
  }
  public init<Content: AppExtensionScene, Configuration: AppExtensionConfiguration>(_ content: @autoclosure @escaping () -> Content, configuration: Configuration?) {
    let content = content()
    scene = { content._makeScene(with: $0) }
    self.configuration = configuration
  }
  public nonisolated func accept(connection: NSXPCConnection) -> Bool {
    return MainActor.assumeIsolated { configuration?.accept(connection: connection) ?? true }
  }
}

extension EXHostViewController {
  /// The extension, and which of its scenes to show.
  public struct Configuration {
    public var appExtension: AppExtensionIdentity
    public var sceneID: String
    public init(appExtension: AppExtensionIdentity, sceneID: String) {
      self.appExtension = appExtension
      self.sceneID = sceneID
    }
  }
  public var configuration: Configuration? {
    get { return _bn_configuration as? Configuration }
    set { _bn_configuration = newValue }
  }
  public func makeXPCConnection() throws -> NSXPCConnection { throw CocoaError(.featureUnsupported) }
}
