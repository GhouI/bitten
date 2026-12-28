/* Tables that draw their cells, the grid and the row backgrounds, and
 * dragging rows out of a table and onto it. */
#import <objc/message.h>
#include <math.h>
#import "AppKitTablePrivate.h"

/* ---- drawing ---- */

@implementation NSTableView (BittenTableDrawing)
- (BOOL)isOpaque { return self.backgroundColor.alphaComponent >= 1; }
- (void)drawRect:(NSRect)dirty {
    [self drawBackgroundInClipRect:dirty];
    if (self._bn_isViewBased) return;
    [self highlightSelectionInClipRect:dirty];
    NSRange rows = [self rowsInRect:dirty];
    for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) [self drawRow:(NSInteger)row clipRect:dirty];
    if (_gridStyleMask) [self drawGridInClipRect:dirty];
    if (_dropRow >= 0 && _dropOperation == NSTableViewDropOn && _dropRow < _count) {
        [[NSColor selectedContentBackgroundColor] setStroke];
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect([self rectOfRow:_dropRow], 2, 1) xRadius:4 yRadius:4];
        p.lineWidth = 2;
        [p stroke];
    }
}
- (void)drawBackgroundInClipRect:(NSRect)clip {
    if (!self._bn_isSourceList) {
        [self.backgroundColor setFill];
        NSRectFillUsingOperation(clip, NSCompositingOperationSourceOver);
    }
    NSArray<NSColor *> *stripes = _usesAlternatingRowBackgroundColors ? [NSColor alternatingContentBackgroundColors] : nil;
    if (!stripes.count) return;
    NSInteger n = self.numberOfRows;
    CGFloat step = (_rowHeight > 0 ? _rowHeight : 17) + _spacing.height, end = [self _bn_topOf:n];
    NSRange rows = [self rowsInRect:clip];
    for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) {
        [stripes[row % stripes.count] setFill];
        NSRectFill([self rectOfRow:(NSInteger)row]);
    }
    /* and on below the last row */
    for (NSInteger row = n + (NSInteger)MAX(0, floor((NSMinY(clip) - end) / step)); end + (row - n) * step < NSMaxY(clip); row++) {
        [stripes[(NSUInteger)row % stripes.count] setFill];
        NSRectFill(NSMakeRect(0, end + (row - n) * step, self.bounds.size.width, step));
    }
}
- (void)highlightSelectionInClipRect:(NSRect)clip {
    if (_selectionHighlightStyle == NSTableViewSelectionHighlightStyleNone) return;
    [(self._bn_isEmphasized ? [NSColor selectedContentBackgroundColor] : [NSColor unemphasizedSelectedContentBackgroundColor]) setFill];
    NSRange rows = [self rowsInRect:clip];
    for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) {
        if (![_selection containsIndex:row]) continue;
        NSRect r = [self rectOfRow:(NSInteger)row];
        if (self._bn_isSourceList) [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, self._bn_sideInset, 0) xRadius:5 yRadius:5] fill];
        else NSRectFill(r);
    }
    [_columnSelection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) { NSRectFill([self rectOfColumn:(NSInteger)i]); }];
}
- (void)drawGridInClipRect:(NSRect)clip {
    [self.gridColor setFill];
    if (_gridStyleMask & (NSTableViewSolidHorizontalGridLineMask | NSTableViewDashedHorizontalGridLineMask)) {
        NSRange rows = [self rowsInRect:clip];
        for (NSUInteger row = rows.location; row < NSMaxRange(rows); row++) {
            NSRect r = [self rectOfRow:(NSInteger)row];
            NSRectFill(NSMakeRect(r.origin.x, NSMaxY(r) - 1, r.size.width, 1));
        }
    }
    if (_gridStyleMask & NSTableViewSolidVerticalGridLineMask)
        for (NSInteger i = 0; i < (NSInteger)_columns.count; i++) {
            NSRect r = [self rectOfColumn:i];
            if (!NSIsEmptyRect(r)) NSRectFill(NSMakeRect(NSMaxX(r) - 1, clip.origin.y, 1, clip.size.height));
        }
}
- (NSCell *)preparedCellAtColumn:(NSInteger)column row:(NSInteger)row {
    if (row < 0 || row >= self.numberOfRows || column >= (NSInteger)_columns.count) return nil;
    NSTableColumn *c = column < 0 ? nil : _columns[(NSUInteger)column];
    id d = _delegate;
    SEL q = pick(self, @selector(tableView:dataCellForTableColumn:row:), @selector(outlineView:dataCellForTableColumn:item:));
    NSCell *cell = [d respondsToSelector:q] ? ((id (*)(id, SEL, id, id, void *))objc_msgSend)(d, q, self, c, [self _bn_key:row]) : nil;
    if (!cell) cell = c ? [c dataCellForRow:row] : nil;
    if (!cell) return nil;
    cell.controlView = nil;     /* (setting values must not ask for a redraw) */
    id value = [self _bn_valueOf:c row:row];
    if ([cell isKindOfClass:[NSPopUpButtonCell class]]) {
        if ([value respondsToSelector:@selector(integerValue)]) [(NSPopUpButtonCell *)cell selectItemAtIndex:[value integerValue]];
    } else if ([cell isKindOfClass:[NSButtonCell class]]) {
        cell.state = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : NSControlStateValueOff;
    } else {
        cell.objectValue = value;
    }
    BOOL selected = [_selection containsIndex:(NSUInteger)row] && _selectionHighlightStyle != NSTableViewSelectionHighlightStyleNone;
    cell.highlighted = selected;
    cell.backgroundStyle = selected && self._bn_isEmphasized;
    SEL will = pick(self, @selector(tableView:willDisplayCell:forTableColumn:row:), @selector(outlineView:willDisplayCell:forTableColumn:item:));
    if ([d respondsToSelector:will])
        ((void (*)(id, SEL, id, id, id, void *))objc_msgSend)(d, will, self, cell, c, [self _bn_key:row]);
    return cell;
}
- (void)drawRow:(NSInteger)row clipRect:(NSRect)clip {
    if ([self _bn_isGroup:row]) {
        NSCell *cell = [self preparedCellAtColumn:-1 row:row] ?: [self preparedCellAtColumn:0 row:row];
        [cell drawWithFrame:[self frameOfCellAtColumn:-1 row:row] inView:self];
        return;
    }
    [[self columnIndexesInRect:clip] enumerateIndexesUsingBlock:^(NSUInteger column, BOOL *stop) {
        if (self->_editor && row == self->_editedRow && (NSInteger)column == self->_editedColumn) return;
        NSCell *cell = [self preparedCellAtColumn:(NSInteger)column row:row];
        [cell drawWithFrame:[self frameOfCellAtColumn:(NSInteger)column row:row] inView:self];
    }];
}

