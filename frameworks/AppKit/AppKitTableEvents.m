/* Tables and what the user does: selecting rows and columns, the mouse, the
 * keyboard, and editing cells. */
#import <objc/message.h>
#include <math.h>
#include <stdlib.h>
#import "AppKitTablePrivate.h"

/* ---- selection ---- */

@implementation NSTableView (BittenTableEvents)
- (NSInteger)selectedRow { return _selection.count ? _lastSelected : -1; }
- (NSIndexSet *)selectedRowIndexes { return [_selection copy]; }
- (NSInteger)numberOfSelectedRows { return (NSInteger)_selection.count; }
- (BOOL)isRowSelected:(NSInteger)row { return row >= 0 && [_selection containsIndex:(NSUInteger)row]; }
/* YES when it changed anything. */
- (BOOL)_bn_select:(NSIndexSet *)set {
    if ([set isEqual:_selection]) return NO;
    NSIndexSet *old = [_selection copy];
    _selection = [set mutableCopy];
    if (![_selection containsIndex:(NSUInteger)_lastSelected] || _lastSelected < 0 || [old containsIndex:(NSUInteger)_lastSelected]) {
        __block NSInteger added = -1;
        [_selection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
            if (![old containsIndex:i]) added = (NSInteger)i;
        }];
        if (added >= 0) _lastSelected = added;
        else if (_lastSelected < 0 || ![_selection containsIndex:(NSUInteger)_lastSelected])
            _lastSelected = _selection.count ? (NSInteger)_selection.lastIndex : -1;
    }
    for (NSNumber *row in _rows) [self _bn_styleRow:_rows[row] row:row.integerValue];
    self.needsDisplay = YES;
    BOOL outline = [self isKindOfClass:[NSOutlineView class]];
    [self _bn_post:outline ? NSOutlineViewSelectionDidChangeNotification : NSTableViewSelectionDidChangeNotification
            method:pick(self, @selector(tableViewSelectionDidChange:), @selector(outlineViewSelectionDidChange:)) info:nil];
    if (!_loading) [self _bn_pushSelection];
    return YES;
}
- (void)selectRowIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend {
    NSMutableIndexSet *set = extend ? [_selection mutableCopy] : [NSMutableIndexSet indexSet];
    NSInteger n = self.numberOfRows;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if ((NSInteger)i < n) [set addIndex:i];
    }];
    if (_columnSelection.count) [self _bn_selectColumns:[NSIndexSet indexSet]];
    if (set.count) _anchor = (NSInteger)set.lastIndex;
    [self _bn_select:set];
}
- (void)deselectRow:(NSInteger)row {
    if (![self isRowSelected:row]) return;
    NSMutableIndexSet *set = [_selection mutableCopy];
    [set removeIndex:(NSUInteger)row];
    [self _bn_select:set];
}
- (void)deselectAll:(id)sender {
    if (sender && !_allowsEmptySelection) return;
    if (_columnSelection.count) [self _bn_selectColumns:[NSIndexSet indexSet]];
    [self _bn_select:[NSIndexSet indexSet]];
}
- (void)selectAll:(id)sender {
    NSInteger n = self.numberOfRows;
    if (!_allowsMultipleSelection || !n) return;
    [self _bn_selectByUser:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, (NSUInteger)n)]];
}
/* What the delegate lets the user select of what they asked for. */
- (BOOL)_bn_selectByUser:(NSIndexSet *)wanted {
    if ([wanted isEqual:_selection]) return NO;
    id d = _delegate;
    SEL change = pick(self, @selector(selectionShouldChangeInTableView:), @selector(selectionShouldChangeInOutlineView:));
    if ([d respondsToSelector:change] && !((BOOL (*)(id, SEL, id))objc_msgSend)(d, change, self)) return NO;
    SEL proposed = pick(self, @selector(tableView:selectionIndexesForProposedSelection:),
                        @selector(outlineView:selectionIndexesForProposedSelection:));
    NSIndexSet *set = wanted;
    if ([d respondsToSelector:proposed]) {
        set = ((id (*)(id, SEL, id, id))objc_msgSend)(d, proposed, self, wanted) ?: [NSIndexSet indexSet];
    } else {
        SEL q = pick(self, @selector(tableView:shouldSelectRow:), @selector(outlineView:shouldSelectItem:));
        if ([d respondsToSelector:q]) {
            NSMutableIndexSet *allowed = [NSMutableIndexSet indexSet];
            [wanted enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
                if ([self->_selection containsIndex:i] || [self _bn_ask:q row:(NSInteger)i otherwise:YES]) [allowed addIndex:i];
            }];
            if (wanted.count && !allowed.count) return NO;
            set = allowed;
        }
    }
    if (!set.count && !_allowsEmptySelection) return NO;
    if (_columnSelection.count) [self _bn_selectColumns:[NSIndexSet indexSet]];
    return [self _bn_select:set];
}

