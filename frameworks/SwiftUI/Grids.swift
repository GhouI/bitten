// Lazy stacks and grids, and Grid with its rows.

import CoreGraphics

public struct PinnedScrollableViews: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let sectionHeaders = PinnedScrollableViews(rawValue: 1)
  public static let sectionFooters = PinnedScrollableViews(rawValue: 2)
}

public struct LazyVStack<Content: View>: View {
  let alignment: HorizontalAlignment, spacing: CGFloat?, content: Content
  public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
              pinnedViews: PinnedScrollableViews = .init(), @ViewBuilder content: () -> Content) {
    self.alignment = alignment
    self.spacing = spacing
    self.content = content()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("LazyVStack has no body") }
  nonisolated public static func _makeView(view: _GraphValue<LazyVStack>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return _ViewOutputs(_StackNode(axis: .vertical, alignment: Alignment(horizontal: v.alignment, vertical: .center),
                                   spacing: v.spacing, environment: inputs.environment,
                                   children: _makeNodes(v.content, inputs: inputs.named("content"))))
  }
}
public struct LazyHStack<Content: View>: View {
  let alignment: VerticalAlignment, spacing: CGFloat?, content: Content
  public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil,
              pinnedViews: PinnedScrollableViews = .init(), @ViewBuilder content: () -> Content) {
    self.alignment = alignment
    self.spacing = spacing
    self.content = content()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("LazyHStack has no body") }
  nonisolated public static func _makeView(view: _GraphValue<LazyHStack>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return _ViewOutputs(_StackNode(axis: .horizontal, alignment: Alignment(horizontal: .center, vertical: v.alignment),
                                   spacing: v.spacing, environment: inputs.environment,
                                   children: _makeNodes(v.content, inputs: inputs.named("content"))))
  }
}

public struct GridItem: Sendable {
  public enum Size: Sendable {
    case fixed(CGFloat)
    case flexible(minimum: CGFloat = 10, maximum: CGFloat = .infinity)
    case adaptive(minimum: CGFloat, maximum: CGFloat = .infinity)
  }
  public var size: Size
  public var spacing: CGFloat?
  public var alignment: Alignment?
  public init(_ size: Size = .flexible(), spacing: CGFloat? = nil, alignment: Alignment? = nil) {
    self.size = size
    self.spacing = spacing
    self.alignment = alignment
  }
}

public struct LazyVGrid<Content: View>: View {
  let columns: [GridItem], alignment: HorizontalAlignment, spacing: CGFloat?, content: Content
  public init(columns: [GridItem], alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil,
              pinnedViews: PinnedScrollableViews = .init(), @ViewBuilder content: () -> Content) {
    self.columns = columns
    self.alignment = alignment
    self.spacing = spacing
    self.content = content()
  }
  public typealias Body = Never
  public var body: Never { return fatalError("LazyVGrid has no body") }
  nonisolated public static func _makeView(view: _GraphValue<LazyVGrid>, inputs: _ViewInputs) -> _ViewOutputs {
    let v = view.value
    return _ViewOutputs(_GridNode(columns: v.columns, spacing: v.spacing ?? 8, environment: inputs.environment,
                                  children: _makeNodes(v.content, inputs: inputs.named("content"))))
  }
}

/// Cells in rows of a column count (from the grid items; adaptive items
/// fit as many as the width allows), each column an equal share.
internal final class _GridNode: _ViewNode {
  let columns: [GridItem]
  let spacing: CGFloat
  init(columns: [GridItem], spacing: CGFloat, environment: EnvironmentValues, children: [_ViewNode]) {
    self.columns = columns
    self.spacing = spacing
    super.init(environment: environment, children: children)
  }
  func columnCount(_ width: CGFloat?) -> Int {
    if columns.count == 1, case .adaptive(let minimum, _) = columns[0].size, let w = width {
      return max(1, Int((w + spacing) / (minimum + spacing)))
    }
    return max(1, columns.count)
  }
  func layout(_ width: CGFloat?) -> (cols: Int, colWidth: CGFloat?, rows: [CGFloat]) {
    let n = columnCount(width)
    let cw = width.map { max(0, ($0 - spacing * CGFloat(n - 1)) / CGFloat(n)) }
    var rows: [CGFloat] = []
    var i = 0
    while i < children.count {
      var h: CGFloat = 0
      for c in children[i..<min(i + n, children.count)] {
        h = max(h, c.measure(ProposedViewSize(width: cw, height: nil)).height)
      }
      rows.append(h)
      i += n
    }
    return (n, cw, rows)
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    let l = layout(proposal.width)
    let h = l.rows.reduce(0, +) + spacing * CGFloat(max(0, l.rows.count - 1))
    let w = proposal.width ?? CGFloat(l.cols) * (children.first?.measure(.unspecified).width ?? 0)
    return CGSize(width: w, height: h)
  }
  override func place(in rect: CGRect) {
    frame = rect
    let l = layout(rect._width)
    let cw = l.colWidth ?? 0
    var y = rect._minY
    for (r, h) in l.rows.enumerated() {
      for c in 0..<l.cols {
        let i = r * l.cols + c
        guard i < children.count else { break }
        let x = rect._minX + CGFloat(c) * (cw + spacing)
        let cell = CGRect(_x: x, y: y, width: cw, height: h)
        let s = children[i].measure(ProposedViewSize(cell.size))
        children[i].place(in: CGRect(origin: Alignment.center.origin(of: s, in: cell), size: s))
      }
      y += h + spacing
    }
  }
}

