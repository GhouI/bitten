// Presentations (alerts, confirmation dialogs, sheets, popovers,
// inspectors, file importers), gestures, toolbars, accessibility, and the
// modifiers that only carry hints for platforms with more chrome (they keep
// the content as it is).

import CoreGraphics
import Dispatch
import UniformTypeIdentifiers

// MARK: - presentations

/// Content shown over its host's content while `isPresented`: a dimmed
/// backdrop and the presentation centred in a box.
internal struct _PresentationModifier<Presented: View>: ViewModifier {
  var isPresented: Binding<Bool>
  var title: String?
  var presented: () -> Presented
  var onDismiss: (() -> Void)?
  var style: Style
  enum Style { case alert, sheet, popover }
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    let content = body(_Graph(), inputs).node
    guard m.isPresented.wrappedValue else { return _ViewOutputs(content) }
    let binding = m.isPresented
    let dismiss: () -> Void = {
      binding.wrappedValue = false
      m.onDismiss?()
    }
    if m.style == .sheet, let host = inputs.base.context.hostView {
      // A sheet on macOS is a window of its own over the presenting one,
      // as large as its content wants.
      let context = inputs.base.context
      let key = inputs.base.path + "#sheet"
      var env = inputs.environment
      env[_DismissKey.self] = DismissAction(action: dismiss)
      let view = AnyView(m.presented())
      MainActor.assumeIsolated {
        let sheet = context.store(key) { _SheetBox() }
        sheet.show(view, environment: env, over: host)
        context.lifecycle(key, appear: nil, disappear: { [weak sheet] in
          MainActor.assumeIsolated { sheet?.close() }
        })
      }
      return _ViewOutputs(content)
    }
    var inner = inputs.named("presented")
    inner.environment[_DismissKey.self] = DismissAction(action: dismiss)
    if m.style == .alert { inner.environment._afterButtonTap = dismiss }
    var children: [_ViewNode] = []
    if let t = m.title {
      var bold = inner
      bold.environment.font = .headline
      children.append(_TextNode(string: t, font: .headline, paint: ForegroundStyle()._paint(in: bold.environment),
                                environment: bold.environment))
    }
    children += _makeNodes(m.presented(), inputs: inner)
    let stack = _StackNode(axis: m.style == .alert ? .vertical : .vertical, alignment: .center, spacing: 10,
                           environment: inner.environment, children: children)
    let box = _PaddingNode(insets: EdgeInsets(top: 16, leading: 20, bottom: 16, trailing: 20),
                           environment: inner.environment, children: [stack])
    let card = _LayeredNode(primary: box, layer: _ShapeNode(shape: RoundedRectangle(cornerRadius: 10),
                                                             paint: Color._windowBackground.resolve(in: inner.environment).paint,
                                                             eoFill: false, stroke: nil, environment: inner.environment),
                            alignment: .center, behind: true, environment: inner.environment)
    let backdrop = _ShapeNode(shape: Rectangle(), paint: _Paint(r: 0, g: 0, b: 0, a: 0.25), eoFill: false, stroke: nil,
                              environment: inputs.environment)
    let over = _ZStackNode(alignment: .center, environment: inputs.environment,
                           children: [_FillNode(content: backdrop, environment: inputs.environment), card])
    return _ViewOutputs(_LayeredNode(primary: content, layer: _FillNode(content: over, environment: inputs.environment),
                                     alignment: .center, behind: false, environment: inputs.environment))
  }
}

/// Takes all of the space it is placed in.
internal final class _FillNode: _ViewNode {
  override func hitsContent(_ point: CGPoint) -> Bool { return frame._contains(point) }
  init(content: _ViewNode, environment: EnvironmentValues) { super.init(environment: environment, children: [content]) }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { return proposal.replacingUnspecifiedDimensions() }
  override func place(in rect: CGRect) {
    frame = rect
    children[0].place(in: rect)
  }
}

struct _AfterButtonTapKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
  /// Run after a button's action (alerts close when any button is used).
  internal var _afterButtonTap: (() -> Void)? {
    get { return self[_AfterButtonTapKey.self] }
    set { self[_AfterButtonTapKey.self] = newValue }
  }
}

public struct Visibility_Placeholder {}