- (NSInteger)selectedColumn { return _columnSelection.count ? (NSInteger)_columnSelection.lastIndex : -1; }
- (NSIndexSet *)selectedColumnIndexes { return [_columnSelection copy]; }
- (NSInteger)numberOfSelectedColumns { return (NSInteger)_columnSelection.count; }
- (BOOL)isColumnSelected:(NSInteger)c { return c >= 0 && [_columnSelection containsIndex:(NSUInteger)c]; }
- (void)_bn_selectColumns:(NSIndexSet *)set {
    if ([set isEqual:_columnSelection]) return;
    _columnSelection = [set mutableCopy];
    self.needsDisplay = YES;
}
- (void)selectColumnIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend {
    NSMutableIndexSet *set = extend ? [_columnSelection mutableCopy] : [NSMutableIndexSet indexSet];
    [set addIndexes:indexes];
    if (set.count) [self _bn_select:[NSIndexSet indexSet]];
    [self _bn_selectColumns:set];
}
- (void)deselectColumn:(NSInteger)c {
    NSMutableIndexSet *set = [_columnSelection mutableCopy];
    if (c >= 0) [set removeIndex:(NSUInteger)c];
    [self _bn_selectColumns:set];
}

/* The selection is in the accent colour while typing goes to the table. */
- (BOOL)_bn_isEmphasized {
    NSResponder *first = self.window.firstResponder;
    return self.window.isKeyWindow && (first == self || ([first isKindOfClass:[NSView class]] && [(NSView *)first isDescendantOf:self]));
}
- (void)_bn_focusChanged {
    for (NSNumber *row in _rows) _rows[row].emphasized = self._bn_isEmphasized;
    if (_selection.count) self.needsDisplay = YES;
}
- (void)_bn_focusChangesSoon {
    dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_focusChanged]; });
}
- (BOOL)becomeFirstResponder {
    [self _bn_focusChangesSoon];
    return [super becomeFirstResponder];
}
- (BOOL)resignFirstResponder {
    [self _bn_focusChangesSoon];
    return [super resignFirstResponder];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc removeObserver:self name:NSWindowDidBecomeKeyNotification object:nil];
    [nc removeObserver:self name:NSWindowDidResignKeyNotification object:nil];
    if (!self.window) return;
    [nc addObserver:self selector:@selector(_bn_keyWindowChanged:) name:NSWindowDidBecomeKeyNotification object:self.window];
    [nc addObserver:self selector:@selector(_bn_keyWindowChanged:) name:NSWindowDidResignKeyNotification object:self.window];
    self.needsLayout = YES;
}
- (void)_bn_keyWindowChanged:(NSNotification *)n { [self _bn_focusChanged]; }

/* ---- the mouse ---- */

