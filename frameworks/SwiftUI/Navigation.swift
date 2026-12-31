// Navigation and the views made of other views: NavigationStack and
// NavigationView with NavigationLink, navigationDestination and
// NavigationPath; SecureField; Link; DisclosureGroup; Gauge; ShareLink;
// AsyncImage; ViewThatFits.
import CoreGraphics
import Dispatch
import Foundation

// MARK: - navigation

/// A stack of pushed values of any Hashable types.
public struct NavigationPath: Equatable, Hashable {
  internal var _items: [AnyHashable] = []
  public init() {}
  public init<S: Sequence>(_ elements: S) where S.Element: Hashable { _items = elements.map { AnyHashable($0) } }
  public var count: Int { return _items.count }
  public var isEmpty: Bool { return _items.isEmpty }
  public mutating func append<V: Hashable>(_ value: V) { _items.append(AnyHashable(value)) }
  public mutating func removeLast(_ k: Int = 1) { _items.removeLast(k) }
}

/// What a navigation stack shares with the links and destinations inside
/// it: its path, and a destination builder per pushed type.
internal final class _NavigationModel {
  var path: Binding<[AnyHashable]> = .constant([])
  var builders: [ObjectIdentifier: (AnyHashable) -> AnyView] = [:]
  func push(_ value: AnyHashable) { path.wrappedValue.append(value) }
  func pop() {
    guard let top = path.wrappedValue.last else { return }
    path.wrappedValue.removeLast()
    (top.base as? _ViewDestination)?.closed?()
  }
  func remove(_ id: UUID) { path.wrappedValue.removeAll { ($0.base as? _ViewDestination)?.id == id } }
  func register<D: Hashable>(_ type: D.Type, _ build: @escaping (D) -> AnyView) {
    builders[ObjectIdentifier(type)] = { v in (v.base as? D).map(build) ?? AnyView(EmptyView()) }
  }
  func destination(_ value: AnyHashable) -> AnyView {
    if let view = value.base as? _ViewDestination { return view.view }
    return builders[ObjectIdentifier(type(of: value.base))]?(value) ?? AnyView(EmptyView())
  }
}

/// A NavigationLink's own destination, pushed as a value.
internal struct _ViewDestination: Hashable {
  var id = UUID()
  let view: AnyView
  /// Tells the link that went back is behind it.
  var closed: (() -> Void)?
  static func == (a: _ViewDestination, b: _ViewDestination) -> Bool { return a.id == b.id }
  func hash(into h: inout Hasher) { h.combine(id) }
}

struct _NavigationModelKey: EnvironmentKey { static let defaultValue: _NavigationModel? = nil }
extension EnvironmentValues {
  internal var _navigationModel: _NavigationModel? {
    get { return self[_NavigationModelKey.self] }
    set { self[_NavigationModelKey.self] = newValue }
  }
}

/// A root view with values pushed on top of it: the top one shown with a
/// back button, the root kept (hidden) so its destinations stay registered.
public struct NavigationStack<Data, Root: View>: View {
  let external: Binding<[AnyHashable]>?
  let root: Root
  public init(@ViewBuilder root: () -> Root) where Data == NavigationPath {
    external = nil
    self.root = root()
  }
  public init(path: Binding<NavigationPath>, @ViewBuilder root: () -> Root) where Data == NavigationPath {
    external = Binding(get: { path.wrappedValue._items }, set: { path.wrappedValue._items = $0 })
    self.root = root()
  }
  public init(path: Binding<Data>, @ViewBuilder root: () -> Root)
  where Data: MutableCollection, Data: RandomAccessCollection, Data: RangeReplaceableCollection, Data.Element: Hashable {
    external = Binding(get: { path.wrappedValue.map { AnyHashable($0) } },
                       set: { items in path.wrappedValue = Data(items.compactMap { $0.base as? Data.Element }) })
    self.root = root()
  }
  public var body: some View { _NavigationStackBody(external: external, root: root) }
}