extension View {
  public func alert<A: View>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                             @ViewBuilder actions: () -> A) -> some View {
    let a = actions()
    return modifier(_PresentationModifier(isPresented: isPresented, title: Text(titleKey)._string, presented: { a },
                                          onDismiss: nil, style: .alert))
  }
  public func alert<A: View, M: View>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                                      @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View {
    let a = actions(), msg = message()
    return modifier(_PresentationModifier(isPresented: isPresented, title: Text(titleKey)._string,
                                          presented: { VStack(spacing: 10) { msg; a } }, onDismiss: nil, style: .alert))
  }
  public func alert<S: StringProtocol, A: View, M: View, T>(_ title: S, isPresented: Binding<Bool>, presenting data: T?,
                                                           @ViewBuilder actions: (T) -> A,
                                                           @ViewBuilder message: (T) -> M) -> some View {
    let content: AnyView = data.map { d in AnyView(VStack(spacing: 10) { message(d); actions(d) }) } ?? AnyView(EmptyView())
    return modifier(_PresentationModifier(isPresented: isPresented, title: String(title), presented: { content },
                                          onDismiss: nil, style: .alert))
  }
  public func alert<A: View, T>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>, presenting data: T?,
                                @ViewBuilder actions: (T) -> A) -> some View {
    let content: AnyView = data.map { AnyView(actions($0)) } ?? AnyView(EmptyView())
    return modifier(_PresentationModifier(isPresented: isPresented, title: Text(titleKey)._string, presented: { content },
                                          onDismiss: nil, style: .alert))
  }
  public func confirmationDialog<A: View>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                                          titleVisibility: Visibility = .automatic,
                                          @ViewBuilder actions: () -> A) -> some View {
    let a = actions()
    return modifier(_PresentationModifier(isPresented: isPresented, title: Text(titleKey)._string, presented: { a },
                                          onDismiss: nil, style: .alert))
  }
  public func confirmationDialog<A: View>(_ title: Text, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic,
                                          @ViewBuilder actions: () -> A) -> some View {
    let a = actions()
    return modifier(_PresentationModifier(isPresented: isPresented, title: title._string, presented: { a },
                                          onDismiss: nil, style: .alert))
  }
  public func confirmationDialog<S: StringProtocol, A: View>(_ title: S, isPresented: Binding<Bool>,
                                                             titleVisibility: Visibility = .automatic,
                                                             @ViewBuilder actions: () -> A) -> some View {
    let a = actions()
    return modifier(_PresentationModifier(isPresented: isPresented, title: String(title), presented: { a },
                                          onDismiss: nil, style: .alert))
  }
  public func confirmationDialog<A: View, M: View>(_ title: Text, isPresented: Binding<Bool>,
                                                   titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A,
                                                   @ViewBuilder message: () -> M) -> some View {
    let a = actions(), m = message()
    return modifier(_PresentationModifier(isPresented: isPresented, title: title._string,
                                          presented: { VStack(spacing: 10) { m; a } }, onDismiss: nil, style: .alert))
  }
  public func confirmationDialog<S: StringProtocol, A: View, M: View>(_ title: S, isPresented: Binding<Bool>,
                                                                      titleVisibility: Visibility = .automatic,
                                                                      @ViewBuilder actions: () -> A,
                                                                      @ViewBuilder message: () -> M) -> some View {
    let a = actions(), m = message()
    return modifier(_PresentationModifier(isPresented: isPresented, title: String(title),
                                          presented: { VStack(spacing: 10) { m; a } }, onDismiss: nil, style: .alert))
  }
  public func confirmationDialog<A: View, M: View>(_ titleKey: LocalizedStringKey, isPresented: Binding<Bool>,
                                                   titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A,
                                                   @ViewBuilder message: () -> M) -> some View {
    let a = actions(), m = message()
    return modifier(_PresentationModifier(isPresented: isPresented, title: Text(titleKey)._string,
                                          presented: { VStack(spacing: 10) { m; a } }, onDismiss: nil, style: .alert))
  }
  public func sheet<C: View>(isPresented: Binding<Bool>, onDismiss: (() -> Void)? = nil,
                             @ViewBuilder content: @escaping () -> C) -> some View {
    return modifier(_PresentationModifier(isPresented: isPresented, title: nil, presented: content, onDismiss: onDismiss,
                                          style: .sheet))
  }
  public func sheet<Item: Identifiable, C: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                 @ViewBuilder content: @escaping (Item) -> C) -> some View {
    let shown = Binding<Bool>(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    return modifier(_PresentationModifier(isPresented: shown, title: nil, presented: {
      item.wrappedValue.map { AnyView(content($0)) } ?? AnyView(EmptyView())
    }, onDismiss: onDismiss, style: .sheet))
  }
  public func popover<C: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                               arrowEdge: Edge = .top, @ViewBuilder content: @escaping () -> C) -> some View {
    return modifier(_PresentationModifier(isPresented: isPresented, title: nil, presented: content, onDismiss: nil,
                                          style: .popover))
  }
  public func inspector<V: View>(isPresented: Binding<Bool>, @ViewBuilder content: () -> V) -> some View {
    let side = content()
    return _InspectorView(content: self, inspector: side, isPresented: isPresented.wrappedValue)
  }
  public func inspectorColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View { return self }
  public func interactiveDismissDisabled(_ isDisabled: Bool = true) -> some View { return self }
  public func presentationSizing<S: PresentationSizing>(_ sizing: S) -> some View { return self }
  public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType],
                           onCompletion: @escaping (Result<URL, Error>) -> Void) -> some View {
    return modifier(_FileImporterModifier(isPresented: isPresented, multiple: false) { urls in
      if let u = urls.first { onCompletion(.success(u)) }
    })
  }
  public func fileImporter(isPresented: Binding<Bool>, allowedContentTypes: [UTType], allowsMultipleSelection: Bool,
                           onCompletion: @escaping (Result<[URL], Error>) -> Void) -> some View {
    return modifier(_FileImporterModifier(isPresented: isPresented, multiple: allowsMultipleSelection) { urls in
      onCompletion(.success(urls))
    })
  }
  public func fileDialogBrowserOptions(_ options: FileDialogBrowserOptions) -> some View { return self }
  public func fileDialogDefaultDirectory(_ defaultDirectory: URL?) -> some View { return self }
}

/// File importers: there is no file panel in the container; $BITTEN_PICK
/// (newline-separated paths) stands in for the user's choice, else the
/// import is cancelled.
internal struct _FileImporterModifier: ViewModifier {
  var isPresented: Binding<Bool>
  var multiple: Bool
  var completion: ([URL]) -> Void
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let m = modifier.value
    // Once per presentation: rebuilds before the panel's answer comes (the
    // binding is still true) don't present it again.
    let box = inputs.base.context.store(inputs.base.path + "#importer") { _ImporterBox() }
    if m.isPresented.wrappedValue && !box.presenting {
      box.presenting = true
      DispatchQueue.main.async { [weak box] in
        m.isPresented.wrappedValue = false
        box?.presenting = false
        let picked = (ProcessInfo.processInfo.environment["BITTEN_PICK"] ?? "").split(separator: "\n")
          .map { URL(fileURLWithPath: String($0)) }
        if !picked.isEmpty { m.completion(m.multiple ? picked : [picked[0]]) }
      }
    }
    return body(_Graph(), inputs)
  }
}
/// Whether a file importer's panel is up.
final class _ImporterBox: _PrunableState {
  var presenting = false
}

internal struct _InspectorView<Content: View, Inspector: View>: View {
  let content: Content, inspector: Inspector, isPresented: Bool
  typealias Body = Never
  var body: Never { return fatalError("no body") }
  nonisolated static func _makeView(view: _GraphValue<_InspectorView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let main = _makeNode(v.content, inputs: inputs.named("content"))
    guard v.isPresented else { return _ViewOutputs(main) }
    let side = _FrameNode(minW: 220, idealW: 260, maxW: 260, minH: nil, idealH: nil, maxH: .infinity, alignment: .topLeading,
                          environment: inputs.environment, children: [_makeNode(v.inspector, inputs: inputs.named("inspector"))])
    return _ViewOutputs(_StackNode(axis: .horizontal, alignment: .center, spacing: 0, environment: inputs.environment,
                                   children: [main, _DividerNode(environment: inputs.environment), side]))
  }
}

public enum PopoverAttachmentAnchor: Sendable {
  case rect(Anchor<CGRect>.Source)
  case point(UnitPoint)
}
public struct Anchor<Value> {
  /// Frozen in Apple's SDK (one word): the app reads `bounds` from rax.
  @frozen
  public struct Source: Sendable {
    @usableFromInline let id: Int
  }
}
extension Anchor.Source where Value == CGRect {
  public static var bounds: Anchor<CGRect>.Source { return Anchor<CGRect>.Source(id: 0) }
  public static func rect(_ r: CGRect) -> Anchor<CGRect>.Source { return Anchor<CGRect>.Source(id: 1) }
}
extension Anchor.Source where Value == CGPoint {
  public static var center: Anchor<CGPoint>.Source { return Anchor<CGPoint>.Source(id: 2) }
  public static func point(_ p: CGPoint) -> Anchor<CGPoint>.Source { return Anchor<CGPoint>.Source(id: 3) }
}
public protocol PresentationSizing {}
public struct FittedPresentationSizing: PresentationSizing { public init() {} }
public struct AutomaticPresentationSizing: PresentationSizing { public init() {} }
public struct FormPresentationSizing: PresentationSizing { public init() {} }
extension PresentationSizing where Self == FittedPresentationSizing { public static var fitted: FittedPresentationSizing { return .init() } }
extension PresentationSizing where Self == AutomaticPresentationSizing {
  public static var automatic: AutomaticPresentationSizing { return .init() }
}
extension PresentationSizing where Self == FormPresentationSizing { public static var form: FormPresentationSizing { return .init() } }
public struct FileDialogBrowserOptions: OptionSet, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }
  public static let enumeratePackages = FileDialogBrowserOptions(rawValue: 1)
  public static let includeHiddenFiles = FileDialogBrowserOptions(rawValue: 2)
  public static let displayFileExtensions = FileDialogBrowserOptions(rawValue: 4)
}

