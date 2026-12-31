// Drag and drop: views that take what is dropped on them, through a delegate
// or closures, and views that can be dragged, by way of the hosting view's
// AppKit drags.

import AppKit
import CoreGraphics
import Dispatch
import Foundation
import UniformTypeIdentifiers

public enum DropOperation: Hashable, CaseIterable, Sendable {
  case cancel
  case forbidden
  case copy
  case move
  case delete
  case alias

  public struct Set: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let cancel = Set(rawValue: 1 << 0)
    public static let forbidden = Set(rawValue: 1 << 1)
    public static let copy = Set(rawValue: 1 << 2)
    public static let move = Set(rawValue: 1 << 3)
    public static let delete = Set(rawValue: 1 << 4)
    public static let alias = Set(rawValue: 1 << 5)
  }
  var appKit: NSDragOperation {
    switch self {
    case .cancel, .forbidden: return []
    case .copy: return .copy
    case .move: return .move
    case .delete: return .delete
    case .alias: return .link
    }
  }
}

public struct DropProposal: Sendable {
  public let operation: DropOperation
  public let operationOutsideApplication: DropOperation?
  public init(operation: DropOperation) {
    self.operation = operation
    operationOutsideApplication = nil
  }
  public init(withinApplication: DropOperation, outsideApplication: DropOperation) {
    operation = withinApplication
    operationOutsideApplication = outsideApplication
  }
}

public struct DropInfo {
  public let location: CGPoint
  let providers: [NSItemProvider]
  public func hasItemsConforming(to contentTypes: [UTType]) -> Bool { return !itemProviders(for: contentTypes).isEmpty }
  public func itemProviders(for contentTypes: [UTType]) -> [NSItemProvider] { return itemProviders(for: contentTypes.map { $0.identifier }) }
  public func hasItemsConforming(to types: [String]) -> Bool { return !itemProviders(for: types).isEmpty }
  public func itemProviders(for types: [String]) -> [NSItemProvider] {
    return providers.filter { p in types.contains { p.hasItemConformingToTypeIdentifier($0) } }
  }
}

@MainActor @preconcurrency
public protocol DropDelegate {
  @MainActor @preconcurrency func validateDrop(info: DropInfo) -> Bool
  @MainActor @preconcurrency func performDrop(info: DropInfo) -> Bool
  @MainActor @preconcurrency func dropEntered(info: DropInfo)
  @MainActor @preconcurrency func dropUpdated(info: DropInfo) -> DropProposal?
  @MainActor @preconcurrency func dropExited(info: DropInfo)
}
extension DropDelegate {
  public func validateDrop(info: DropInfo) -> Bool { return true }
  public func dropEntered(info: DropInfo) {}
  public func dropUpdated(info: DropInfo) -> DropProposal? { return nil }
  public func dropExited(info: DropInfo) {}
}

/// The closures of `onDrop(of:isTargeted:perform:)` as a delegate.
private struct _ActionDrop: DropDelegate {
  let isTargeted: Binding<Bool>?
  let action: ([NSItemProvider], CGPoint) -> Bool
  let types: [String]
  func dropEntered(info: DropInfo) { isTargeted?.wrappedValue = true }
  func dropExited(info: DropInfo) { isTargeted?.wrappedValue = false }
  func performDrop(info: DropInfo) -> Bool {
    isTargeted?.wrappedValue = false
    return action(info.itemProviders(for: types), info.location)
  }
}

/// Takes drops of `types` over its frame.
internal final class _DropNode: _ViewNode {
  let types: [String]
  let delegate: any DropDelegate
  let key: String
  init(types: [String], delegate: any DropDelegate, key: String, content: _ViewNode, environment: EnvironmentValues) {
    self.types = types
    self.delegate = delegate
    self.key = key
    super.init(environment: environment, children: [content])
  }
}
/// Gives what a drag from it carries.
internal final class _DragSourceNode: _ViewNode {
  let provider: () -> NSItemProvider
  init(provider: @escaping () -> NSItemProvider, content: _ViewNode, environment: EnvironmentValues) {
    self.provider = provider
    super.init(environment: environment, children: [content])
  }
}