struct _NavigationStackBody<Root: View>: View {
  let external: Binding<[AnyHashable]>?
  let root: Root
  @State private var own: [AnyHashable] = []
  @State private var model = _NavigationModel()
  var body: some View {
    let path = external ?? $own
    model.path = path
    let top = path.wrappedValue.last
    return ZStack(alignment: .topLeading) {
      root
        .opacity(top == nil ? 1 : 0)
        .allowsHitTesting(top == nil)
      if let top {
        VStack(alignment: .leading, spacing: 0) {
          HStack {
            Button(action: { model.pop() }) { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
            Spacer()
          }.padding(6)
          _NavigationDestinationView(model: model, value: top)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackground))
      }
    }
    .environment(\._navigationModel, model)
  }
}

/// Looks up its destination when built: after the root (built first) has
/// registered the builders.
struct _NavigationDestinationView: View {
  let model: _NavigationModel
  let value: AnyHashable
  var body: some View { model.destination(value) }
}

/// macOS's older navigation container: a stack here.
public struct NavigationView<Content: View>: View {
  let content: Content
  public init(@ViewBuilder content: () -> Content) { self.content = content() }
  public var body: some View { NavigationStack { content } }
}

public struct NavigationLink<Label: View, Destination: View>: View {
  let label: Label
  let push: AnyHashable?
  /// Whether the destination is shown, when the program keeps that itself.
  var active: Binding<Bool>?
  @State private var id = UUID()
  @Environment(\._navigationModel) private var model
  public init(@ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {
    self.label = label()
    push = AnyHashable(_ViewDestination(view: AnyView(destination())))
  }
  public init(destination: Destination, @ViewBuilder label: () -> Label) {
    self.label = label()
    push = AnyHashable(_ViewDestination(view: AnyView(destination)))
  }
  public var body: some View {
    let follow = {
      if let a = active { a.wrappedValue = true } else if let p = push { model?.push(p) }
    }
    Button(action: follow) { label }.buttonStyle(.plain)
      .modifier(_LinkModifier(value: push?.base is _ViewDestination ? nil : push, follow: follow))
      .onChange(of: active?.wrappedValue ?? false, initial: true) { was, now in
        guard let a = active, was != now || now else { return }
        model?.remove(id)
        guard now, var shown = push?.base as? _ViewDestination else { return }
        shown.id = id
        shown.closed = { a.wrappedValue = false }
        model?.push(AnyHashable(shown))
      }
  }
}
extension NavigationLink {
  /// A link whose destination is shown while `isActive` is true.
  public init(destination: Destination, isActive: Binding<Bool>, @ViewBuilder label: () -> Label) {
    self.init(destination: destination, label: label)
    active = isActive
  }
  public init(isActive: Binding<Bool>, @ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {
    self.init(destination: destination(), isActive: isActive, label: label)
  }
  /// A link whose destination is shown while `selection` is `tag`.
  public init<V: Hashable>(destination: Destination, tag: V, selection: Binding<V?>, @ViewBuilder label: () -> Label) {
    self.init(destination: destination, isActive: Binding(get: { selection.wrappedValue == tag }, set: { on in
      if on { selection.wrappedValue = tag } else if selection.wrappedValue == tag { selection.wrappedValue = nil }
    }), label: label)
  }
  public init<V: Hashable>(tag: V, selection: Binding<V?>, @ViewBuilder destination: () -> Destination, @ViewBuilder label: () -> Label) {
    self.init(destination: destination(), tag: tag, selection: selection, label: label)
  }
}
extension NavigationLink where Label == Text {
  public init(_ titleKey: LocalizedStringKey, destination: Destination, isActive: Binding<Bool>) {
    self.init(destination: destination, isActive: isActive) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, destination: Destination, isActive: Binding<Bool>) {
    self.init(destination: destination, isActive: isActive) { Text(title) }
  }
  public init<V: Hashable>(_ titleKey: LocalizedStringKey, destination: Destination, tag: V, selection: Binding<V?>) {
    self.init(destination: destination, tag: tag, selection: selection) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol, V: Hashable>(_ title: S, destination: Destination, tag: V, selection: Binding<V?>) {
    self.init(destination: destination, tag: tag, selection: selection) { Text(title) }
  }
}
extension NavigationLink where Destination == Never {
  public init<P: Hashable>(value: P?, @ViewBuilder label: () -> Label) {
    self.label = label()
    push = value.map { AnyHashable($0) }
  }
}
extension NavigationLink where Label == Text, Destination == Never {
  public init<P: Hashable>(_ titleKey: LocalizedStringKey, value: P?) { self.init(value: value) { Text(titleKey) } }
  @_disfavoredOverload
  public init<S: StringProtocol, P: Hashable>(_ title: S, value: P?) { self.init(value: value) { Text(title) } }
}
extension NavigationLink where Label == Text {
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder destination: () -> Destination) {
    self.init(destination: destination) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder destination: () -> Destination) {
    self.init(destination: destination) { Text(title) }
  }
  public init(_ titleKey: LocalizedStringKey, destination: Destination) { self.init(destination: destination) { Text(titleKey) } }
}

struct _NavigationDestinationModifier<D: Hashable, Destination: View>: ViewModifier {
  let build: (D) -> Destination
  @Environment(\._navigationModel) private var model
  func body(content: Content) -> some View {
    let b = build
    model?.register(D.self) { AnyView(b($0)) }
    return content
  }
}

/// A destination shown over the view while `isPresented` is true.
struct _PresentedDestinationModifier<Destination: View>: ViewModifier {
  let isPresented: Binding<Bool>
  let destination: Destination
  func body(content: Content) -> some View {
    ZStack(alignment: .topLeading) {
      content.opacity(isPresented.wrappedValue ? 0 : 1).allowsHitTesting(!isPresented.wrappedValue)
      if isPresented.wrappedValue {
        VStack(alignment: .leading, spacing: 0) {
          HStack {
            Button(action: { isPresented.wrappedValue = false }) { Image(systemName: "chevron.left") }.buttonStyle(.borderless)
            Spacer()
          }.padding(6)
          destination.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .windowBackground))
      }
    }
  }
}

extension View {
  public func navigationDestination<D: Hashable, C: View>(for data: D.Type, @ViewBuilder destination: @escaping (D) -> C) -> some View {
    return modifier(_NavigationDestinationModifier(build: destination))
  }
  public func navigationDestination<V: View>(isPresented: Binding<Bool>, @ViewBuilder destination: () -> V) -> some View {
    return modifier(_PresentedDestinationModifier(isPresented: isPresented, destination: destination()))
  }
  public func navigationDestination<D: Hashable, C: View>(item: Binding<D?>, @ViewBuilder destination: @escaping (D) -> C) -> some View {
    let shown = Binding<Bool>(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } })
    return modifier(_PresentedDestinationModifier(isPresented: shown,
                                                  destination: Group { if let v = item.wrappedValue { destination(v) } }))
  }
  public func navigationBarBackButtonHidden(_ hidesBackButton: Bool = true) -> some View { return self }
}