// MARK: - gestures

@frozen
public struct GestureMask: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let none = GestureMask([])
  public static let gesture = GestureMask(rawValue: 1)
  public static let subviews = GestureMask(rawValue: 2)
  public static let all = GestureMask(rawValue: 3)
}

/// What a gesture does with clicks and drags on its view's node.
public struct _GestureHandlers {
  var tap: ((CGPoint) -> Void)?
  var changed: ((CGPoint, CGPoint) -> Void)?
  var ended: ((CGPoint, CGPoint) -> Void)?
  init(tap: ((CGPoint) -> Void)? = nil, changed: ((CGPoint, CGPoint) -> Void)? = nil,
       ended: ((CGPoint, CGPoint) -> Void)? = nil) {
    self.tap = tap
    self.changed = changed
    self.ended = ended
  }
}

public protocol Gesture {
  associatedtype Value
  associatedtype Body: Gesture
  var body: Body { get }
  func _handlers() -> _GestureHandlers
}
extension Gesture {
  public var body: Never { fatalError("primitive gesture") }
  public func _handlers() -> _GestureHandlers { return _GestureHandlers() }
}
extension Never: Gesture {
  public typealias Value = Never
}

public struct TapGesture: Gesture {
  public var count: Int
  var action: (() -> Void)?
  public init(count: Int = 1) {
    self.count = count
    action = nil
  }
  public typealias Value = ()
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers {
    let a = action
    return _GestureHandlers(tap: { _ in a?() })
  }
}

/// Gestures whose values are drags: a drag gesture, with actions added
/// (`.onChanged { }.onEnded { }` keeps both).
internal protocol _DragGestureChain {}

public struct DragGesture: Gesture {
  public struct Value: Equatable, Sendable {
    public var time: Date
    public var location: CGPoint
    public var startLocation: CGPoint
    public var translation: CGSize {
      return CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y)
    }
    public var velocity: CGSize { return CGSize(width: 0, height: 0) }
    public var predictedEndLocation: CGPoint { return location }
    public var predictedEndTranslation: CGSize { return translation }
    public static func == (a: Value, b: Value) -> Bool {
      return a.location.x == b.location.x && a.location.y == b.location.y && a.startLocation.x == b.startLocation.x &&
        a.startLocation.y == b.startLocation.y
    }
  }
  public var minimumDistance: CGFloat
  public init(minimumDistance: CGFloat = 10) { self.minimumDistance = minimumDistance }
  public init<C: CoordinateSpaceProtocol>(minimumDistance: CGFloat = 10, coordinateSpace: C) {
    self.minimumDistance = minimumDistance
  }
  public typealias Body = Never
}

public struct _ChangedGesture<Content: Gesture>: Gesture where Content.Value: Equatable {
  let content: Content
  let action: (Content.Value) -> Void
  public typealias Value = Content.Value
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers {
    var h = content._handlers()
    if Content.self is _DragGestureChain.Type {
      let a = action
      let prior = h.changed
      h.changed = { start, p in
        prior?(start, p)
        a(DragGesture.Value(time: Date(), location: p, startLocation: start) as! Content.Value)
      }
    }
    return h
  }
}
public struct _EndedGesture<Content: Gesture>: Gesture {
  let content: Content
  let action: (Content.Value) -> Void
  public typealias Value = Content.Value
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers {
    var h = content._handlers()
    let a = action
    if Content.self is _DragGestureChain.Type {
      let prior = h.ended
      h.ended = { start, p in
        prior?(start, p)
        a(DragGesture.Value(time: Date(), location: p, startLocation: start) as! Content.Value)
      }
    } else if Content.Value.self == Void.self {
      let prior = h.tap
      h.tap = { p in
        prior?(p)
        a(() as! Content.Value)
      }
    }
    return h
  }
}
extension DragGesture: _DragGestureChain {}
extension _ChangedGesture: _DragGestureChain where Content: _DragGestureChain {}
extension _EndedGesture: _DragGestureChain where Content: _DragGestureChain {}

public struct _MapGesture<Content: Gesture, Value>: Gesture {
  let content: Content
  let transform: (Content.Value) -> Value
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers { return content._handlers() }
}
public struct AnyGesture<Value>: Gesture {
  let handlers: () -> _GestureHandlers
  public init<T: Gesture>(_ gesture: T) where Value == T.Value { handlers = { gesture._handlers() } }
  public typealias Body = Never
  public func _handlers() -> _GestureHandlers { return handlers() }
}
extension Gesture {
  public func onEnded(_ action: @escaping (Value) -> Void) -> _EndedGesture<Self> {
    return _EndedGesture(content: self, action: action)
  }
  public func map<T>(_ body: @escaping (Value) -> T) -> _MapGesture<Self, T> {
    return _MapGesture(content: self, transform: body)
  }
}
extension Gesture where Value: Equatable {
  public func onChanged(_ action: @escaping (Value) -> Void) -> _ChangedGesture<Self> {
    return _ChangedGesture(content: self, action: action)
  }
}

internal struct _GestureModifier<G: Gesture>: ViewModifier {
  var gesture: G
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let h = modifier.value.gesture._handlers()
    let node = _ControlNode(environment: inputs.environment, children: [body(_Graph(), inputs).node])
    if let t = h.tap { node.onTap = t }
    if h.changed != nil || h.ended != nil {
      node.onDrag = { start, p, ended in
        if ended { h.ended?(start, p) } else { h.changed?(start, p) }
      }
    }
    return _ViewOutputs(node)
  }
}