private struct _DropModifier: ViewModifier {
  let types: [String]
  let delegate: any DropDelegate
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    return _ViewOutputs(_DropNode(types: m.types, delegate: m.delegate, key: inputs.base.path, content: body(_Graph(), inputs).node,
                                  environment: inputs.environment))
  }
}
private struct _DragModifier: ViewModifier {
  let provider: () -> NSItemProvider
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _ViewOutputs(_DragSourceNode(provider: modifier.value.provider, content: body(_Graph(), inputs).node,
                                        environment: inputs.environment))
  }
}

extension View {
  public func onDrop(of supportedContentTypes: [UTType], delegate: DropDelegate) -> some View {
    return modifier(_DropModifier(types: supportedContentTypes.map { $0.identifier }, delegate: delegate))
  }
  public func onDrop(of supportedTypes: [String], delegate: DropDelegate) -> some View {
    return modifier(_DropModifier(types: supportedTypes, delegate: delegate))
  }
  public func onDrop(of supportedContentTypes: [UTType], isTargeted: Binding<Bool>?,
                     perform action: @escaping (_ providers: [NSItemProvider]) -> Bool) -> some View {
    return onDrop(of: supportedContentTypes.map { $0.identifier }, isTargeted: isTargeted, perform: action)
  }
  public func onDrop(of supportedContentTypes: [UTType], isTargeted: Binding<Bool>?,
                     perform action: @escaping (_ providers: [NSItemProvider], _ location: CGPoint) -> Bool) -> some View {
    return onDrop(of: supportedContentTypes.map { $0.identifier }, isTargeted: isTargeted, perform: action)
  }
  public func onDrop(of supportedTypes: [String], isTargeted: Binding<Bool>?,
                     perform action: @escaping (_ providers: [NSItemProvider]) -> Bool) -> some View {
    return modifier(_DropModifier(types: supportedTypes, delegate: _ActionDrop(isTargeted: isTargeted, action: { p, _ in action(p) },
                                                                               types: supportedTypes)))
  }
  public func onDrop(of supportedTypes: [String], isTargeted: Binding<Bool>?,
                     perform action: @escaping (_ providers: [NSItemProvider], _ location: CGPoint) -> Bool) -> some View {
    return modifier(_DropModifier(types: supportedTypes, delegate: _ActionDrop(isTargeted: isTargeted, action: action, types: supportedTypes)))
  }
  public func onDrag(_ data: @escaping () -> NSItemProvider) -> some View { return modifier(_DragModifier(provider: data)) }
  public func onDrag<V: View>(_ data: @escaping () -> NSItemProvider, @ViewBuilder preview: () -> V) -> some View {
    return modifier(_DragModifier(provider: data))
  }
}

// MARK: - the hosting view's side

/// The drag over a hosting view: what it carries, and the view it is over.
@MainActor
final class _DropState {
  var sequence = 0
  var providers: [NSItemProvider] = []
  /// The drop view the drag was let into, and where it was last.
  var over: _DropNode?
  var location = CGPoint(x: 0, y: 0)
  /// The types the tree's drop views take, as last registered.
  var types: Set<String> = []
  let source = _DragSource()

  /// The items on a drag's pasteboard. A file is offered both as its URL
  /// and as a file of its own type.
  static func items(_ pasteboard: NSPasteboard) -> [NSItemProvider] {
    let fileURL = "public.file-url"
    return (pasteboard.pasteboardItems ?? []).map { item in
      let provider = NSItemProvider()
      if let text = item.string(forType: NSPasteboard.PasteboardType(fileURL)), let url = URL(string: text) {
        provider.suggestedName = url.deletingPathExtension().lastPathComponent
        if let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: url.pathExtension) {
          provider.registerFileRepresentation(forTypeIdentifier: type.identifier, fileOptions: .openInPlace, visibility: .all) { done in
            done(url, true, nil)
            return nil
          }
        }
      }
      for type in item.types {
        let data = item.data(forType: type)
        provider.registerDataRepresentation(forTypeIdentifier: type.rawValue, visibility: .all) { done in
          done(data, nil)
          return nil
        }
      }
      return provider
    }
  }
}