// MARK: - SecureField

/// A text field showing a bullet for each character.
public struct SecureField<Label: View>: View {
  let text: Binding<String>
  let label: Label
  let prompt: String
  var commit: (() -> Void)?
  public typealias Body = Never
  public var body: Never { return fatalError("SecureField has no body") }
  nonisolated public static func _makeView(view: _GraphValue<SecureField>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    var field = TextField(source: .text(v.text), label: v.label, prompt: v.prompt)
    field.commit = v.commit
    field.secure = true
    return _makeTextField(field, inputs)
  }
}
extension SecureField where Label == Text {
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>) {
    self.text = text
    label = Text(titleKey)
    prompt = Text(titleKey)._string
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>) {
    self.text = text
    label = Text(title)
    prompt = String(title)
  }
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, prompt: Text?) {
    self.text = text
    label = Text(titleKey)
    self.prompt = prompt?._string ?? Text(titleKey)._string
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>, prompt: Text?) {
    self.text = text
    label = Text(title)
    self.prompt = prompt?._string ?? String(title)
  }
}
extension SecureField where Label == Text {
  public init(_ titleKey: LocalizedStringKey, text: Binding<String>, onCommit: @escaping () -> Void) {
    self.init(titleKey, text: text)
    commit = onCommit
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, text: Binding<String>, onCommit: @escaping () -> Void) {
    self.init(title, text: text)
    commit = onCommit
  }
}
extension SecureField {
  public init(text: Binding<String>, prompt: Text? = nil, @ViewBuilder label: () -> Label) {
    self.text = text
    self.label = label()
    self.prompt = prompt?._string ?? (self.label as? Text)?._string ?? ""
  }
}

