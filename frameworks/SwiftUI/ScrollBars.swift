// The scroll bars of ScrollView, List and Form: AppKit's own scrollers, which
// the hosting view holds.

import AppKit
import CoreGraphics

/// What the modifiers say of the scroll views inside.
internal struct _ScrollIndicators: Equatable {
  var vertical = ScrollIndicatorVisibility.automatic, horizontal = ScrollIndicatorVisibility.automatic
  var margins = EdgeInsets()
  var flashOnAppear = true
  var flashes = 0
  /// For what is inside a scroll view that scrolls along `axes`.
  func nested(in axes: Axis.Set) -> _ScrollIndicators {
    var n = self
    if axes.contains(.vertical) { n.vertical = .automatic }
    if axes.contains(.horizontal) { n.horizontal = .automatic }
    n.margins = EdgeInsets()
    return n
  }
}
struct _ScrollIndicatorsKey: EnvironmentKey { static let defaultValue = _ScrollIndicators() }
extension EnvironmentValues {
  internal var _scrollIndicators: _ScrollIndicators {
    get { return self[_ScrollIndicatorsKey.self] }
    set { self[_ScrollIndicatorsKey.self] = newValue }
  }
}

struct _FlashModifier<V: Equatable>: ViewModifier {
  let value: V
  @State private var flashes = 0
  func body(content: Content) -> some View {
    content.transformEnvironment(\._scrollIndicators) { $0.flashes += flashes }
      .onChange(of: value) { _, _ in flashes += 1 }
  }
}
extension View {
  public func scrollIndicators(_ visibility: ScrollIndicatorVisibility, axes: Axis.Set = [.vertical, .horizontal]) -> some View {
    return transformEnvironment(\._scrollIndicators) {
      if axes.contains(.vertical) { $0.vertical = visibility }
      if axes.contains(.horizontal) { $0.horizontal = visibility }
    }
  }
  public func scrollIndicatorsFlash(onAppear: Bool) -> some View {
    return transformEnvironment(\._scrollIndicators) { $0.flashOnAppear = onAppear }
  }
  public func scrollIndicatorsFlash<V: Equatable>(trigger value: V) -> some View {
    return modifier(_FlashModifier(value: value))
  }
}

/// The scrollers of one scroll view, kept across rebuilds.
internal final class _ScrollBars: NSObject {
  let state: _ScrollState
  weak var context: _RenderContext?
  var vertical: NSScroller?, horizontal: NSScroller?
  var presented = false
  var flashes: Int? = nil

  init(state: _ScrollState, context: _RenderContext) {
    self.state = state
    self.context = context
    super.init()
    NotificationCenter.default.addObserver(self, selector: #selector(styleChanged(_:)),
                                           name: NSNotification.Name("NSPreferredScrollerStyleDidChangeNotification"), object: nil)
  }
  deinit { NotificationCenter.default.removeObserver(self) }

  @MainActor func scroller(_ axis: Axis) -> NSScroller {
    if let s = axis == .vertical ? vertical : horizontal { return s }
    let s = NSScroller(frame: axis == .vertical ? NSMakeRect(0, 0, 15, 100) : NSMakeRect(0, 0, 100, 15))
    s.target = self
    s.action = #selector(scrolled(_:))
    if axis == .vertical { vertical = s } else { horizontal = s }
    let fade = NSSelectorFromString("_bn_fadeWith:")
    _ = vertical?.perform(fade, with: horizontal)
    _ = horizontal?.perform(fade, with: vertical)
    return s
  }
  @MainActor func reveal() {
    for s in [vertical, horizontal] { _ = s?.perform(NSSelectorFromString("_bn_reveal")) }
  }
  /// The first time it is seen, and when the program asks.
  @MainActor func revealWhenNew(_ e: _ScrollIndicators) {
    guard let w = context?.hostView?.window, w.isVisible else { return }
    if !presented {
      presented = true
      if e.flashOnAppear { reveal() }
    } else if let last = flashes, last != e.flashes {
      reveal()
    }
    flashes = e.flashes
  }
  @MainActor func remove() {
    vertical?.removeFromSuperview()
    horizontal?.removeFromSuperview()
  }

  /// A scroller moved: the content goes where it says.
  @MainActor @objc func scrolled(_ s: NSScroller) {
    let along: Axis = s === vertical ? .vertical : .horizontal
    guard let (content, shown) = state.placed else { return }
    let page = along == .vertical ? _ScrollState.page(shown.height) : _ScrollState.page(shown.width)
    var to = state.offset
    var by: CGFloat = 0
    switch s.hitPart {
    case .decrementPage: by = -page
    case .incrementPage: by = page
    default:
      if along == .vertical { to.y = CGFloat(s.doubleValue) * (content.height - shown.height) }
      else { to.x = CGFloat(s.doubleValue) * (content.width - shown.width) }
    }
    if along == .vertical { to.y += by } else { to.x += by }
    state.offset = to
    state.clamp()
    context?.lastScrolled = state
    reveal()
    (context?.hostView as? _HostingViewBase)?._bn_scrolled()
  }
  @objc func styleChanged(_ n: NSNotification) {
    MainActor.assumeIsolated { (context?.hostView as? _HostingViewBase)?._bn_scrolled() }
  }
}