/// What a drag's items are asked for only when something reads them.
private final class _DragItemData: NSObject, NSPasteboardItemDataProvider {
  let provider: NSItemProvider
  init(_ provider: NSItemProvider) { self.provider = provider }
  func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
    let done = DispatchSemaphore(value: 0)
    nonisolated(unsafe) var got: Data?
    _ = provider.loadDataRepresentation(forTypeIdentifier: type.rawValue) { data, _ in
      got = data
      done.signal()
    }
    if done.wait(timeout: .now() + 5) == .success, let data = got { item.setData(data, forType: type) }
  }
}

extension _HostingViewBase {
  /// The innermost drop view at `p` that takes what `state` carries.
  private func _dropNode(_ node: _ViewNode, at p: CGPoint) -> _DropNode? {
    guard node.frame._contains(p) else { return nil }
    for c in node.children.reversed() {
      if let d = _dropNode(c, at: p) { return d }
    }
    guard let d = node as? _DropNode, d.environment.isEnabled else { return nil }
    let info = _dropInfo(d, p)
    return info.hasItemsConforming(to: d.types) && d.delegate.validateDrop(info: info) ? d : nil
  }
  private func _dropInfo(_ node: _DropNode, _ p: CGPoint) -> DropInfo {
    return DropInfo(location: CGPoint(x: p.x - node.frame._minX, y: p.y - node.frame._minY), providers: _drops.providers)
  }

  /// Dragged types are registered while the tree has a view that takes drops.
  func _registerDrops(_ root: _ViewNode) {
    func any(_ n: _ViewNode, _ types: inout Set<String>) {
      if let d = n as? _DropNode { types.formUnion(d.types) }
      for c in n.children { any(c, &types) }
    }
    var types: Set<String> = []
    any(root, &types)
    if types == _drops.types { return }
    _drops.types = types
    if types.isEmpty {
      unregisterDraggedTypes()
      return
    }
    // A view asks for a type and takes all that conform to it: the drag is
    // let in for what drags usually carry, and looked at then.
    let usual = ["public.file-url", "public.url", "public.utf8-plain-text", "public.html", "public.rtf", "public.png", "public.tiff", "public.data"]
    registerForDraggedTypes((types.sorted() + usual).map { NSPasteboard.PasteboardType($0) })
  }

  func _dropMoved(_ sender: NSDraggingInfo) -> NSDragOperation {
    if _drops.sequence != sender.draggingSequenceNumber || _drops.providers.isEmpty {
      _drops.sequence = sender.draggingSequenceNumber
      _drops.providers = _DropState.items(sender.draggingPasteboard)
    }
    let p = convert(sender.draggingLocation, from: nil as NSView?)
    let node = _dropNode(_layout(), at: p)
    if node?.key != _drops.over?.key {
      if let old = _drops.over { old.delegate.dropExited(info: _dropInfo(old, p)) }
      _drops.over = node
      if let new = node { new.delegate.dropEntered(info: _dropInfo(new, p)) }
    } else {
      _drops.over = node   // (from the present tree)
    }
    _drops.location = p
    guard let now = node else { return [] }
    let allowed = sender.draggingSourceOperationMask
    guard let proposal = now.delegate.dropUpdated(info: _dropInfo(now, p)) else {
      return allowed.contains(.copy) ? .copy : allowed.contains(.move) ? .move : allowed.contains(.generic) ? .generic : allowed
    }
    let inside = sender.draggingSource != nil
    let wanted = (inside ? proposal.operation : proposal.operationOutsideApplication ?? proposal.operation).appKit
    return wanted.intersection(allowed)
  }
  func _dropLeft() {
    if let old = _drops.over { old.delegate.dropExited(info: _dropInfo(old, _drops.location)) }
    _drops.over = nil
    _drops.providers = []
  }
  func _dropDone(_ sender: NSDraggingInfo) -> Bool {
    _ = _dropMoved(sender)
    guard let node = _drops.over else { return false }
    let done = node.delegate.performDrop(info: _dropInfo(node, _drops.location))
    _drops.over = nil
    _drops.providers = []
    return done
  }