extension View {
  public func gesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture))
  }
  public func simultaneousGesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture))
  }
  public func highPriorityGesture<G: Gesture>(_ gesture: G, including mask: GestureMask = .all) -> some View {
    return modifier(_GestureModifier(gesture: gesture))
  }
  public func onTapGesture(count: Int = 1, perform action: @escaping () -> Void) -> some View {
    var g = TapGesture(count: count)
    g.action = action
    return modifier(_GestureModifier(gesture: g))
  }
  public func onTapGesture<C: CoordinateSpaceProtocol>(count: Int = 1, coordinateSpace: C,
                                                       perform action: @escaping (CGPoint) -> Void) -> some View {
    return modifier(_PointTapModifier(action: action))
  }
  public func onLongPressGesture(minimumDuration: Double = 0.5, maximumDistance: CGFloat = 10,
                                 perform action: @escaping () -> Void,
                                 onPressingChanged: ((Bool) -> Void)? = nil) -> some View {
    return onTapGesture(perform: action)
  }
}
internal struct _PointTapModifier: ViewModifier {
  var action: (CGPoint) -> Void
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let a = modifier.value.action
    let node = _ControlNode(environment: inputs.environment, children: [body(_Graph(), inputs).node])
    node.onTap = { [unowned node] p in a(CGPoint(x: p.x - node.frame._minX, y: p.y - node.frame._minY)) }
    return _ViewOutputs(node)
  }
}

// MARK: - keys and commands

public struct KeyPress: Sendable {
  public enum Result: Sendable { case handled, ignored }
  public enum Phases: Sendable { case down, `repeat`, up, all }
  public let key: KeyEquivalent
  public let characters: String
  public let modifiers: EventModifiers
}
public enum MoveCommandDirection: Hashable, Sendable { case up, down, left, right }

/// Keys the hosting view's focused tree did not use.
internal struct _KeyHandlerModifier: ViewModifier {
  var handle: (String, UInt16) -> Bool
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _ViewOutputs(_KeyNode(handle: modifier.value.handle, content: body(_Graph(), inputs).node,
                                 environment: inputs.environment))
  }
}
internal final class _KeyNode: _ViewNode {
  let handle: (String, UInt16) -> Bool
  init(handle: @escaping (String, UInt16) -> Bool, content: _ViewNode, environment: EnvironmentValues) {
    self.handle = handle
    super.init(environment: environment, children: [content])
  }
  override func key(_ characters: String, keyCode: UInt16) -> Bool {
    if super.key(characters, keyCode: keyCode) { return true }
    return handle(characters, keyCode)
  }
}

extension View {
  public func onKeyPress(_ key: KeyEquivalent, action: @escaping () -> KeyPress.Result) -> some View {
    let want = key.character
    return modifier(_KeyHandlerModifier { chars, code in
      let c: Character? = code == 36 ? "\r" : code == 53 ? "\u{1B}" : chars.first
      return c == want && action() == .handled
    })
  }
  public func onExitCommand(perform action: (() -> Void)?) -> some View {
    return modifier(_KeyHandlerModifier { _, code in
      guard code == 53, let a = action else { return false }
      a()
      return true
    })
  }
  public func onMoveCommand(perform action: ((MoveCommandDirection) -> Void)?) -> some View {
    return modifier(_KeyHandlerModifier { _, code in
      let dir: MoveCommandDirection? = code == 126 ? .up : code == 125 ? .down : code == 123 ? .left : code == 124 ? .right : nil
      guard let d = dir, let a = action else { return false }
      a(d)
      return true
    })
  }
  public func modifierKeyAlternate<V: View>(_ modifiers: EventModifiers, @ViewBuilder _ alternate: () -> V) -> some View {
    return self
  }
  /// The text shows as a tool tip when the pointer rests on the view.
  public func help(_ textKey: LocalizedStringKey) -> some View { return modifier(_HelpModifier(text: Text(textKey)._string)) }
  public func help<S: StringProtocol>(_ text: S) -> some View { return modifier(_HelpModifier(text: String(text))) }
  public func help(_ text: Text) -> some View { return modifier(_HelpModifier(text: text._string)) }
}

// MARK: - hover and pointer

public enum HoverPhase: Equatable, Sendable {
  case active(CGPoint)
  case ended
}
public struct PointerStyle: Sendable {
  let id: Int
  public static let `default` = PointerStyle(id: 0)
  public static let link = PointerStyle(id: 1)
  public static let horizontalText = PointerStyle(id: 2)
  public static let grabIdle = PointerStyle(id: 3)
  public static let grabActive = PointerStyle(id: 4)
  public static var columnResize: PointerStyle { return PointerStyle(id: 6) }
  public static var rowResize: PointerStyle { return PointerStyle(id: 7) }
  public static func frameResize(position: FrameResizePosition, directions: FrameResizeDirection.Set = .all) -> PointerStyle {
    return PointerStyle(id: 5)
  }
}
public enum FrameResizePosition: Int8, Sendable { case top, leading, bottom, trailing, topLeading, topTrailing, bottomLeading, bottomTrailing }
public enum FrameResizeDirection: Int8, Sendable {
  case inward, outward
  public struct Set: OptionSet, Sendable {
    public let rawValue: Int8
    public init(rawValue: Int8) { self.rawValue = rawValue }
    public static let inward = Set(rawValue: 1)
    public static let outward = Set(rawValue: 2)
    public static let all: Set = [.inward, .outward]
  }
}
/// A region that reports the pointer entering, moving in and leaving it
/// (its frame; the hosting view tracks the mouse).
internal final class _HoverNode: _ViewNode {
  var entered: ((Bool) -> Void)?
  var moved: ((HoverPhase) -> Void)?
  override func collectHover(_ point: CGPoint, path: String, into: inout [(String, _HoverNode, CGPoint)]) {
    if frame._contains(point) { into.append((path, self, point)) }
    super.collectHover(point, path: path, into: &into)
  }
  /// The pointer is over the region (at `point`, host coordinates) or, nil, left it.
  func hover(_ point: CGPoint?, entering: Bool) {
    MainActor.assumeIsolated {
      if entering || point == nil { entered?(point != nil) }
      if let p = point {
        moved?(.active(CGPoint(x: p.x - frame._minX, y: p.y - frame._minY)))
      } else {
        moved?(.ended)
      }
    }
  }
}
internal struct _ContinuousHoverModifier: ViewModifier {
  var action: (HoverPhase) -> Void
  typealias Body = Never
  func body(content: Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let node = _HoverNode(environment: inputs.environment, children: [body(_Graph(), inputs).node])
    node.moved = modifier.value.action
    return _ViewOutputs(node)
  }
}
extension View {
  public func onHover(perform action: @escaping (Bool) -> Void) -> some View {
    return modifier(_HoverRegionModifier(action))
  }
  public func onContinuousHover<C: CoordinateSpaceProtocol>(coordinateSpace: C,
                                                            perform action: @escaping (HoverPhase) -> Void) -> some View {
    return modifier(_ContinuousHoverModifier(action: action))
  }
  public func onContinuousHover(coordinateSpace: CoordinateSpace = .local, perform action: @escaping (HoverPhase) -> Void) -> some View {
    return modifier(_ContinuousHoverModifier(action: action))
  }
  public func pointerStyle(_ style: PointerStyle?) -> some View { return self }
}
public enum CoordinateSpace: Hashable, Sendable {
  case global, local
  case named(AnyHashable)
}

