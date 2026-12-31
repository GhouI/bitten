// Fixed size, aspect ratio, position and alignment.

import CoreGraphics

@frozen
public struct _FixedSizeLayout: _NodeModifier {
  @usableFromInline internal var horizontal: Bool
  @usableFromInline internal var vertical: Bool
  @inlinable public init(horizontal: Bool = true, vertical: Bool = true) {
    self.horizontal = horizontal
    self.vertical = vertical
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let h = horizontal, v = vertical
    return _ProposalNode(content: content, environment: environment) { p in
      ProposedViewSize(width: h ? nil : p.width, height: v ? nil : p.height)
    }
  }
}

/// Changes the proposal its content sees.
internal final class _ProposalNode: _ViewNode {
  let change: (ProposedViewSize) -> ProposedViewSize
  init(content: _ViewNode, environment: EnvironmentValues, change: @escaping (ProposedViewSize) -> ProposedViewSize) {
    self.change = change
    super.init(environment: environment, children: [content])
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize { return children[0].measure(change(proposal)) }
  override func place(in rect: CGRect) {
    frame = rect
    children[0].place(in: childFrame(in: rect))
  }
  private func childFrame(in rect: CGRect) -> CGRect {
    let s = children[0].measure(change(ProposedViewSize(rect.size)))
    return CGRect(origin: Alignment.center.origin(of: s, in: rect), size: s)
  }
  override func explicitGuide(_ key: AlignmentKey, in size: CGSize) -> CGFloat? {
    return combinedGuide(key, [childFrame(in: CGRect(origin: CGPoint(x: 0, y: 0), size: size))])
  }
}

@frozen
public enum ContentMode: Hashable, CaseIterable, Sendable {
  case fit, fill
}

@frozen
public struct _AspectRatioLayout: _NodeModifier {
  public var aspectRatio: CGFloat?
  public var contentMode: ContentMode
  @inlinable public init(aspectRatio: CGFloat? = nil, contentMode: ContentMode) {
    self.aspectRatio = aspectRatio
    self.contentMode = contentMode
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    return _AspectNode(ratio: aspectRatio, fill: contentMode == .fill, content: content, environment: environment)
  }
}

internal final class _AspectNode: _ViewNode {
  let ratio: CGFloat?
  let fill: Bool
  init(ratio: CGFloat?, fill: Bool, content: _ViewNode, environment: EnvironmentValues) {
    self.ratio = ratio
    self.fill = fill
    super.init(environment: environment, children: [content])
  }
  func target(_ proposal: ProposedViewSize) -> CGSize {
    let ideal = children[0].measure(.unspecified)
    let r = ratio ?? (ideal.height > 0 ? ideal.width / ideal.height : 1)
    // One dimension proposed: the other follows from the ratio.
    if r > 0, let w = proposal.width, proposal.height == nil, w.isFinite { return CGSize(width: w, height: w / r) }
    if r > 0, let h = proposal.height, proposal.width == nil, h.isFinite { return CGSize(width: h * r, height: h) }
    let p = proposal.replacingUnspecifiedDimensions(by: ideal)
    guard r > 0, p.width > 0, p.height > 0 else { return p }
    let byWidth = CGSize(width: p.width, height: p.width / r), byHeight = CGSize(width: p.height * r, height: p.height)
    if fill { return byWidth.height >= p.height ? byWidth : byHeight }
    return byWidth.height <= p.height ? byWidth : byHeight
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    return children[0].measure(ProposedViewSize(target(proposal)))
  }
  override func place(in rect: CGRect) {
    frame = rect
    let s = children[0].measure(ProposedViewSize(target(ProposedViewSize(rect.size))))
    children[0].place(in: CGRect(origin: Alignment.center.origin(of: s, in: rect), size: s))
  }
}

@frozen
public struct _PositionLayout: _NodeModifier {
  public var position: CGPoint
  @inlinable public init(position: CGPoint) { self.position = position }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    return _PositionNode(position: position, content: content, environment: environment)
  }
}
internal final class _PositionNode: _ViewNode {
  let position: CGPoint
  init(position: CGPoint, content: _ViewNode, environment: EnvironmentValues) {
    self.position = position
    super.init(environment: environment, children: [content])
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    return proposal.replacingUnspecifiedDimensions()
  }
  override func explicitGuide(_ key: AlignmentKey, in size: CGSize) -> CGFloat? { return nil }
  override func place(in rect: CGRect) {
    frame = rect
    let s = children[0].measure(.unspecified)
    children[0].place(in: CGRect(origin: CGPoint(x: rect._minX + position.x - s.width / 2,
                                                 y: rect._minY + position.y - s.height / 2), size: s))
  }
}

@frozen
public struct _AlignmentWritingModifier: _NodeModifier {
  @usableFromInline let key: AlignmentKey
  @usableFromInline let computeValue: (ViewDimensions) -> CGFloat
  @inlinable init(key: AlignmentKey, computeValue: @escaping (ViewDimensions) -> CGFloat) {
    self.key = key
    self.computeValue = computeValue
  }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    return _GuideNode(key: key, compute: computeValue, content: content, environment: environment)
  }
}
/// A view whose guide `key` lies where the program says.
internal final class _GuideNode: _ViewNode {
  let key: AlignmentKey
  let compute: (ViewDimensions) -> CGFloat
  init(key: AlignmentKey, compute: @escaping (ViewDimensions) -> CGFloat, content: _ViewNode, environment: EnvironmentValues) {
    self.key = key
    self.compute = compute
    _ExplicitGuides.written.insert(key)
    super.init(environment: environment, children: [content])
  }
  override func explicitGuide(_ k: AlignmentKey, in size: CGSize) -> CGFloat? {
    return k == key ? compute(ViewDimensions(size, of: children[0])) : children[0].explicitGuide(k, in: size)
  }
}

extension View {
  @inlinable public func alignmentGuide(_ g: HorizontalAlignment, computeValue: @escaping (ViewDimensions) -> CGFloat) -> some View {
    return modifier(_AlignmentWritingModifier(key: g.key, computeValue: computeValue))
  }
  @inlinable public func alignmentGuide(_ g: VerticalAlignment, computeValue: @escaping (ViewDimensions) -> CGFloat) -> some View {
    return modifier(_AlignmentWritingModifier(key: g.key, computeValue: computeValue))
  }
}