  /// Starts dragging the innermost draggable view at `p`, if there is one.
  func _beginDrag(at p: CGPoint, event: NSEvent) -> Bool {
    func find(_ node: _ViewNode) -> _DragSourceNode? {
      guard node.frame._contains(p) else { return nil }
      for c in node.children.reversed() { if let s = find(c) { return s } }
      return node.environment.isEnabled ? node as? _DragSourceNode : nil
    }
    guard let source = find(_layout()) else { return false }
    let provider = source.provider()
    let types = provider.registeredTypeIdentifiers.map { NSPasteboard.PasteboardType($0) }
    guard !types.isEmpty else { return false }
    let item = NSPasteboardItem()
    _ = item.setDataProvider(_DragItemData(provider), forTypes: types)
    let dragged = NSDraggingItem(pasteboardWriter: item)
    let f = source.frame
    _drops.source.configuration = source.environment._dragConfiguration
    dragged.setDraggingFrame(f, contents: _picture(of: source))
    _ = beginDraggingSession(with: [dragged], event: event, source: _drops.source)
    return true
  }
  /// The view as it is drawn, for the pointer to carry.
  private func _picture(of node: _ViewNode) -> NSImage? {
    let f = node.frame
    guard f._width >= 1, f._height >= 1 else { return nil }
    return NSImage(size: NSSize(width: f._width, height: f._height), flipped: true) { _ in
      guard let cg = NSGraphicsContext.current?.cgContext else { return false }
      CGContextTranslateCTM(cg, -f._minX, -f._minY)
      node.draw(cg)
      return true
    }
  }
}
/// Lets what is dragged from SwiftUI views be copied or moved.
final class _DragSource: NSObject, NSDraggingSource {
  var configuration: DragConfiguration?
  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
    guard let c = configuration else { return [.copy, .move, .generic] }
    return context == .withinApplication ? c.inside.appKit : c.outside.appKit
  }
}

/// What the source of a drag lets be done with what is dragged.
public struct DragConfiguration: Sendable {
  struct Operations: Sendable {
    let copy: Bool, move: Bool, delete: Bool
    var appKit: NSDragOperation {
      var o: NSDragOperation = []
      if copy { o.formUnion([.copy, .generic]) }
      if move { o.insert(.move) }
      if delete { o.insert(.delete) }
      return o
    }
  }
  public struct OperationsWithinApp: Sendable {
    let operations: Operations
    public init(allowCopy: Bool = true, allowMove: Bool = false, allowDelete: Bool = false) {
      operations = Operations(copy: allowCopy, move: allowMove, delete: allowDelete)
    }
  }
  public struct OperationsOutsideApp: Sendable {
    let operations: Operations
    public init(allowCopy: Bool = true, allowMove: Bool = false, allowDelete: Bool = false) {
      operations = Operations(copy: allowCopy, move: allowMove, delete: allowDelete)
    }
  }
  let inside: Operations, outside: Operations
  public init(allowMove: Bool = false, allowDelete: Bool = false) {
    self.init(operationsWithinApp: .init(allowMove: allowMove, allowDelete: allowDelete),
              operationsOutsideApp: .init(allowMove: allowMove, allowDelete: allowDelete))
  }
  public init(operationsWithinApp: OperationsWithinApp, operationsOutsideApp: OperationsOutsideApp) {
    inside = operationsWithinApp.operations
    outside = operationsOutsideApp.operations
  }
}
struct _DragConfigurationKey: EnvironmentKey { static let defaultValue: DragConfiguration? = nil }
extension EnvironmentValues {
  internal var _dragConfiguration: DragConfiguration? {
    get { return self[_DragConfigurationKey.self] }
    set { self[_DragConfigurationKey.self] = newValue }
  }
}
extension View {
  public func dragConfiguration(_ configuration: DragConfiguration) -> some View { return environment(\._dragConfiguration, configuration) }
}