// Grid and GridRow: frozen trees, as Apple's inlinable initializers build
// them.
@frozen
public struct GridLayout: _StackRoot, _VariadicView_UnaryViewRoot {
  public var alignment: Alignment
  public var horizontalSpacing: CGFloat?
  public var verticalSpacing: CGFloat?
  @inlinable public init(alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil, verticalSpacing: CGFloat? = nil) {
    self.alignment = alignment
    self.horizontalSpacing = horizontalSpacing
    self.verticalSpacing = verticalSpacing
  }
  func makeNode(_ children: [_ViewNode], environment: EnvironmentValues) -> _ViewNode {
    return _TableGridNode(hSpacing: horizontalSpacing ?? 8, vSpacing: verticalSpacing ?? 8, alignment: alignment,
                          environment: environment, children: children)
  }
}
@frozen
public struct Grid<Content: View>: View {
  @usableFromInline internal var _tree: _VariadicView.Tree<GridLayout, Content>
  @inlinable public init(alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil,
                         verticalSpacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
    _tree = .init(root: GridLayout(alignment: alignment, horizontalSpacing: horizontalSpacing,
                                    verticalSpacing: verticalSpacing), content: content())
  }
  public typealias Body = Never
  public var body: Never { return fatalError("Grid has no body") }
  nonisolated public static func _makeView(view: _GraphValue<Grid>, inputs: _ViewInputs) -> _ViewOutputs {
    return _VariadicView.Tree<GridLayout, Content>._makeView(view: view[\._tree], inputs: inputs)
  }
}
@frozen
public struct _GridRowLayout: _StackRoot, _VariadicView_UnaryViewRoot {
  public var alignment: VerticalAlignment?
  @inlinable public init(alignment: VerticalAlignment? = nil) { self.alignment = alignment }
  func makeNode(_ children: [_ViewNode], environment: EnvironmentValues) -> _ViewNode {
    let row = _GridRowNode(environment: environment, children: children)
    row.alignment = alignment
    return row
  }
}
/// Apple's GridRow stores its alignment and its content as two fields:
/// programs read the content's offset from the metadata's field offsets
/// (the second entry) when its size is only known at run time.
@frozen
public struct GridRow<Content: View>: View {
  @usableFromInline internal var alignment: VerticalAlignment?
  @usableFromInline internal var content: Content
  @inlinable public init(alignment: VerticalAlignment? = nil, @ViewBuilder content: () -> Content) {
    self.alignment = alignment
    self.content = content()
  }
  internal var _tree: _VariadicView.Tree<_GridRowLayout, Content> {
    return .init(root: _GridRowLayout(alignment: alignment), content: content)
  }
  public typealias Body = Never
  public var body: Never { return fatalError("GridRow has no body") }
  nonisolated public static func _makeView(view: _GraphValue<GridRow>, inputs: _ViewInputs) -> _ViewOutputs {
    return _VariadicView.Tree<_GridRowLayout, Content>._makeView(view: view[\._tree], inputs: inputs)
  }
}
internal final class _GridRowNode: _ViewNode {
  var alignment: VerticalAlignment?
}