// MARK: - scrolling hints

@frozen
public struct ScrollIndicatorVisibility: Equatable, Sendable {
  @usableFromInline let id: Int
  public static let automatic = ScrollIndicatorVisibility(id: 0)
  public static let visible = ScrollIndicatorVisibility(id: 1)
  public static let hidden = ScrollIndicatorVisibility(id: 2)
  public static let never = ScrollIndicatorVisibility(id: 3)
}
public struct ScrollBounceBehavior: Sendable {
  let id: Int
  public static let automatic = ScrollBounceBehavior(id: 0)
  public static let always = ScrollBounceBehavior(id: 1)
  public static let basedOnSize = ScrollBounceBehavior(id: 2)
}
public struct ScrollAnchorRole: Hashable, Sendable {
  let id: Int
  public static let initialOffset = ScrollAnchorRole(id: 0)
  public static let sizeChanges = ScrollAnchorRole(id: 1)
  public static let alignment = ScrollAnchorRole(id: 2)
}
public struct ContentMarginPlacement: Sendable {
  let id: Int
  public static let automatic = ContentMarginPlacement(id: 0)
  public static let scrollContent = ContentMarginPlacement(id: 1)
  public static let scrollIndicators = ContentMarginPlacement(id: 2)
}
public struct ScrollPosition: Equatable, Sendable {
  public var edge: Edge?
  public var point: CGPoint?
  public var isPositionedByUser: Bool { return false }
  public init(edge: Edge? = nil) { self.edge = edge }
  public init(idType: Any.Type = Never.self) {}
  public init<ID: Hashable & Sendable>(idType: ID.Type, y: CGFloat) { point = CGPoint(x: 0, y: y) }
  public init<ID: Hashable & Sendable>(idType: ID.Type, x: CGFloat) { point = CGPoint(x: x, y: 0) }
  public init<ID: Hashable & Sendable>(idType: ID.Type, point: CGPoint) { self.point = point }
  public init<ID: Hashable & Sendable>(idType: ID.Type, edge: Edge) { self.edge = edge }
  public mutating func scrollTo(edge: Edge) { self.edge = edge }
  public mutating func scrollTo(point: CGPoint) { self.point = point }
  public static func == (a: ScrollPosition, b: ScrollPosition) -> Bool { return a.edge == b.edge }
}
public struct ScrollGeometry: Equatable, Sendable {
  public var contentOffset: CGPoint
  public var contentSize: CGSize
  public var contentInsets: EdgeInsets
  public var containerSize: CGSize
  public var visibleRect: CGRect { return CGRect(origin: contentOffset, size: containerSize) }
  public var bounds: CGRect { return visibleRect }
  public static func == (a: ScrollGeometry, b: ScrollGeometry) -> Bool {
    return a.contentOffset.x == b.contentOffset.x && a.contentOffset.y == b.contentOffset.y &&
      a.contentSize.width == b.contentSize.width && a.contentSize.height == b.contentSize.height
  }
}
@frozen
public enum ScrollPhase: Equatable, Sendable {
  case idle, tracking, interacting, decelerating, animating
  public var isScrolling: Bool { return self != .idle }
}
extension View {
  public func scrollIndicators(_ visibility: ScrollIndicatorVisibility, axes: Axis.Set = [.vertical, .horizontal]) -> some View {
    return self
  }
  public func scrollBounceBehavior(_ behavior: ScrollBounceBehavior, axes: Axis.Set = [.vertical]) -> some View { return self }
  public func scrollClipDisabled(_ disabled: Bool = true) -> some View { return self }
  public func scrollContentBackground(_ visibility: Visibility) -> some View { return self }
  public func scrollTargetLayout(isEnabled: Bool = true) -> some View { return self }
  public func scrollPosition(_ position: Binding<ScrollPosition>, anchor: UnitPoint? = nil) -> some View { return self }
  public func scrollPosition<ID: Hashable>(id: Binding<ID?>, anchor: UnitPoint? = nil) -> some View { return self }
  /// Where scroll views inside start (and stay, as their content grows,
  /// and align content smaller than they are): `.bottom` for a log.
  public func defaultScrollAnchor(_ anchor: UnitPoint?) -> some View {
    return transformEnvironment(\._scrollAnchors) { $0 = _ScrollAnchors(initial: anchor, sizeChanges: anchor, alignment: anchor) }
  }
  public func defaultScrollAnchor(_ anchor: UnitPoint?, for role: ScrollAnchorRole) -> some View {
    return transformEnvironment(\._scrollAnchors) { a in
      switch role.id {
      case 0: a.initial = anchor
      case 1: a.sizeChanges = anchor
      default: a.alignment = anchor
      }
    }
  }
  public func contentMargins(_ edges: Edge.Set = .all, _ length: CGFloat?, for placement: ContentMarginPlacement = .automatic) -> some View {
    return padding(edges, length)
  }
  public func onScrollGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (ScrollGeometry) -> T,
                                                   action: @escaping (T, T) -> Void) -> some View {
    return self
  }
  public func onScrollPhaseChange(_ action: @escaping (ScrollPhase, ScrollPhase) -> Void) -> some View { return self }
  /// Inlinable in Apple's SDK, so programs see through the opaque result to
  /// ModifiedContent<Self, _InsetViewModifier<V>> and lay it out themselves:
  /// the underlying type must be exactly that.
  public func safeAreaInset<V: View>(edge: VerticalEdge, alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
                                     @ViewBuilder content: () -> V) -> some View {
    return modifier(_InsetViewModifier(content: content(), edge: edge == .top ? .top : .bottom, regions: .container,
                                       spacing: spacing, alignmentKey: alignment.key))
  }
  public func safeAreaInset<V: View>(edge: HorizontalEdge, alignment: VerticalAlignment = .center, spacing: CGFloat? = nil,
                                     @ViewBuilder content: () -> V) -> some View {
    return modifier(_InsetViewModifier(content: content(), edge: edge == .leading ? .leading : .trailing,
                                       regions: .container, spacing: spacing, alignmentKey: alignment.key))
  }
  public func ignoresSafeArea(_ regions: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some View { return self }
}
@frozen
public struct SafeAreaRegions: OptionSet, Sendable {
  public let rawValue: UInt
  @inlinable public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let container = SafeAreaRegions(rawValue: 1)
  public static let keyboard = SafeAreaRegions(rawValue: 2)
  public static let all = SafeAreaRegions(rawValue: ~0)
}
@frozen
public struct _SafeAreaRegionsIgnoringLayout: _NodeModifier {
  public var regions: SafeAreaRegions
  public var edges: Edge.Set
  @inlinable public init(regions: SafeAreaRegions, edges: Edge.Set) {
    self.regions = regions
    self.edges = edges
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode { return content }
}

// MARK: - lists, symbols, selection

public protocol ListStyle {}
public struct SidebarListStyle: ListStyle { public init() {} }
public struct PlainListStyle: ListStyle { public init() {} }
public struct InsetListStyle: ListStyle { public init() {} }
public struct BorderedListStyle: ListStyle { public init() {} }
public struct DefaultListStyle: ListStyle { public init() {} }
extension ListStyle where Self == SidebarListStyle { public static var sidebar: SidebarListStyle { return .init() } }
extension ListStyle where Self == PlainListStyle { public static var plain: PlainListStyle { return .init() } }
extension ListStyle where Self == InsetListStyle { public static var inset: InsetListStyle { return .init() } }
extension ListStyle where Self == BorderedListStyle { public static var bordered: BorderedListStyle { return .init() } }
extension ListStyle where Self == DefaultListStyle { public static var automatic: DefaultListStyle { return .init() } }

public struct SymbolVariants: Hashable, Sendable {
  let id: Int
  public static let none = SymbolVariants(id: 0)
  public static let circle = SymbolVariants(id: 1)
  public static let square = SymbolVariants(id: 2)
  public static let fill = SymbolVariants(id: 3)
  public static let slash = SymbolVariants(id: 4)
  public static let rectangle = SymbolVariants(id: 5)
}

public protocol TextSelectability {}
public struct EnabledTextSelectability: TextSelectability { public init() {} }
public struct DisabledTextSelectability: TextSelectability { public init() {} }
extension TextSelectability where Self == EnabledTextSelectability { public static var enabled: EnabledTextSelectability { return .init() } }
extension TextSelectability where Self == DisabledTextSelectability { public static var disabled: DisabledTextSelectability { return .init() } }

extension View {
  public func listStyle<S: ListStyle>(_ style: S) -> some View { return self }
  public func listRowSeparator(_ visibility: Visibility, edges: VerticalEdge.Set = .all) -> some View { return self }
  public func symbolVariant(_ variant: SymbolVariants) -> some View { return self }
  /// With `.enabled`, a drag across the view's text selects it, and Copy
  /// copies it (a click clears the selection).
  public func textSelection<S: TextSelectability>(_ selectability: S) -> some View {
    return modifier(_TextSelectionModifier(enabled: S.self == EnabledTextSelectability.self))
  }
  public func monospacedDigit() -> some View { return self }
  public func toolbarBackgroundVisibility(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { return self }
  public func toolbar(removing defaultItemKind: ToolbarDefaultItemKind?) -> some View { return self }
  public func toolbar(_ visibility: Visibility, for bars: ToolbarPlacement...) -> some View { return self }
  /// A right click on the view shows its menu items (buttons, dividers,
  /// menus) as a context menu.
  public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> some View {
    return modifier(_ContextMenuModifier(items: menuItems()))
  }
  public func colorEffect(_ shader: Shader, isEnabled: Bool = true) -> some View { return self }
  nonisolated public func visualEffect<E: VisualEffect>(
    _ effect: @escaping @Sendable (EmptyVisualEffect, GeometryProxy) -> E) -> some View {
    return self
  }
  nonisolated public func keyframeAnimator<Value, C: View, K: Keyframes>(
    initialValue: Value, repeating: Bool = true,
    @ViewBuilder content: @escaping @Sendable (PlaceholderContentView<Self>, Value) -> C,
    @KeyframesBuilder<Value> keyframes: @escaping (Value) -> K) -> some View where Value == K.Value {
    return content(PlaceholderContentView(content: self), initialValue)
  }
}
extension VerticalEdge {
  /// Frozen in Apple's SDK: programs take its static values from rax/eax.
  @frozen
  public struct Set: OptionSet, Sendable {
    public let rawValue: Int8
    public init(rawValue: Int8) { self.rawValue = rawValue }
    public static let top = Set(rawValue: 1)
    public static let bottom = Set(rawValue: 2)
    public static let all: Set = [.top, .bottom]
  }
}

public protocol VisualEffect: Sendable {}
public struct EmptyVisualEffect: VisualEffect { public init() {} }
public struct Shader: Equatable, Sendable {
  public struct Argument: Equatable, Sendable {
    public static func float(_ x: Double) -> Argument { return Argument() }
    public static func color(_ c: Color) -> Argument { return Argument() }
    public static func _float(_ x: Float) -> Argument { return Argument() }
    public static func _float2(_ x: Float, _ y: Float) -> Argument { return Argument() }
    public static func _float3(_ x: Float, _ y: Float, _ z: Float) -> Argument { return Argument() }
    public static func _float4(_ x: Float, _ y: Float, _ z: Float, _ w: Float) -> Argument { return Argument() }
    public static var boundingRect: Argument { return Argument() }
  }
  let name: String
  public static func == (a: Shader, b: Shader) -> Bool { return a.name == b.name }
}
@dynamicCallable @dynamicMemberLookup
public struct ShaderFunction: Equatable, Sendable {
  public let name: String
  public func dynamicallyCall(withArguments args: [Shader.Argument]) -> Shader { return Shader(name: name) }
  public subscript(dynamicMember name: String) -> (Shader.Argument...) -> Shader { return { _ in Shader(name: name) } }
  public func callAsFunction(_ arguments: Shader.Argument...) -> Shader { return Shader(name: name) }
}
@dynamicMemberLookup
public struct ShaderLibrary: Equatable, Sendable {
  let id: Int
  public static let `default` = ShaderLibrary(id: 0)
  public static func bundle(_ bundle: Bundle) -> ShaderLibrary { return ShaderLibrary(id: 1) }
  public init(url: URL) { id = 2 }
  public init(data: Data) { id = 3 }
  init(id: Int) { self.id = id }
  public static subscript(dynamicMember name: String) -> ShaderFunction { return ShaderFunction(name: name) }
  public subscript(dynamicMember name: String) -> ShaderFunction { return ShaderFunction(name: name) }
}

public protocol Keyframes<Value> {
  associatedtype Value = Self.Body.Value
  associatedtype Body: Keyframes
  var body: Body { get }
}
extension Never: Keyframes {}
/// Keyframes are not played here: the animator shows its initial value.
public struct _KeyframesSequence<Value, A, B>: Keyframes {
  public typealias Body = Never
  public var body: Never { fatalError("no body") }
  var first: A, second: B
}
@resultBuilder
public struct KeyframesBuilder<Value> {
  public static func buildExpression<K: Keyframes>(_ k: K) -> K where Value == K.Value { return k }
  public static func buildPartialBlock<K: Keyframes>(first k: K) -> K where Value == K.Value { return k }
  public static func buildPartialBlock<A: Keyframes, B: Keyframes>(accumulated: A, next: B) -> some Keyframes<Value>
    where Value == A.Value, A.Value == B.Value {
    return _KeyframesSequence<Value, A, B>(first: accumulated, second: next)
  }
  public static func buildFinalResult<K: Keyframes>(_ k: K) -> K where Value == K.Value { return k }
  public static func buildBlock<K: Keyframes>(_ k: K) -> K { return k }
}
public protocol KeyframeTrackContent<Value> {
  associatedtype Value: Animatable = Self.Body.Value
  associatedtype Body: KeyframeTrackContent
  var body: Body { get }
}
public struct _KeyframeTrackSequence<Value: Animatable, A, B>: KeyframeTrackContent {
  public typealias Body = _KeyframeTrackSequence
  public var body: _KeyframeTrackSequence { return self }
  var first: A, second: B
}
@resultBuilder
public struct KeyframeTrackContentBuilder<Value: Animatable> {
  public static func buildExpression<K: KeyframeTrackContent>(_ k: K) -> K where Value == K.Value { return k }
  public static func buildPartialBlock<K: KeyframeTrackContent>(first k: K) -> K where Value == K.Value { return k }
  public static func buildPartialBlock<A: KeyframeTrackContent, B: KeyframeTrackContent>(accumulated: A, next: B)
    -> some KeyframeTrackContent<Value> where Value == A.Value, A.Value == B.Value {
    return _KeyframeTrackSequence<Value, A, B>(first: accumulated, second: next)
  }
  public static func buildFinalResult<K: KeyframeTrackContent>(_ k: K) -> K where Value == K.Value { return k }
}
public struct KeyframeTrack<Root, Value: Animatable, Content: KeyframeTrackContent>: Keyframes where Value == Content.Value {
  public typealias Body = KeyframeTrack
  public var body: KeyframeTrack { return self }
  let content: Content
  public init(_ keyPath: WritableKeyPath<Root, Value>, @KeyframeTrackContentBuilder<Value> content: () -> Content) {
    self.content = content()
  }
}
extension KeyframeTrack where Root == Value {
  public init(@KeyframeTrackContentBuilder<Root> content: () -> Content) { self.content = content() }
}
public struct LinearKeyframe<Value: Animatable>: KeyframeTrackContent {
  public typealias Body = LinearKeyframe
  public var body: LinearKeyframe { return self }
  public init(_ to: Value, duration: TimeInterval, timingCurve: UnitCurve = .linear) {}
}
public struct SpringKeyframe<Value: Animatable>: KeyframeTrackContent {
  public typealias Body = SpringKeyframe
  public var body: SpringKeyframe { return self }
  public init(_ to: Value, duration: TimeInterval? = nil, spring: Spring = Spring(), startVelocity: Value? = nil) {}
}
public struct CubicKeyframe<Value: Animatable>: KeyframeTrackContent {
  public typealias Body = CubicKeyframe
  public var body: CubicKeyframe { return self }
  public init(_ to: Value, duration: TimeInterval, startVelocity: Value? = nil, endVelocity: Value? = nil) {}
}
public struct MoveKeyframe<Value: Animatable>: KeyframeTrackContent {
  public typealias Body = MoveKeyframe
  public var body: MoveKeyframe { return self }
  public init(_ to: Value) {}
}
public struct UnitCurve: Hashable, Sendable {
  let id: Int
  public static let linear = UnitCurve(id: 0)
  public static let easeIn = UnitCurve(id: 1)
  public static let easeOut = UnitCurve(id: 2)
  public static let easeInOut = UnitCurve(id: 3)
  public static func bezier(startControlPoint: UnitPoint, endControlPoint: UnitPoint) -> UnitCurve { return UnitCurve(id: 4) }
}
public struct Spring: Hashable, Sendable {
  public init(duration: TimeInterval = 0.5, bounce: Double = 0) {}
  public init(response: Double, dampingRatio: Double) {}
}

// MARK: - toolbars

internal struct _ToolbarModifier<Content: ToolbarContent>: ViewModifier {
  var content: Content
  typealias Body = Never
  func body(content: Self.Content) -> Never { fatalError("no body") }
  static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                        body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let main = body(_Graph(), inputs).node
    var list = _ToolbarItemList()
    let tc = modifier.value.content
    Content._makeContent(content: _GraphValue({ tc }), inputs: inputs.base, resolved: &list)
    guard !list.items.isEmpty else { return _ViewOutputs(main) }
    let items = list.items.enumerated().map { i, e in _makeNode(e.make(), inputs: inputs.named("toolbar\(i)")) }
    var bar: [_ViewNode] = [_SpacerNode(minLength: 0, environment: inputs.environment)]
    bar += items
    let row = _PaddingNode(insets: EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8), environment: inputs.environment,
                           children: [_StackNode(axis: .horizontal, alignment: .center, spacing: 8,
                                                 environment: inputs.environment, children: bar)])
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: .center, spacing: 0, environment: inputs.environment,
                                   children: [row, _DividerNode(environment: inputs.environment), main]))
  }
}
extension View {
  public func toolbar<C: ToolbarContent>(@ToolbarContentBuilder content: () -> C) -> some View {
    return modifier(_ToolbarModifier(content: content()))
  }
  public func toolbar<C: View>(@ViewBuilder content: () -> C) -> some View {
    let c = content()
    return modifier(_ToolbarModifier(content: ToolbarItem(placement: .automatic) { c }))
  }
}