- (NSInteger)clickedRow { return _clickedRow; }
- (NSInteger)clickedColumn { return _clickedColumn; }
/* Labels and pictures in a row leave the mouse to the table, and an
 * editable field takes it once its row is selected. */
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    if (!hit || hit == self || [hit isKindOfClass:[NSTableRowView class]]) return hit ? self : nil;
    if ([hit isKindOfClass:[NSTextView class]] || hit == _editor) return hit;
    Class plain = [hit isKindOfClass:[NSTextField class]] ? [NSTextField class] : [hit isKindOfClass:[NSImageView class]] ? [NSImageView class] : Nil;
    if (!plain || [hit methodForSelector:@selector(mouseDown:)] != [plain instanceMethodForSelector:@selector(mouseDown:)]) return hit;
    if ([hit isKindOfClass:[NSTextField class]] && ((NSTextField *)hit).isEditable &&
        ([(NSTextField *)hit currentEditor] || [self isRowSelected:[self rowForView:hit]]))
        return hit;
    return self;
}
- (BOOL)_bn_clickCellAt:(NSPoint)p row:(NSInteger)row column:(NSInteger)column {
    if (self._bn_isViewBased || row < 0 || column < 0) return NO;
    NSTableColumn *c = _columns[(NSUInteger)column];
    NSCell *cell = [self preparedCellAtColumn:column row:row];
    BOOL popup = [cell isKindOfClass:[NSPopUpButtonCell class]];
    if (![cell isKindOfClass:[NSButtonCell class]] || !cell.isEnabled) return NO;
    if (![self _bn_ask:pick(self, @selector(tableView:shouldTrackCell:forTableColumn:row:),
                            @selector(outlineView:shouldTrackCell:forTableColumn:item:)) cell:cell column:c row:row])
        return NO;
    NSRect frame = [self frameOfCellAtColumn:column row:row];
    if (popup) {
        if ([cell respondsToSelector:@selector(performClickWithFrame:inView:)])
            ((void (*)(id, SEL, NSRect, id))objc_msgSend)(cell, @selector(performClickWithFrame:inView:), frame, self);
        return YES;
    }
    NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp untilDate:[NSDate distantFuture] inMode:NSEventTrackingRunLoopMode
                                      dequeue:YES];
    if (!NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], frame)) return YES;
    NSInteger state = cell.state == NSControlStateValueOff ? NSControlStateValueOn : NSControlStateValueOff;
    cell.state = state;
    if (c.isEditable) [self _bn_setValue:@(state) column:c row:row];
    if (cell.action) [NSApp sendAction:cell.action to:cell.target from:self];
    self.needsDisplay = YES;
    return YES;
}
/* An item of the clicked cell's menu was chosen. */
- (void)_bn_popUpCellChose:(NSPopUpButtonCell *)cell {
    if (_clickedRow < 0 || _clickedRow >= self.numberOfRows || _clickedColumn < 0 || _clickedColumn >= (NSInteger)_columns.count) return;
    [self _bn_setValue:@(cell.indexOfSelectedItem) column:_columns[(NSUInteger)_clickedColumn] row:_clickedRow];
    self.needsDisplay = YES;
}
- (BOOL)_bn_ask:(SEL)q cell:(NSCell *)cell column:(NSTableColumn *)c row:(NSInteger)row {
    id d = _delegate;
    return ![d respondsToSelector:q] ||
           ((BOOL (*)(id, SEL, id, id, id, void *))objc_msgSend)(d, q, self, cell, c, [self _bn_key:row]);
}
- (BOOL)_bn_clickOutlineCellAt:(NSPoint)p row:(NSInteger)row { return NO; }
- (void)mouseDown:(NSEvent *)event {
    if (!self.isEnabled) return;
    NSPoint start = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger row = [self rowAtPoint:start], column = [self columnAtPoint:start];
    _clickedRow = row;
    _clickedColumn = column;
    if (_editor && row != _editedRow) [self.window makeFirstResponder:self];
    if ([self _bn_clickOutlineCellAt:start row:row] || [self _bn_clickCellAt:start row:row column:column]) return;

    BOOL command = (event.modifierFlags & NSEventModifierFlagCommand) != 0, shift = (event.modifierFlags & NSEventModifierFlagShift) != 0;
    NSIndexSet *later = nil;    /* selected on release, so that several rows can be dragged */
    if (row < 0) {
        if (!command && !shift && _allowsEmptySelection) [self _bn_selectByUser:[NSIndexSet indexSet]];
    } else {
        NSIndexSet *wanted = [NSIndexSet indexSetWithIndex:(NSUInteger)row];
        if (shift && _allowsMultipleSelection && _anchor >= 0) {
            wanted = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange((NSUInteger)MIN(row, _anchor), (NSUInteger)labs(row - _anchor) + 1)];
        } else if (command && [self isRowSelected:row]) {
            NSMutableIndexSet *rest = [_selection mutableCopy];
            [rest removeIndex:(NSUInteger)row];
            wanted = rest;
        } else if (command && _allowsMultipleSelection) {
            NSMutableIndexSet *more = [_selection mutableCopy];
            [more addIndex:(NSUInteger)row];
            wanted = more;
            _anchor = row;
        } else {
            _anchor = row;
        }
        if (!command && !shift && [self isRowSelected:row]) later = wanted;
        else [self _bn_selectByUser:wanted];
    }

    BOOL dragging = NO;
    NSEvent *up = nil;
    for (;;) {
        NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:[NSDate distantFuture]
                                           inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if (!e || e.type == NSEventTypeLeftMouseUp) {
            up = e;
            break;
        }
        NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
        if (!dragging && hypot(p.x - start.x, p.y - start.y) < 4) continue;
        if (!dragging && row >= 0 && (_verticalMotionCanBeginDrag || fabs(p.x - start.x) > fabs(p.y - start.y)) &&
            [self _bn_dragRow:row at:start event:e])
            return;
        dragging = YES;
        NSInteger over = [self rowAtPoint:p];
        if (over < 0 || row < 0) continue;
        [self scrollRowToVisible:over];
        if (_allowsMultipleSelection)
            [self _bn_selectByUser:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange((NSUInteger)MIN(row, over),
                                                                                     (NSUInteger)labs(row - over) + 1)]];
        else
            [self _bn_selectByUser:[NSIndexSet indexSetWithIndex:(NSUInteger)over]];
        later = nil;
    }
    if (!up) return;
    if (later) [self _bn_selectByUser:later];
    if (dragging) return;
    if (event.clickCount == 2) {
        if (_doubleAction) {
            [self sendAction:_doubleAction to:self.target];
            return;
        }
        if (row >= 0 && column >= 0 && !self._bn_isViewBased && [self _bn_mayEditColumn:column row:row]) {
            [self editColumn:column row:row withEvent:event select:YES];
            return;
        }
    }
    [self sendAction:self.action to:self.target];
}
- (void)mouseDragged:(NSEvent *)event {}
- (void)mouseUp:(NSEvent *)event {}
- (NSMenu *)menuForEvent:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    _clickedRow = [self rowAtPoint:p];
    _clickedColumn = [self columnAtPoint:p];
    return [super menuForEvent:event];
}