// MARK: - Link

/// A link-styled button that opens a URL.
public struct Link<Label: View>: View {
  let destination: URL
  let label: Label
  @Environment(\.openURL) private var openURL
  public init(destination: URL, @ViewBuilder label: () -> Label) {
    self.destination = destination
    self.label = label()
  }
  public var body: some View {
    Button(action: { openURL(destination) }) { label }.buttonStyle(.link)
  }
}
extension Link where Label == Text {
  public init(_ titleKey: LocalizedStringKey, destination: URL) { self.init(destination: destination) { Text(titleKey) } }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, destination: URL) { self.init(destination: destination) { Text(title) } }
}

// MARK: - DisclosureGroup

/// A label with a chevron that shows or hides its content.
public struct DisclosureGroup<Label: View, Content: View>: View {
  let label: Label
  let content: () -> Content
  let external: Binding<Bool>?
  @State private var own = false
  public init(@ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {
    self.label = label()
    self.content = content
    external = nil
  }
  public init(isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {
    self.label = label()
    self.content = content
    external = isExpanded
  }
  public var body: some View {
    let expanded = external ?? $own
    let content = self.content
    return _Styled(configuration: DisclosureGroupStyleConfiguration(label: .init(make: _part(label)),
                                                                     content: .init(make: { _makeNode(content(), inputs: $0) }),
                                                                     isExpanded: expanded),
                   usual: VStack(alignment: .leading, spacing: 4) {
      Button(action: { expanded.wrappedValue.toggle() }) {
        HStack(spacing: 4) {
          Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right").font(.caption)
          label
        }
      }.buttonStyle(.plain)
      if expanded.wrappedValue { content().padding(.leading, 16) }
    })
  }
}
extension DisclosureGroup where Label == Text {
  public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
    self.init(content: content) { Text(titleKey) }
  }
  public init(_ titleKey: LocalizedStringKey, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
    self.init(isExpanded: isExpanded, content: content) { Text(titleKey) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, @ViewBuilder content: @escaping () -> Content) {
    self.init(content: content) { Text(title) }
  }
  @_disfavoredOverload
  public init<S: StringProtocol>(_ title: S, isExpanded: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) {
    self.init(isExpanded: isExpanded, content: content) { Text(title) }
  }
}

// MARK: - Gauge

public protocol GaugeStyle {}
public struct DefaultGaugeStyle: GaugeStyle { public init() {} }
public struct LinearCapacityGaugeStyle: GaugeStyle { public init() {} }
public struct AccessoryLinearGaugeStyle: GaugeStyle { public init() {} }
public struct AccessoryLinearCapacityGaugeStyle: GaugeStyle { public init() {} }
public struct AccessoryCircularGaugeStyle: GaugeStyle { public init() {} }
public struct AccessoryCircularCapacityGaugeStyle: GaugeStyle { public init() {} }
extension GaugeStyle where Self == DefaultGaugeStyle { public static var automatic: DefaultGaugeStyle { .init() } }
extension GaugeStyle where Self == LinearCapacityGaugeStyle { public static var linearCapacity: LinearCapacityGaugeStyle { .init() } }
extension GaugeStyle where Self == AccessoryLinearGaugeStyle { public static var accessoryLinear: AccessoryLinearGaugeStyle { .init() } }
extension GaugeStyle where Self == AccessoryLinearCapacityGaugeStyle {
  public static var accessoryLinearCapacity: AccessoryLinearCapacityGaugeStyle { .init() }
}
extension GaugeStyle where Self == AccessoryCircularGaugeStyle { public static var accessoryCircular: AccessoryCircularGaugeStyle { .init() } }
extension GaugeStyle where Self == AccessoryCircularCapacityGaugeStyle {
  public static var accessoryCircularCapacity: AccessoryCircularCapacityGaugeStyle { .init() }
}
extension View {
  public func gaugeStyle<S: GaugeStyle>(_ style: S) -> some View { return self }
}

/// A value within a range, as a bar with its labels.
public struct Gauge<Label: View, CurrentValueLabel: View, BoundsLabel: View, MarkedValueLabels: View>: View {
  let fraction: Double
  let label: Label
  let current: CurrentValueLabel
  let minimum: BoundsLabel
  let maximum: BoundsLabel
  public var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        label
        Spacer(minLength: 0)
        current
      }
      HStack(spacing: 4) {
        minimum
        ProgressView(value: fraction)
        maximum
      }
    }
  }
}
extension Gauge {
  public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1, @ViewBuilder label: () -> Label)
  where CurrentValueLabel == EmptyView, BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
    fraction = Gauge._fraction(value, bounds)
    self.label = label()
    current = EmptyView()
    minimum = EmptyView()
    maximum = EmptyView()
  }
}
extension Gauge {
  public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1, @ViewBuilder label: () -> Label,
                                      @ViewBuilder currentValueLabel: () -> CurrentValueLabel)
  where BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
    fraction = Gauge._fraction(value, bounds)
    self.label = label()
    current = currentValueLabel()
    minimum = EmptyView()
    maximum = EmptyView()
  }
}
extension Gauge {
  public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1, @ViewBuilder label: () -> Label,
                                      @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
                                      @ViewBuilder minimumValueLabel: () -> BoundsLabel,
                                      @ViewBuilder maximumValueLabel: () -> BoundsLabel)
  where MarkedValueLabels == EmptyView {
    fraction = Gauge._fraction(value, bounds)
    self.label = label()
    current = currentValueLabel()
    minimum = minimumValueLabel()
    maximum = maximumValueLabel()
  }
}
extension Gauge {
  static func _fraction<V: BinaryFloatingPoint>(_ v: V, _ r: ClosedRange<V>) -> Double {
    let span = Double(r.upperBound - r.lowerBound)
    guard span > 0 else { return 0 }
    return Swift.min(1, Swift.max(0, Double(v - r.lowerBound) / span))
  }
}

