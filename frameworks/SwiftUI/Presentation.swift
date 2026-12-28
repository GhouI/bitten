// Presentations: alerts, confirmation dialogs, sheets, popovers, inspectors
// and file importers.

import CoreGraphics
import Dispatch
import UniformTypeIdentifiers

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