- (void)_bn_headerClicked:(NSInteger)column {
    NSTableColumn *c = _columns[(NSUInteger)column];
    _clickedRow = -1;
    _clickedColumn = column;
    if (_allowsColumnSelection) {
        id d = _delegate;
        SEL q = pick(self, @selector(tableView:shouldSelectTableColumn:), @selector(outlineView:shouldSelectTableColumn:));
        if (![d respondsToSelector:q] || ((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, q, self, c))
            [self selectColumnIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)column] byExtendingSelection:NO];
    }
    id sort = c.sortDescriptorPrototype;
    if (sort) {
        NSArray *old = self.sortDescriptors;
        id key = [sort valueForKey:@"key"], first = old.firstObject;
        if (first && [[first valueForKey:@"key"] isEqual:key]) sort = [first reversedSortDescriptor];
        NSMutableArray *now = [NSMutableArray arrayWithObject:sort];
        for (id s in old)
            if (![[s valueForKey:@"key"] isEqual:key]) [now addObject:s];
        self.sortDescriptors = now;
        [self _bn_pushSorting];
    }
    [self _bn_tellColumn:@selector(tableView:didClickTableColumn:) outline:@selector(outlineView:didClickTableColumn:) column:column];
}

/* ---- the keyboard ---- */

- (void)scrollRowToVisible:(NSInteger)row {
    if (row < 0 || row >= self.numberOfRows) return;
    [self tile];
    NSRect r = [self rectOfRow:row];
    r.origin.x = self.visibleRect.origin.x;
    r.size.width = 1;
    [self scrollRectToVisible:r];
}
- (void)scrollColumnToVisible:(NSInteger)column {
    NSRect r = [self rectOfColumn:column];
    if (NSIsEmptyRect(r)) return;
    r.origin.y = self.visibleRect.origin.y;
    r.size.height = 1;
    [self scrollRectToVisible:r];
}
/* The next row from one, that way, the delegate lets be selected. */
- (void)_bn_moveSelection:(NSInteger)by extend:(BOOL)extend {
    NSInteger n = self.numberOfRows, step = by < 0 ? -1 : 1;
    if (!n) return;
    NSInteger from = self.selectedRow;
    if (extend && _anchor >= 0 && _selection.count)
        from = _anchor == (NSInteger)_selection.firstIndex ? (NSInteger)_selection.lastIndex : (NSInteger)_selection.firstIndex;
    NSInteger row = from < 0 ? (by < 0 ? n - 1 : 0) : MAX(0, MIN(n - 1, from + by));
    SEL q = pick(self, @selector(tableView:shouldSelectRow:), @selector(outlineView:shouldSelectItem:));
    while (row >= 0 && row < n && row != from && ![self _bn_ask:q row:row otherwise:YES]) row += step;
    if (row < 0 || row >= n || row == from) return;
    if (extend && _allowsMultipleSelection && _anchor >= 0) {
        [self _bn_selectByUser:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange((NSUInteger)MIN(row, _anchor),
                                                                                 (NSUInteger)labs(row - _anchor) + 1)]];
    } else {
        _anchor = row;
        [self _bn_selectByUser:[NSIndexSet indexSetWithIndex:(NSUInteger)row]];
    }
    [self scrollRowToVisible:row];
}
- (NSInteger)_bn_pageRows { return MAX(1, (NSInteger)[self rowsInRect:self.visibleRect].length - 1); }
- (NSString *)_bn_textOfRow:(NSInteger)row {
    id d = _delegate;
    SEL q = pick(self, @selector(tableView:typeSelectStringForTableColumn:row:), @selector(outlineView:typeSelectStringForTableColumn:item:));
    for (NSUInteger i = 0; i < _columns.count; i++) {
        if (_columns[i].isHidden) continue;
        NSString *s = nil;
        if ([d respondsToSelector:q]) {
            s = ((id (*)(id, SEL, id, id, void *))objc_msgSend)(d, q, self, _columns[i], [self _bn_key:row]);
        } else if (self._bn_isViewBased) {
            NSView *shown = [_rows[@(row)] viewAtColumn:(NSInteger)i], *v = shown ?: [self _bn_makeCell:_columns[i] row:row], *made = shown ? nil : v;
            if ([v isKindOfClass:[NSTableCellView class]]) v = ((NSTableCellView *)v).textField;
            if ([v isKindOfClass:[NSTextField class]]) s = ((NSTextField *)v).stringValue;
            if (made) [self _bn_spare:made];
        } else {
            id o = [self _bn_valueOf:_columns[i] row:row];
            s = [o isKindOfClass:[NSAttributedString class]] ? [o string] : [o isKindOfClass:[NSString class]] ? o : nil;
        }
        if (s.length) return s;
    }
    return nil;
}
- (BOOL)_bn_typeSelect:(NSEvent *)event {
    NSString *s = event.characters;
    if (!_allowsTypeSelect || !s.length || (event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl))) return NO;
    unichar c = [s characterAtIndex:0];
    if (c < 0x20 || c == 0x7F || (c >= 0xF700 && c <= 0xF8FF)) return NO;
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (!_typed || now - _typedAt > 1) {
        if (c == ' ') return NO;
        _typed = @"";
    }
    _typed = [_typed stringByAppendingString:s];
    _typedAt = now;
    NSInteger n = self.numberOfRows, from = MAX(0, self.selectedRow) + (_typed.length == 1 && _selection.count ? 1 : 0);
    for (NSInteger i = 0; i < n; i++) {
        NSInteger row = (from + i) % n;
        NSString *text = [self _bn_textOfRow:row];
        if (![text.lowercaseString hasPrefix:_typed.lowercaseString]) continue;
        _anchor = row;
        [self _bn_selectByUser:[NSIndexSet indexSetWithIndex:(NSUInteger)row]];
        [self scrollRowToVisible:row];
        break;
    }
    return YES;
}
- (void)keyDown:(NSEvent *)event {
    BOOL shift = (event.modifierFlags & NSEventModifierFlagShift) != 0;
    if (!(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption)))
        switch (event.keyCode) {
        case 126: [self _bn_moveSelection:-1 extend:shift]; return;
        case 125: [self _bn_moveSelection:1 extend:shift]; return;
        case 116: [self _bn_moveSelection:-self._bn_pageRows extend:shift]; return;
        case 121: [self _bn_moveSelection:self._bn_pageRows extend:shift]; return;
        case 115: [self scrollRowToVisible:0]; return;
        case 119: [self scrollRowToVisible:self.numberOfRows - 1]; return;
        }
    if ([self _bn_typeSelect:event]) return;
    [super keyDown:event];
}