// MARK: - ShareLink

/// A share button; with no share sheet here, it copies the item to the
/// pasteboard.
public struct ShareLink<Label: View>: View {
  let item: String
  let label: Label
  public var body: some View {
    Button(action: { _TextFieldNode.copyToPasteboard(item) }) { label }
  }
}
extension ShareLink where Label == SwiftUI.Label<Text, Image> {
  public init(item: String, subject: Text? = nil, message: Text? = nil) {
    self.item = item
    label = SwiftUI.Label("Share", systemImage: "square.and.arrow.up")
  }
  public init(item: URL, subject: Text? = nil, message: Text? = nil) {
    self.init(item: item.absoluteString, subject: subject, message: message)
  }
}
extension ShareLink {
  public init(item: String, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) {
    self.item = item
    self.label = label()
  }
  public init(item: URL, subject: Text? = nil, message: Text? = nil, @ViewBuilder label: () -> Label) {
    self.item = item.absoluteString
    self.label = label()
  }
}
extension ShareLink where Label == Text {
  public init(_ titleKey: LocalizedStringKey, item: String, subject: Text? = nil, message: Text? = nil) {
    self.item = item
    label = Text(titleKey)
  }
  public init(_ titleKey: LocalizedStringKey, item: URL, subject: Text? = nil, message: Text? = nil) {
    self.item = item.absoluteString
    label = Text(titleKey)
  }
}

// MARK: - AsyncImage

public enum AsyncImagePhase {
  case empty
  case success(Image)
  case failure(Error)
  public var image: Image? { if case .success(let i) = self { return i }; return nil }
  public var error: Error? { if case .failure(let e) = self { return e }; return nil }
}

