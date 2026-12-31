// A tip in a SwiftUI view: in its place among others, or in a popover.
import Combine
import CoreGraphics
import SwiftUI

/// Draws its view again whenever something about tips changes.
final class TipWatch: ObservableObject {
  private var observer: Int?
  init() {
    observer = Store.shared.observe { [weak self] in DispatchQueue.main.async { self?.objectWillChange.send() } }
  }
  deinit { if let observer { Store.shared.forget(observer) } }
}

public struct TipViewStyleConfiguration {
  public let tip: any Tip
  let perform: (Tips.Action) -> Void
  let close: () -> Void
  let arrowEdge: Edge?
  public var title: Text? { return tip.title }
  public var message: Text? { return tip.message }
  public var image: Image? { return tip.image }
  /// The tip's actions; calling a handler also tells whoever shows the tip.
  public var actions: [Tips.Action] {
    nonisolated(unsafe) let perform = perform
    return tip.actions.enumerated().map { index, action in
      let numbered = action.with(index: action.index ?? index)
      return Tips.Action(id: numbered.id, index: numbered.index, handler: {
        numbered.handler()
        perform(numbered)
      }, label: numbered.label)
    }
  }
}

@MainActor @preconcurrency public protocol TipViewStyle {
  associatedtype Body: View
  typealias Configuration = TipViewStyleConfiguration
  @ViewBuilder @MainActor @preconcurrency func makeBody(configuration: Configuration) -> Body
}

struct TipLook {
  var background: AnyShapeStyle?, cornerRadius: CGFloat = 10, antialiased = true, imageSize: CGSize?, imageStyle: AnyShapeStyle?
}
private struct TipLookKey: EnvironmentKey { static var defaultValue: TipLook { return TipLook() } }
private struct TipStyleKey: EnvironmentKey { static var defaultValue: (any TipViewStyle)? { return nil } }
extension EnvironmentValues {
  var tipLook: TipLook {
    get { return self[TipLookKey.self] }
    set { self[TipLookKey.self] = newValue }
  }
  var tipStyle: (any TipViewStyle)? {
    get { return self[TipStyleKey.self] }
    set { self[TipStyleKey.self] = newValue }
  }
}

/// The picture, the title and message beside it, and the actions below.
@MainActor @preconcurrency public struct MiniTipViewStyle: TipViewStyle {
  nonisolated public init() {}
  public func makeBody(configuration: Configuration) -> some View { return MiniTip(configuration: configuration) }
}
extension TipViewStyle where Self == MiniTipViewStyle {
  nonisolated public static var miniTip: MiniTipViewStyle { return MiniTipViewStyle() }
}
struct MiniTip: View {
  let configuration: TipViewStyleConfiguration
  @Environment(\.tipLook) private var look
  var body: some View {
    let actions = configuration.actions
    HStack(alignment: .top, spacing: 10) {
      if let image = configuration.image {
        image.resizable().aspectRatio(contentMode: .fit)
          .frame(width: look.imageSize?.width ?? 28, height: look.imageSize?.height ?? 28)
          .foregroundStyle(look.imageStyle ?? AnyShapeStyle(.tint))
      }
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .top) {
          configuration.title?.font(.headline)
          Spacer(minLength: 8)
          Button(action: configuration.close) { Image(systemName: "xmark").foregroundStyle(.secondary) }
            .buttonStyle(.plain).accessibilityLabel(Text("Close"))
        }
        configuration.message?.font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        ForEach(actions) { action in
          Divider()
          Button(action: action.handler) { action.label() }.buttonStyle(.link)
        }
      }
    }
    .padding(12)
  }
}

/// The tip as its style makes it, counted as displayed while it is on the screen.
struct TipCard: View {
  let configuration: TipViewStyleConfiguration
  @Environment(\.tipStyle) private var style
  var body: some View {
    let tip = configuration.tip
    let style: any TipViewStyle = style ?? MiniTipViewStyle()
    made(style)
      .onAppear { Store.shared.appeared(tip) }
      .onDisappear { Store.shared.disappeared(tip) }
  }
  private func made(_ style: some TipViewStyle) -> AnyView { return AnyView(style.makeBody(configuration: configuration)) }
}

