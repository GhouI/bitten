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
  func pop() { if !path.wrappedValue.isEmpty { path.wrappedValue.removeLast() } }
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
  let id = UUID()
  let view: AnyView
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
    Button(action: { if let p = push { model?.push(p) } }) { label }.buttonStyle(.plain)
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
  public typealias Body = Never
  public var body: Never { return fatalError("SecureField has no body") }
  nonisolated public static func _makeView(view: _GraphValue<SecureField>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let state = inputs.base.context.store(inputs.base.path + "#field") { _TextFieldState() }
    let node = _TextFieldNode(text: v.text, prompt: v.prompt, font: inputs.environment.font ?? .body,
                              focus: inputs.environment._focus, state: state, environment: inputs.environment)
    node.secure = true
    node.onSubmit = inputs.environment._onSubmit
    return _ViewOutputs(node)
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
extension SecureField {
  public init(text: Binding<String>, prompt: Text? = nil, @ViewBuilder label: () -> Label) {
    self.text = text
    self.label = label()
    self.prompt = prompt?._string ?? ""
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
    return VStack(alignment: .leading, spacing: 4) {
      Button(action: { expanded.wrappedValue.toggle() }) {
        HStack(spacing: 4) {
          Image(systemName: expanded.wrappedValue ? "chevron.down" : "chevron.right").font(.caption)
          label
        }
      }.buttonStyle(.plain)
      if expanded.wrappedValue { content().padding(.leading, 16) }
    }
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
extension Gauge where CurrentValueLabel == EmptyView, BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
  public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1, @ViewBuilder label: () -> Label) {
    fraction = Gauge._fraction(value, bounds)
    self.label = label()
    current = EmptyView()
    minimum = EmptyView()
    maximum = EmptyView()
  }
}
extension Gauge where BoundsLabel == EmptyView, MarkedValueLabels == EmptyView {
  public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1, @ViewBuilder label: () -> Label,
                                      @ViewBuilder currentValueLabel: () -> CurrentValueLabel) {
    fraction = Gauge._fraction(value, bounds)
    self.label = label()
    current = currentValueLabel()
    minimum = EmptyView()
    maximum = EmptyView()
  }
}
extension Gauge where MarkedValueLabels == EmptyView {
  public init<V: BinaryFloatingPoint>(value: V, in bounds: ClosedRange<V> = 0...1, @ViewBuilder label: () -> Label,
                                      @ViewBuilder currentValueLabel: () -> CurrentValueLabel,
                                      @ViewBuilder minimumValueLabel: () -> BoundsLabel,
                                      @ViewBuilder maximumValueLabel: () -> BoundsLabel) {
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
public struct ViewThatFits<Content: View>: View {
  let axes: Axis.Set
  let content: Content
  public init(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> Content) {
    self.axes = axes
    self.content = content()
  }
  public var body: some View { _ViewThatFitsLayout(axes: axes) { content } }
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

// MARK: - navigation split view

public struct NavigationSplitView<Sidebar: View, Content: View, Detail: View>: View {
  let sidebar: Sidebar, content: Content, detail: Detail
  public typealias Body = Never
  public var body: Never { return fatalError("NavigationSplitView has no body") }
  nonisolated public static func _makeView(view: _GraphValue<NavigationSplitView>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    let side = _FrameNode(minW: 180, idealW: 220, maxW: 220, minH: nil, idealH: nil, maxH: .infinity, alignment: .topLeading,
                          environment: inputs.environment, children: [_makeNode(v.sidebar, inputs: inputs.named("sidebar"))])
    var children: [_ViewNode] = [side, _DividerNode(environment: inputs.environment)]
    if Content.self != EmptyView.self { children.append(_makeNode(v.content, inputs: inputs.named("content"))) }
    let detail = _FrameNode(minW: nil, idealW: nil, maxW: .infinity, minH: nil, idealH: nil, maxH: .infinity,
                            alignment: .center, environment: inputs.environment,
                            children: [_makeNode(v.detail, inputs: inputs.named("detail"))])
    children.append(detail)
    return _ViewOutputs(_StackNode(axis: .horizontal, alignment: .center, spacing: 0, environment: inputs.environment,
                                   children: children))
  }
}
extension NavigationSplitView {
  public init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder detail: () -> Detail) where Content == EmptyView {
    self.sidebar = sidebar()
    content = EmptyView()
    self.detail = detail()
  }
  public init(@ViewBuilder sidebar: () -> Sidebar, @ViewBuilder content: () -> Content, @ViewBuilder detail: () -> Detail) {
    self.sidebar = sidebar()
    self.content = content()
    self.detail = detail()
  }
}
extension View {
  public func navigationTitle(_ titleKey: LocalizedStringKey) -> some View { return self }
  public func navigationTitle<S: StringProtocol>(_ title: S) -> some View { return self }
  public func navigationTitle(_ title: Text) -> some View { return self }
  public func navigationSubtitle(_ subtitleKey: LocalizedStringKey) -> some View { return self }
  public func navigationSubtitle<S: StringProtocol>(_ subtitle: S) -> some View { return self }
  public func navigationSplitViewColumnWidth(_ width: CGFloat) -> some View { return self }
  public func navigationSplitViewColumnWidth(min: CGFloat? = nil, ideal: CGFloat, max: CGFloat? = nil) -> some View { return self }
}