// MARK: - accessibility (kept, not acted on)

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

/// The window a presented sheet lives in, kept while it is presented.
@MainActor
internal final class _SheetBox {
  var window: NSWindow?
  var host: NSHostingView<AnyView>?

  func show(_ content: AnyView, environment: EnvironmentValues, over presenter: NSView) {
    // A sheet's card: the window background, rounded, with a hairline edge
    // so it stands apart from the window under it.
    let shape = RoundedRectangle(cornerRadius: 10)
    let view = AnyView(content
      .background(shape.fill(Color._windowBackground))
      .overlay(shape.stroke(Color.primary.opacity(0.22), lineWidth: 1)))
    if let host = host {
      host._environment = environment
      host.rootView = view
      return
    }
    let host = NSHostingView(rootView: view)
    host._environment = environment
    self.host = host
    // Opened once the presenting view's update is over: it may be in the
    // middle of a layout pass now.
    DispatchQueue.main.async { [weak self, weak presenter] in
      guard let self = self, self.host === host, let parent = presenter?.window else { return }
      let ideal = host.fittingContentSize
      let size = CGSize(width: max(ideal.width, 1), height: max(ideal.height, 1))
      let w = NSWindow(contentRect: NSMakeRect(0, 0, size.width, size.height), styleMask: [],
                       backing: .buffered, defer: false)
      w.isReleasedWhenClosed = false
      w.isOpaque = false
      w.backgroundColor = .clear
      w.contentView = host
      self.window = w
      parent.beginSheet(w, completionHandler: nil)
    }
  }