/// Points from the card to what the tip is about.
struct TipArrow: Shape {
  let edge: Edge
  func path(in rect: CGRect) -> Path {
    var path = Path()
    switch edge {
    case .top:
      path.move(to: CGPoint(x: rect.minX, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.midX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    case .bottom:
      path.move(to: CGPoint(x: rect.minX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
    case .leading:
      path.move(to: CGPoint(x: rect.maxX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.minX, y: rect.midY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    case .trailing:
      path.move(to: CGPoint(x: rect.minX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)); path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
    }
    path.closeSubpath()
    return path
  }
}

/// A tip among a view's others, while it is available.
@MainActor @preconcurrency public struct TipView<Content: Tip>: View {
  let tip: Content?, isPresented: Binding<Bool>?, arrowEdge: Edge?, action: (Tips.Action) -> Void
  @StateObject private var watch = TipWatch()
  @Environment(\.tipLook) private var look

  init(tip: Content?, isPresented: Binding<Bool>?, arrowEdge: Edge?, action: @escaping (Tips.Action) -> Void) {
    (self.tip, self.isPresented, self.arrowEdge, self.action) = (tip, isPresented, arrowEdge, action)
  }
  public init(_ tip: Content, arrowEdge: Edge? = nil, action: @escaping (Tips.Action) -> Void = { _ in }) {
    self.init(tip: tip, isPresented: nil, arrowEdge: arrowEdge, action: action)
  }
  public var body: some View {
    if let tip, tip.shouldDisplay, isPresented?.wrappedValue ?? true {
      let fill = look.background ?? AnyShapeStyle(Color(nsColor: .controlBackground))
      let card = TipCard(configuration: TipViewStyleConfiguration(tip: tip, perform: action, close: {
        isPresented?.wrappedValue = false
        tip.invalidate(reason: .tipClosed)
      }, arrowEdge: arrowEdge))
        .background(RoundedRectangle(cornerRadius: look.cornerRadius).fill(fill, style: FillStyle(antialiased: look.antialiased)))
      switch arrowEdge {
      case .top: VStack(spacing: 0) { arrow(.top, fill); card }
      case .bottom: VStack(spacing: 0) { card; arrow(.bottom, fill) }
      case .leading: HStack(spacing: 0) { arrow(.leading, fill); card }
      case .trailing: HStack(spacing: 0) { card; arrow(.trailing, fill) }
      case nil: card
      }
    }
  }
  private func arrow(_ edge: Edge, _ fill: AnyShapeStyle) -> some View {
    let upright = edge == .top || edge == .bottom
    return TipArrow(edge: edge).fill(fill).frame(width: upright ? 18 : 9, height: upright ? 9 : 18)
  }
}
extension TipView where Content == AnyTip {
  public init(_ tip: (any Tip)?, arrowEdge: Edge? = nil, action: @escaping (Tips.Action) -> Void = { _ in }) {
    self.init(tip: tip.map { AnyTip($0) }, isPresented: nil, arrowEdge: arrowEdge, action: action)
  }
  public init(_ tip: (any Tip)?, isPresented: Binding<Bool>? = nil, arrowEdge: Edge? = nil, action: @escaping (Tips.Action) -> Void = { _ in }) {
    self.init(tip: tip.map { AnyTip($0) }, isPresented: isPresented, arrowEdge: arrowEdge, action: action)
  }
}

struct TipPopover: ViewModifier {
  let tip: (any Tip)?, isPresented: Binding<Bool>?, anchor: PopoverAttachmentAnchor, arrowEdge: Edge?, action: (Tips.Action) -> Void
  @StateObject private var watch = TipWatch()
  /// Closed by a click elsewhere: not again in this view, but the tip stays valid.
  @State private var dismissed: String?
  func body(content: Content) -> some View {
    let shown = Binding(get: { tip.map { $0.shouldDisplay && dismissed != $0.id } ?? false && isPresented?.wrappedValue ?? true }, set: { open in
      if open { return }
      dismissed = tip?.id
      isPresented?.wrappedValue = false
    })
    content.popover(isPresented: shown, attachmentAnchor: anchor, arrowEdge: arrowEdge ?? .top) {
      if let tip {
        TipCard(configuration: TipViewStyleConfiguration(tip: tip, perform: action, close: {
          shown.wrappedValue = false
          tip.invalidate(reason: .tipClosed)
        }, arrowEdge: arrowEdge)).frame(width: 300)
      }
    }
  }
}
extension View {
  nonisolated public func popoverTip<Content: Tip>(_ tip: Content, arrowEdge: Edge = .top, action: @escaping (Tips.Action) -> Void = { _ in }) -> some View {
    return modifier(TipPopover(tip: tip, isPresented: nil, anchor: .rect(.bounds), arrowEdge: arrowEdge, action: action))
  }
  nonisolated public func popoverTip(_ tip: (any Tip)?, arrowEdge: Edge? = nil, action: @escaping (Tips.Action) -> Void = { _ in }) -> some View {
    return modifier(TipPopover(tip: tip, isPresented: nil, anchor: .rect(.bounds), arrowEdge: arrowEdge, action: action))
  }
  nonisolated public func popoverTip(_ tip: (any Tip)?, isPresented: Binding<Bool>? = nil, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                     arrowEdge: Edge? = nil, action: @escaping (Tips.Action) -> Void = { _ in }) -> some View {
    return modifier(TipPopover(tip: tip, isPresented: isPresented, anchor: attachmentAnchor, arrowEdge: arrowEdge, action: action))
  }
  nonisolated public func tipViewStyle(_ style: some TipViewStyle) -> some View { return environment(\.tipStyle, style) }
  nonisolated public func tipBackground<S: ShapeStyle>(_ style: S) -> some View {
    return transformEnvironment(\.tipLook) { $0.background = AnyShapeStyle(style) }
  }
  nonisolated public func tipCornerRadius(_ cornerRadius: CGFloat, antialiased: Bool = true) -> some View {
    return transformEnvironment(\.tipLook) { ($0.cornerRadius, $0.antialiased) = (cornerRadius, antialiased) }
  }
  nonisolated public func tipImageSize(_ size: CGSize) -> some View { return transformEnvironment(\.tipLook) { $0.imageSize = size } }
  nonisolated public func tipImageStyle<S: ShapeStyle>(_ style: S) -> some View {
    return transformEnvironment(\.tipLook) { $0.imageStyle = AnyShapeStyle(style) }
  }
  /// Pictures here are drawn in one style, the first.
  nonisolated public func tipImageStyle<S1: ShapeStyle, S2: ShapeStyle>(_ primary: S1, _ secondary: S2) -> some View { return tipImageStyle(primary) }
}