/* ---- editing ---- */

- (NSInteger)editedRow { return _editedRow; }
- (NSInteger)editedColumn { return _editedColumn; }
- (BOOL)_bn_mayEditColumn:(NSInteger)column row:(NSInteger)row {
    NSTableColumn *c = _columns[(NSUInteger)column];
    NSCell *cell = [self preparedCellAtColumn:column row:row];
    if (!c.isEditable || ![cell isKindOfClass:[NSTextFieldCell class]] || !cell.isEditable) return NO;
    if (!(_bound && [c _bn_boundPath]) && ![_dataSource respondsToSelector:pick(self, @selector(tableView:setObjectValue:forTableColumn:row:),
                                              @selector(outlineView:setObjectValue:forTableColumn:byItem:))])
        return NO;
    return [self _bn_ask:pick(self, @selector(tableView:shouldEditTableColumn:row:), @selector(outlineView:shouldEditTableColumn:item:))
                  column:c row:row otherwise:YES];
}
- (void)editColumn:(NSInteger)column row:(NSInteger)row withEvent:(NSEvent *)event select:(BOOL)select {
    if (column < 0 || column >= (NSInteger)_columns.count || row < 0 || row >= self.numberOfRows) return;
    [self scrollRowToVisible:row];
    if (self._bn_isViewBased) {
        NSView *v = [self viewAtColumn:column row:row makeIfNecessary:YES];
        NSTextField *field = [v isKindOfClass:[NSTableCellView class]] ? ((NSTableCellView *)v).textField : (NSTextField *)v;
        if ([field isKindOfClass:[NSTextField class]] && field.isEditable) [self.window makeFirstResponder:field];
        return;
    }
    [self _bn_endCellEditing:YES];
    NSCell *cell = [self preparedCellAtColumn:column row:row];
    BNCellEditor *e = [[BNCellEditor alloc] initWithFrame:[self frameOfCellAtColumn:column row:row]];
    e.bezeled = NO;
    e.drawsBackground = YES;
    e.backgroundColor = [NSColor textBackgroundColor];
    e.editable = YES;
    e.font = cell.font ?: self.font;
    e.alignment = cell.alignment;
    e.formatter = [cell respondsToSelector:@selector(formatter)] ? [(id)cell formatter] : nil;
    e.objectValue = cell.objectValue;
    e.delegate = (id)self;
    _editor = e;
    _editedRow = row;
    _editedColumn = column;
    [self addSubview:e];
    [self.window makeFirstResponder:e];
}
- (void)_bn_endCellEditing:(BOOL)keep {
    BNCellEditor *e = _editor;
    if (!e) return;
    NSInteger row = _editedRow, column = _editedColumn;
    _editor = nil;
    _editedRow = _editedColumn = -1;
    e.delegate = nil;
    if (keep) [e validateEditing];
    else [e abortEditing];
    id value = e.objectValue;
    [e abortEditing];
    [e removeFromSuperview];
    if (keep && row < self.numberOfRows && column < (NSInteger)_columns.count)
        [self _bn_setValue:value column:_columns[(NSUInteger)column] row:row];
    self.needsDisplay = YES;
}
- (void)controlTextDidEndEditing:(NSNotification *)n {
    if (n.object != _editor) return;
    BOOL keep = [n.userInfo[@"NSTextMovement"] integerValue] != NSTextMovementCancel;
    NSWindow *w = self.window;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (n.object != self->_editor) return;
        [self _bn_endCellEditing:keep];
        if (w.firstResponder == w || !w.firstResponder) [w makeFirstResponder:self];
    });
}
- (BOOL)control:(NSControl *)c textView:(NSTextView *)editor doCommandBySelector:(SEL)command {
    if (c != _editor || command != @selector(cancelOperation:)) return NO;
    NSWindow *w = self.window;
    [self _bn_endCellEditing:NO];
    [w makeFirstResponder:self];
    return YES;
}
@end