/// What grid cell modifiers say about a cell: the columns it spans, the
/// axes it doesn't size the grid in, its column's alignment and anchor.
internal final class _GridCellNode: _ViewNode {
  var columns = 1
  var unsized: Axis.Set = []
  var columnAlignment: HorizontalAlignment?
  var anchor: UnitPoint?
  init(content: _ViewNode, environment: EnvironmentValues) {
    super.init(environment: environment, children: [content])
  }
  /// The settings of `node` and the cell nodes right under it.
  static func info(_ node: _ViewNode) -> (columns: Int, unsized: Axis.Set, column: HorizontalAlignment?, anchor: UnitPoint?) {
    var columns: Int?, unsized: Axis.Set = [], column: HorizontalAlignment?, anchor: UnitPoint?
    var n: _ViewNode? = node
    while let c = n as? _GridCellNode {
      if columns == nil, c.columns != 1 { columns = c.columns }
      unsized.formUnion(c.unsized)
      if column == nil { column = c.columnAlignment }
      if anchor == nil { anchor = c.anchor }
      n = c.children.first
    }
    return (max(1, columns ?? 1), unsized, column, anchor)
  }
}

/// SwiftUI's Grid: rows of cells in shared columns. A column is as wide as
/// its widest cell; a cell can span columns (gridCellColumns), and a cell
/// unsized on an axis (gridCellUnsizedAxes) takes the size the others give
/// it there. A view that isn't a GridRow is a row spanning every column.
internal final class _TableGridNode: _ViewNode {
  let hSpacing: CGFloat, vSpacing: CGFloat
  let alignment: Alignment
  init(hSpacing: CGFloat, vSpacing: CGFloat, alignment: Alignment = .center, environment: EnvironmentValues,
       children: [_ViewNode]) {
    self.hSpacing = hSpacing
    self.vSpacing = vSpacing
    self.alignment = alignment
    super.init(environment: environment, children: children)
  }
  struct Cell {
    let node: _ViewNode
    let column: Int, span: Int
    let unsized: Axis.Set
    let columnAlignment: HorizontalAlignment?
  }
  struct Row {
    let cells: [Cell]
    let full: Bool
    let alignment: VerticalAlignment?
  }
  /// The rows, with each cell's place; and the number of columns.
  func layoutRows() -> ([Row], Int) {
    var rows: [Row] = []
    var columns = 0
    for child in children {
      if let r = child as? _GridRowNode {
        var at = 0
        var cells: [Cell] = []
        for c in r.children {
          let i = _GridCellNode.info(c)
          cells.append(Cell(node: c, column: at, span: i.columns, unsized: i.unsized, columnAlignment: i.column))
          at += i.columns
        }
        columns = max(columns, at)
        rows.append(Row(cells: cells, full: false, alignment: r.alignment))
      } else {
        let i = _GridCellNode.info(child)
        rows.append(Row(cells: [Cell(node: child, column: 0, span: 0, unsized: i.unsized, columnAlignment: nil)],
                        full: true, alignment: nil))
      }
    }
    return (rows, columns)
  }
  /// Column widths at their ideal sizes (spanning cells widen the last
  /// column they span when they need more).
  func widths(_ rows: [Row], _ n: Int) -> [CGFloat] {
    var w = Array(repeating: CGFloat(0), count: n)
    for row in rows where !row.full {
      for c in row.cells where c.span == 1 && !c.unsized.contains(.horizontal) && c.column < n {
        w[c.column] = max(w[c.column], c.node.measure(.unspecified).width)
      }
    }
    for row in rows where !row.full {
      for c in row.cells where c.span > 1 && !c.unsized.contains(.horizontal) {
        let last = min(n, c.column + c.span) - 1
        guard last >= c.column else { continue }
        let have = w[c.column...last].reduce(0, +) + hSpacing * CGFloat(last - c.column)
        let want = c.node.measure(.unspecified).width
        if want > have { w[last] += want - have }
      }
    }
    return w
  }
  /// Where each column starts from the grid's leading edge (prefix sums
  /// of the widths and gaps; one more entry: where the last one ends).
  func starts(_ w: [CGFloat]) -> [CGFloat] {
    var out = [CGFloat](repeating: 0, count: w.count + 1)
    for i in 0..<w.count { out[i + 1] = out[i] + w[i] + hSpacing }
    return out
  }
  /// The width of a cell's columns, with the gaps between them.
  func span(_ x: [CGFloat], _ c: Cell, _ n: Int) -> CGFloat {
    if c.span == 0 { return n == 0 ? 0 : x[n] - hSpacing }
    let last = min(n, c.column + c.span) - 1
    guard last >= c.column else { return 0 }
    return x[last + 1] - x[c.column] - hSpacing
  }
  func heights(_ rows: [Row], _ x: [CGFloat], _ n: Int) -> [CGFloat] {
    return rows.map { row in
      row.cells.filter { !$0.unsized.contains(.vertical) }
        .map { $0.node.measure(ProposedViewSize(width: span(x, $0, n), height: nil)).height }.max() ?? 0
    }
  }
  /// The grid's layout, worked out once per layout pass (sizing and
  /// placing use the same; neither depends on the proposal).
  struct Layout {
    let rows: [Row], n: Int, widths: [CGFloat], starts: [CGFloat], heights: [CGFloat], width: CGFloat
  }
  private var _layout: Layout?
  private var _layoutGeneration = -1
  func gridLayout() -> Layout {
    if let l = _layout, _layoutGeneration == _measureGeneration, !_bn_noMeasureCache { return l }
    let (rows, n) = layoutRows()
    let w = widths(rows, n)
    let x = starts(w)
    // Full-width rows not sized horizontally only take what there is.
    var width = w.reduce(0, +) + hSpacing * CGFloat(max(0, n - 1))
    for row in rows where row.full && !row.cells[0].unsized.contains(.horizontal) {
      width = max(width, row.cells[0].node.measure(.unspecified).width)
    }
    let l = Layout(rows: rows, n: n, widths: w, starts: x, heights: heights(rows, x, n), width: width)
    _layout = l
    _layoutGeneration = _measureGeneration
    return l
  }
  override func sizeThatFits(_ proposal: ProposedViewSize) -> CGSize {
    let l = gridLayout()
    let h = l.heights
    return CGSize(width: l.width, height: h.reduce(0, +) + vSpacing * CGFloat(max(0, h.count - 1)))
  }
  override func place(in rect: CGRect) {
    frame = rect
    let l = gridLayout()
    let rows = l.rows, n = l.n, h = l.heights, x0 = l.starts
    var y = rect._minY
    for (ri, row) in rows.enumerated() {
      for c in row.cells {
        let x = rect._minX + x0[min(c.column, n)]
        let cell = CGRect(_x: x, y: y, width: c.span == 0 ? rect._width : span(x0, c, n), height: h[ri])
        let s = c.node.measure(ProposedViewSize(cell.size))
        let a = Alignment(horizontal: c.columnAlignment ?? alignment.horizontal,
                          vertical: row.alignment ?? alignment.vertical)
        let size = CGSize(width: min(s.width, cell._width), height: min(s.height, cell._height))
        c.node.place(in: CGRect(origin: a.origin(of: size, in: cell), size: size))
      }
      y += h[ri] + vSpacing
    }
  }
}

