// Scrolling and safe area modifiers. Those that only carry hints for platforms
// with more chrome keep the content as it is.

import CoreGraphics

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
  public func scrollBounceBehavior(_ behavior: ScrollBounceBehavior, axes: Axis.Set = [.vertical]) -> some View { return self }
  public func scrollClipDisabled(_ disabled: Bool = true) -> some View { return self }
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
    let bars = placement.id == ContentMarginPlacement.scrollIndicators.id
    let l = length ?? 16
    return padding(edges, bars ? 0 : length).transformEnvironment(\._scrollIndicators) {
      guard bars else { return }
      if edges.contains(.top) { $0.margins.top = l }
      if edges.contains(.bottom) { $0.margins.bottom = l }
      if edges.contains(.leading) { $0.margins.leading = l }
      if edges.contains(.trailing) { $0.margins.trailing = l }
    }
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

/// `edgesIgnoringSafeArea(_:)`. (Content here is never kept to a safe area.)
@frozen
public struct _SafeAreaIgnoringLayout: _NodeModifier {
  public var edges: Edge.Set
  @inlinable public init(edges: Edge.Set = .all) { self.edges = edges }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode { return content }
}
extension View {
  @inlinable public func edgesIgnoringSafeArea(_ edges: Edge.Set) -> some View { return modifier(_SafeAreaIgnoringLayout(edges: edges)) }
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