/// An image loaded from a URL: a placeholder (or the phase) until it comes.
public struct AsyncImage<Content: View>: View {
  let url: URL?
  let scale: CGFloat
  let content: (AsyncImagePhase) -> Content
  @State private var phase: AsyncImagePhase = .empty
  @State private var loaded: URL? = nil
  public init(url: URL?, scale: CGFloat = 1) where Content == _AsyncImageDefault {
    self.url = url
    self.scale = scale
    content = { _AsyncImageDefault(image: $0.image) }
  }
  public init<I: View, P: View>(url: URL?, scale: CGFloat = 1, @ViewBuilder content: @escaping (Image) -> I,
                                @ViewBuilder placeholder: @escaping () -> P) where Content == _ConditionalContent<I, P> {
    self.url = url
    self.scale = scale
    self.content = { phase in
      if let image = phase.image { return ViewBuilder.buildEither(first: content(image)) }
      return ViewBuilder.buildEither(second: placeholder())
    }
  }
  public init(url: URL?, scale: CGFloat = 1, transaction: Transaction = Transaction(),
              @ViewBuilder content: @escaping (AsyncImagePhase) -> Content) {
    self.url = url
    self.scale = scale
    self.content = content
  }
  public var body: some View {
    content(loaded == url ? phase : .empty)
      .onAppear { load() }
      .onChange(of: url) { _, _ in load() }
  }
  private func load() {
    guard let url, loaded != url else { return }
    let target = url
    let setPhase = $phase, setLoaded = $loaded
    URLSession.shared.dataTask(with: target) { data, _, error in
      let result: AsyncImagePhase
      if let data, let image = NSImage(data: data) { result = .success(Image(nsImage: image)) }
      else { result = .failure(error ?? URLError(.cannotDecodeContentData)) }
      DispatchQueue.main.async {
        setPhase.wrappedValue = result
        setLoaded.wrappedValue = target
      }
    }.resume()
  }
}
/// AsyncImage's default content: the image, or a grey placeholder.
public struct _AsyncImageDefault: View {
  let image: Image?
  public var body: some View {
    if let image { image } else { Color.gray.opacity(0.2) }
  }
}

// MARK: - ViewThatFits

/// The first of its views whose ideal size fits the space offered (along
/// the given axes), or the last.
@frozen
public struct ViewThatFits<Content: View>: View {
  @usableFromInline internal var _tree: _VariadicView.Tree<_SizeFittingRoot, Content>
  @inlinable public init(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> Content) {
    _tree = .init(_SizeFittingRoot(axes: axes)) { content() }
  }
  public typealias Body = Never
  public var body: Never { return fatalError("ViewThatFits has no body") }
  nonisolated public static func _makeView(view: _GraphValue<ViewThatFits>, inputs: _ViewInputs) -> _ViewOutputs {
    return _VariadicView.Tree<_SizeFittingRoot, Content>._makeView(view: view[\._tree], inputs: inputs)
  }
}
/// Shows the first of its children that fits. (Programs make this
/// themselves: ViewThatFits is inlined into them.)
@frozen
public struct _SizeFittingRoot: _StackRoot, _VariadicView_UnaryViewRoot {
  @usableFromInline internal var axes: Axis.Set
  @inlinable internal init(axes: Axis.Set) { self.axes = axes }
  internal func makeNode(_ children: [_ViewNode], environment: EnvironmentValues) -> _ViewNode {
    return _CustomLayoutNode(layout: _ViewThatFitsLayout(axes: axes), environment: environment, children: children)
  }
}

struct _ViewThatFitsLayout: Layout {
  let axes: Axis.Set
  func chosen(_ proposal: ProposedViewSize, _ subviews: Subviews) -> Int? {
    guard !subviews.isEmpty else { return nil }
    for (i, s) in subviews.enumerated() {
      let ideal = s.sizeThatFits(.unspecified)
      let fitsW = !axes.contains(.horizontal) || proposal.width.map { ideal.width <= $0 + 0.5 } ?? true
      let fitsH = !axes.contains(.vertical) || proposal.height.map { ideal.height <= $0 + 0.5 } ?? true
      if fitsW && fitsH { return i }
    }
    return subviews.count - 1
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let i = chosen(proposal, subviews) else { return .zero }
    return subviews[i].sizeThatFits(proposal)
  }
  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let pick = chosen(proposal, subviews)
    for (i, s) in subviews.enumerated() {
      if i == pick {
        s.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size))
      } else {
        // the others: nowhere to be seen
        s.place(at: CGPoint(x: -1_000_000, y: -1_000_000), anchor: .topLeading, proposal: .zero)
      }
    }
  }
}