@frozen
public struct _GridCellSizeModifier: _NodeModifier {
  @usableFromInline var columnCount: Int
  @inlinable init(columnCount: Int) { self.columnCount = columnCount }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let c = _GridCellNode(content: content, environment: environment)
    c.columns = columnCount
    return c
  }
}
@frozen
public struct _GridUnsizedAxesModifier: _NodeModifier {
  @usableFromInline var axes: Axis.Set
  @inlinable init(axes: Axis.Set) { self.axes = axes }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let c = _GridCellNode(content: content, environment: environment)
    c.unsized = axes
    return c
  }
}
@frozen
public struct _GridAlignmentModifier: _NodeModifier {
  @usableFromInline var alignment: HorizontalAlignment
  @inlinable init(alignment: HorizontalAlignment) { self.alignment = alignment }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let c = _GridCellNode(content: content, environment: environment)
    c.columnAlignment = alignment
    return c
  }
}
@frozen
public struct _GridAnchorModifier: _NodeModifier {
  @usableFromInline var anchor: UnitPoint
  @inlinable init(anchor: UnitPoint) { self.anchor = anchor }
  func makeNode(content: _ViewNode, environment: EnvironmentValues) -> _ViewNode {
    let c = _GridCellNode(content: content, environment: environment)
    c.anchor = anchor
    return c
  }
}
extension View {
  @inlinable public func gridCellColumns(_ count: Int) -> some View { return modifier(_GridCellSizeModifier(columnCount: count)) }
  @inlinable public func gridCellUnsizedAxes(_ axes: Axis.Set) -> some View { return modifier(_GridUnsizedAxesModifier(axes: axes)) }
  @inlinable public func gridColumnAlignment(_ guide: HorizontalAlignment) -> some View {
    return modifier(_GridAlignmentModifier(alignment: guide))
  }
  @inlinable public func gridCellAnchor(_ anchor: UnitPoint) -> some View { return modifier(_GridAnchorModifier(anchor: anchor)) }
}