/* ---- dragging rows out ---- */

- (BOOL)canDragRowsWithIndexes:(NSIndexSet *)rows atPoint:(NSPoint)p { return YES; }
- (id)_bn_writerForRow:(NSInteger)row {
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:pasteboardWriterForRow:), @selector(outlineView:pasteboardWriterForItem:));
    return [ds respondsToSelector:q] ? ((id (*)(id, SEL, id, void *))objc_msgSend)(ds, q, self, [self _bn_key:row]) : nil;
}
/* The older way: the data source puts all the rows on a pasteboard. */
- (BOOL)_bn_write:(NSIndexSet *)rows to:(NSPasteboard *)pb {
    id ds = _dataSource;
    SEL q = @selector(tableView:writeRowsWithIndexes:toPasteboard:);
    return [ds respondsToSelector:q] && ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(ds, q, self, rows, pb);
}
- (NSArray *)_bn_itemsAt:(NSIndexSet *)rows { return nil; }
- (BOOL)_bn_dragRow:(NSInteger)row at:(NSPoint)start event:(NSEvent *)event {
    NSIndexSet *rows = [self isRowSelected:row] ? [_selection copy] : [NSIndexSet indexSetWithIndex:(NSUInteger)row];
    if (![self canDragRowsWithIndexes:rows atPoint:start]) return NO;
    NSMutableArray<NSDraggingItem *> *items = [NSMutableArray array];
    [rows enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        id writer = [self _bn_writerForRow:(NSInteger)i];
        if (!writer) return;
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:writer];
        item.draggingFrame = [self rectOfRow:(NSInteger)i];
        [items addObject:item];
    }];
    if (!items.count) {
        NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
        if ([self _bn_write:rows to:pb])
            for (NSPasteboardItem *i in pb.pasteboardItems) {
                NSPasteboardItem *copy = [NSPasteboardItem new];
                for (NSPasteboardType t in i.types) {
                    NSData *data = [i dataForType:t];
                    if (data) [copy setData:data forType:t];
                }
                [items addObject:[[NSDraggingItem alloc] initWithPasteboardWriter:copy]];
            }
        [pb releaseGlobally];
    }
    if (!items.count) return NO;
    _dragged = rows;
    _draggedItems = [self _bn_itemsAt:rows];
    [self beginDraggingSessionWithItems:items event:event source:self];
    return YES;
}
- (void)draggingSession:(NSDraggingSession *)session willBeginAtPoint:(NSPoint)p {
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:draggingSession:willBeginAtPoint:forRowIndexes:),
                 @selector(outlineView:draggingSession:willBeginAtPoint:forItems:));
    if ([ds respondsToSelector:q])
        ((void (*)(id, SEL, id, id, NSPoint, id))objc_msgSend)(ds, q, self, session, p, _draggedItems ?: (id)_dragged);
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)p operation:(NSDragOperation)op {
    id ds = _dataSource;
    SEL q = pick(self, @selector(tableView:draggingSession:endedAtPoint:operation:),
                 @selector(outlineView:draggingSession:endedAtPoint:operation:));
    if ([ds respondsToSelector:q])
        ((void (*)(id, SEL, id, id, NSPoint, NSUInteger))objc_msgSend)(ds, q, self, session, p, (NSUInteger)op);
    _dragged = nil;
    _draggedItems = nil;
}

