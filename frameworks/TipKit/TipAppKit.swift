// Tips in an AppKit window: a view of their own, and a popover.
import AppKit
import CoreGraphics
import SwiftUI

/// What a program sets on either.
struct TipAppearance {
  var backgroundColor: NSColor?, backgroundStyle: any ShapeStyle = Color(nsColor: .controlBackground), cornerRadius: CGFloat = 10
  var imageSize: CGSize = CGSize(width: 28, height: 28), imageStyle: (any ShapeStyle)?, viewStyle: any TipViewStyle = MiniTipViewStyle()
  func applied(to view: some View) -> AnyView {
    let background: any ShapeStyle = backgroundColor.map { Color(nsColor: $0) } ?? backgroundStyle
    var result = AnyView(view.tipCornerRadius(cornerRadius).tipImageSize(imageSize).transformEnvironment(\.tipStyle) { $0 = viewStyle }
      .transformEnvironment(\.tipLook) { $0.background = Self.erased(background) })
    if let imageStyle { result = AnyView(result.transformEnvironment(\.tipLook) { $0.imageStyle = Self.erased(imageStyle) }) }
    return result
  }
  private static func erased(_ style: some ShapeStyle) -> AnyShapeStyle { return AnyShapeStyle(style) }
}

@MainActor @preconcurrency public final class TipNSView: NSView {
  private let shown: AnyView, host: NSHostingView<AnyView>
  private var look = TipAppearance() { didSet { host.rootView = look.applied(to: shown) } }
  public init(_ tip: any Tip, arrowEdge: Edge? = nil, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) {
    shown = AnyView(TipView(tip, arrowEdge: arrowEdge, action: actionHandler))
    host = NSHostingView(rootView: shown)
    super.init(frame: NSRect(origin: NSZeroPoint, size: host.fittingSize))
    host.rootView = look.applied(to: shown)
    host.translatesAutoresizingMaskIntoConstraints = false
    addSubview(host)
    NSLayoutConstraint.activate([
      host.leadingAnchor.constraintEqual(to: leadingAnchor), host.trailingAnchor.constraintEqual(to: trailingAnchor),
      host.topAnchor.constraintEqual(to: topAnchor), host.bottomAnchor.constraintEqual(to: bottomAnchor),
    ])
  }
  required init?(coder: NSCoder) { return nil }
  public override var intrinsicContentSize: NSSize { return host.intrinsicContentSize }
  public var backgroundColor: NSColor? { get { return look.backgroundColor } set { look.backgroundColor = newValue } }
  public var backgroundStyle: any ShapeStyle { get { return look.backgroundStyle } set { look.backgroundStyle = newValue } }
  public var cornerRadius: CGFloat { get { return look.cornerRadius } set { look.cornerRadius = newValue } }
  public var imageSize: CGSize { get { return look.imageSize } set { look.imageSize = newValue } }
  public var imageStyle: (any ShapeStyle)? { get { return look.imageStyle } set { look.imageStyle = newValue } }
  public var viewStyle: any TipViewStyle { get { return look.viewStyle } set { look.viewStyle = newValue } }
}

@MainActor @preconcurrency public final class TipNSPopover: NSPopover {
  private var look = TipAppearance() { didSet { show() } }
  private var card = AnyView(EmptyView())
  public init(_ tip: any Tip, delegate: (any NSPopoverDelegate)? = nil, actionHandler: @escaping (Tips.Action) -> Void = { _ in }) {
    super.init()
    self.delegate = delegate
    card = AnyView(TipCard(configuration: TipViewStyleConfiguration(tip: tip, perform: actionHandler, close: { [weak self] in
      self?.close()
      tip.invalidate(reason: .tipClosed)
    }, arrowEdge: nil)).frame(width: 300))
    show()
  }
  required init?(coder: NSCoder) { return nil }
  private func show() { contentViewController = NSHostingController(rootView: look.applied(to: card)) }
  public var backgroundColor: NSColor? { get { return look.backgroundColor } set { look.backgroundColor = newValue } }
  public var backgroundStyle: any ShapeStyle { get { return look.backgroundStyle } set { look.backgroundStyle = newValue } }
  public var cornerRadius: CGFloat { get { return look.cornerRadius } set { look.cornerRadius = newValue } }
  public var imageSize: CGSize { get { return look.imageSize } set { look.imageSize = newValue } }
  public var imageStyle: (any ShapeStyle)? { get { return look.imageStyle } set { look.imageStyle = newValue } }
  public var viewStyle: any TipViewStyle { get { return look.viewStyle } set { look.viewStyle = newValue } }
}