  func close() {
    host = nil
    guard let w = window else { return }
    window = nil
    if let parent = w.sheetParent { parent.endSheet(w) } else { w.orderOut(nil) }
  }
  /// A sheet still up when its state goes (its host went) is closed.
  deinit {
    guard let w = window else { return }
    let dismiss = {
      MainActor.assumeIsolated {
        if let parent = w.sheetParent { parent.endSheet(w) } else { w.orderOut(nil) }
      }
    }
    if Thread.isMainThread { dismiss() } else { DispatchQueue.main.async(execute: dismiss) }
  }
}


// MARK: - context menus

@frozen
public struct _ContextMenuModifier<Items: View>: ViewModifier {
  @usableFromInline let items: Items
  @inlinable init(items: Items) { self.items = items }
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let items = modifier.value.items
    let node = _ContextMenuNode(content: body(_Graph(), inputs).node, environment: inputs.environment,
                                entries: { _menuItems(items) })
    return _ViewOutputs(node)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// A view with a context menu; its entries are made when it is shown.
internal final class _ContextMenuNode: _ViewNode {
  let entries: () -> [_MenuItemEntry]
  init(content: _ViewNode, environment: EnvironmentValues, entries: @escaping () -> [_MenuItemEntry]) {
    self.entries = entries
    super.init(environment: environment, children: [content])
  }
}

/// The context menu of the innermost view at `point` that has one.
internal func _contextMenuEntries(_ node: _ViewNode, at point: CGPoint) -> (() -> [_MenuItemEntry])? {
  guard node.frame._contains(point) else { return nil }
  for c in node.children.reversed() {
    if let e = _contextMenuEntries(c, at: point) { return e }
  }
  return (node as? _ContextMenuNode)?.entries
}

/// Calls an entry's action when its menu item is chosen. Each item keeps
/// its target (as its represented object): a context menu lives only as
/// long as it is shown.
internal final class _ContextMenuTarget: NSObject {
  let action: () -> Void
  init(_ action: @escaping () -> Void) { self.action = action }
  @objc(performContextMenuAction:) func perform(_ sender: Any?) { action() }
}

@MainActor
internal func _bn_contextMenu(_ entries: [_MenuItemEntry]) -> NSMenu {
  let menu = NSMenu(title: "")
  for e in entries {
    if e.isSeparator {
      menu.addItem(NSMenuItem.separator())
      continue
    }
    var key = ""
    var mods: NSEvent.ModifierFlags = []
    if let s = e.shortcut {
      key = String(s.key.character)
      if s.modifiers.contains(.command) { mods.insert(.command) }
      if s.modifiers.contains(.shift) { mods.insert(.shift) }
      if s.modifiers.contains(.option) { mods.insert(.option) }
      if s.modifiers.contains(.control) { mods.insert(.control) }
    }
    let item = NSMenuItem(title: e.title, action: nil, keyEquivalent: key)
    item.keyEquivalentModifierMask = mods
    if let children = e.children {
      item.submenu = _bn_contextMenu(children)
    } else if let action = e.action {
      let target = _ContextMenuTarget { MainActor.assumeIsolated { action() } }
      item.target = target
      item.action = #selector(_ContextMenuTarget.perform(_:))
      item.representedObject = target
    }
    menu.addItem(item)
  }
  return menu
}


// MARK: - help (tool tips)

public struct _HelpModifier: ViewModifier {
  let text: String
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    return _ViewOutputs(_HelpNode(content: body(_Graph(), inputs).node, environment: inputs.environment,
                                  text: modifier.value.text))
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

internal final class _HelpNode: _ViewNode {
  let text: String
  init(content: _ViewNode, environment: EnvironmentValues, text: String) {
    self.text = text
    super.init(environment: environment, children: [content])
  }
}

/// The tool tip of the innermost view at `point` that has one.
internal func _helpText(_ node: _ViewNode, at point: CGPoint) -> String? {
  guard node.frame._contains(point) else { return nil }
  for c in node.children.reversed() {
    if let t = _helpText(c, at: point) { return t }
  }
  return (node as? _HelpNode)?.text
}


/// The anchors a scroll view takes from `defaultScrollAnchor`.
internal struct _ScrollAnchors: Equatable {
  var initial: UnitPoint? = nil, sizeChanges: UnitPoint? = nil, alignment: UnitPoint? = nil
}
struct _ScrollAnchorsKey: EnvironmentKey { static let defaultValue = _ScrollAnchors() }
extension EnvironmentValues {
  internal var _scrollAnchors: _ScrollAnchors {
    get { return self[_ScrollAnchorsKey.self] }
    set { self[_ScrollAnchorsKey.self] = newValue }
  }
}


// MARK: - text selection

public struct _TextSelectionModifier: ViewModifier {
  let enabled: Bool
  public static func _makeView(modifier: _GraphValue<Self>, inputs: _ViewInputs,
                               body: @escaping (_Graph, _ViewInputs) -> _ViewOutputs) -> _ViewOutputs {
    let content = body(_Graph(), inputs).node
    guard modifier.value.enabled else { return _ViewOutputs(content) }
    let node = _ControlNode(environment: inputs.environment, children: [content])
    let host = _WeakView(inputs.base.context.hostView)
    func textNode(at p: CGPoint, in n: _ViewNode) -> _TextNode? {
      guard n.frame._contains(p) else { return nil }
      if let t = n as? _TextNode { return t }
      for c in n.children.reversed() { if let t = textNode(at: p, in: c) { return t } }
      return nil
    }
    node.onDrag = { [unowned node] start, p, ended in
      guard let t = textNode(at: start, in: node) else { return }
      _TextSelection.node = t
      _TextSelection.anchor = t.index(at: start)
      _TextSelection.focus = t.index(at: p)
      host.requestRepaint()
    }
    node.onTap = { _ in
      if _TextSelection.node != nil {
        _TextSelection.clear()
        host.requestRepaint()
      }
    }
    return _ViewOutputs(node)
  }
  public func body(content: Content) -> Never { fatalError("no body") }
  public typealias Body = Never
}

/// A hosting view held weakly, to repaint when what it draws changed.
internal final class _WeakView {
  weak var view: NSView?
  init(_ v: NSView?) { view = v }
  func requestRepaint() {
    MainActor.assumeIsolated {
      if let h = view as? _HostingViewBase { h._bn_requestRepaint() } else { view?.needsDisplay = true }
    }
  }
}

/// The selected text, if any: one text view's characters between where a
/// drag began and where it is.
internal enum _TextSelection {
  nonisolated(unsafe) static weak var node: _TextNode?
  nonisolated(unsafe) static var anchor = 0, focus = 0
  static var range: Range<Int>? {
    guard node != nil, anchor != focus else { return nil }
    return min(anchor, focus)..<max(anchor, focus)
  }
  static var text: String? {
    guard let n = node, let r = range else { return nil }
    let chars = Array(n.string)
    return String(chars[max(0, r.lowerBound)..<min(chars.count, r.upperBound)])
  }
  static func clear() { node = nil; anchor = 0; focus = 0 }
}