/* ---- dropping on rows ---- */

- (void)setDropRow:(NSInteger)row dropOperation:(NSUInteger)op {
    _dropRow = row;
    _dropOperation = op;
}
- (NSInteger)_bn_dropRow { return _dropRow; }
- (NSUInteger)_bn_dropOperation { return _dropOperation; }
/* On the row in its middle, and between rows near its edges. */
- (void)_bn_proposeDropAt:(NSPoint)p {
    NSInteger row = [self rowAtPoint:p];
    if (row < 0) {
        [self setDropRow:p.y < 0 ? 0 : self.numberOfRows dropOperation:NSTableViewDropAbove];
        return;
    }
    NSRect r = [self rectOfRow:row];
    CGFloat at = (p.y - r.origin.y) / MAX(r.size.height, 1);
    if (at < 0.25) [self setDropRow:row dropOperation:NSTableViewDropAbove];
    else if (at > 0.75) [self setDropRow:row + 1 dropOperation:NSTableViewDropAbove];
    else [self setDropRow:row dropOperation:NSTableViewDropOn];
}
- (NSDragOperation)_bn_validateDrop:(id<NSDraggingInfo>)info {
    id ds = _dataSource;
    SEL q = @selector(tableView:validateDrop:proposedRow:proposedDropOperation:);
    return [ds respondsToSelector:q] ? ((NSUInteger (*)(id, SEL, id, id, NSInteger, NSUInteger))objc_msgSend)(ds, q, self, info, _dropRow,
                                                                                                           _dropOperation)
                                     : NSDragOperationNone;
}
- (BOOL)_bn_acceptDrop:(id<NSDraggingInfo>)info {
    id ds = _dataSource;
    SEL q = @selector(tableView:acceptDrop:row:dropOperation:);
    return [ds respondsToSelector:q] &&
           ((BOOL (*)(id, SEL, id, id, NSInteger, NSUInteger))objc_msgSend)(ds, q, self, info, _dropRow, _dropOperation);
}
- (CGFloat)_bn_dropIndent { return 0; }
- (void)_bn_showDrop:(BOOL)show {
    for (NSNumber *row in _rows)
        _rows[row].targetForDropOperation = show && _dropOperation == NSTableViewDropOn && row.integerValue == _dropRow;
    if (show && _dropOperation == NSTableViewDropAbove && _dropRow >= 0) {
        if (!_dropLine) _dropLine = [[BNDropLine alloc] initWithFrame:NSZeroRect];
        CGFloat x = [self _bn_dropIndent], y = [self _bn_topOf:MIN(_dropRow, self.numberOfRows)];
        _dropLine.frame = NSMakeRect(x, MAX(0, y - 1), MAX(0, self.bounds.size.width - x), 2);
        if (_dropLine.superview != self) [self addSubview:_dropLine];
    } else {
        [_dropLine removeFromSuperview];
    }
    self.needsDisplay = YES;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info { return [self draggingUpdated:info]; }
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info {
    [self _bn_proposeDropAt:[self convertPoint:info.draggingLocation fromView:nil]];
    NSDragOperation op = [self _bn_validateDrop:info];
    [self _bn_showDrop:op != NSDragOperationNone];
    return op;
}
- (void)draggingExited:(id<NSDraggingInfo>)info {
    [self _bn_showDrop:NO];
    _dropRow = -1;
}
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info { return YES; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info {
    BOOL ok = [self _bn_acceptDrop:info];
    [self draggingExited:info];
    return ok;
}
@end
