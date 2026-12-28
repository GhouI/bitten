/* NSOutlineView: a table whose rows are the expanded part of a tree. What it
 * asks goes to the outlineView: forms of a table's questions, with the item
 * where a table passes the row. */
#import <objc/message.h>
#include <math.h>
#include <fcntl.h>
#import "AppKitTablePrivate.h"

NSString *const NSOutlineViewSelectionDidChangeNotification = @"NSOutlineViewSelectionDidChangeNotification";
NSString *const NSOutlineViewItemWillExpandNotification = @"NSOutlineViewItemWillExpandNotification";
NSString *const NSOutlineViewItemDidExpandNotification = @"NSOutlineViewItemDidExpandNotification";
NSString *const NSOutlineViewItemWillCollapseNotification = @"NSOutlineViewItemWillCollapseNotification";
NSString *const NSOutlineViewItemDidCollapseNotification = @"NSOutlineViewItemDidCollapseNotification";
NSString *const NSOutlineViewSelectionIsChangingNotification = @"NSOutlineViewSelectionIsChangingNotification";
NSString *const NSOutlineViewColumnDidMoveNotification = @"NSOutlineViewColumnDidMoveNotification";
NSString *const NSOutlineViewColumnDidResizeNotification = @"NSOutlineViewColumnDidResizeNotification";


/* ---- the outline ---- */

@interface BNOutlineRow : NSObject {
  @public
    id item, parent;
    NSInteger level, index;
}
@end
@implementation BNOutlineRow
@end

@implementation NSOutlineView {
    NSMutableArray<BNOutlineRow *> *_list;
    BOOL _listed;
    NSMutableSet *_expanded;
    id _dropItem;
    NSInteger _dropChild;
}
@synthesize outlineTableColumn = _outlineTableColumn, indentationPerLevel = _indentationPerLevel,
            indentationMarkerFollowsCell = _indentationMarkerFollowsCell, autoresizesOutlineColumn = _autoresizesOutlineColumn,
            autosaveExpandedItems = _autosaveExpandedItems, stronglyReferencesItems = _stronglyReferencesItems;
- (void)_bn_setUp {
    if (_expanded) return;
    [super _bn_setUp];
    _list = [NSMutableArray array];
    _expanded = [NSMutableSet set];
    _indentationPerLevel = 16;
    _indentationMarkerFollowsCell = _autoresizesOutlineColumn = YES;
    _dropChild = NSOutlineViewDropOnItemIndex;
}
- (id)outlineTableColumn { return _outlineTableColumn ?: _columns.firstObject; }

/* ---- the tree ---- */

- (id)_bn_boundObject:(NSInteger)row { return [_bound isKindOfClass:[NSTreeNode class]] ? [[self itemAtRow:row] representedObject] : nil; }
- (NSArray<NSIndexPath *> *)_bn_selectedPaths {
    NSMutableArray *paths = [NSMutableArray array];
    for (id item in [self _bn_itemsAt:self.selectedRowIndexes])
        if ([item isKindOfClass:[NSTreeNode class]]) [paths addObject:[item indexPath]];
    return paths;
}
- (void)_bn_selectPaths:(NSArray<NSIndexPath *> *)paths {
    if (![_bound isKindOfClass:[NSTreeNode class]]) return;
    NSMutableIndexSet *rows = [NSMutableIndexSet indexSet];
    for (NSIndexPath *p in paths) {
        NSTreeNode *n = [_bound descendantNodeAtIndexPath:p];
        for (NSTreeNode *up = n.parentNode; up && up != _bound; up = up.parentNode)
            if (![self isItemExpanded:up]) [self expandItem:up];
        NSInteger row = [self rowForItem:n];
        if (row >= 0) [rows addIndex:(NSUInteger)row];
    }
    [self selectRowIndexes:rows byExtendingSelection:NO];
}
- (void)_bn_setBoundContent:(id)content {
    BOOL same = content && content == _bound;
    _bound = content;
    if (same) [self _bn_relist];    /* what stays keeps its views, and stays open */
    else [self _bn_reload];
}
- (NSInteger)numberOfChildrenOfItem:(id)item {
    id ds = _dataSource;
    if ([_bound isKindOfClass:[NSTreeNode class]]) return (NSInteger)[(item ?: _bound) childNodes].count;
    SEL q = @selector(outlineView:numberOfChildrenOfItem:);
    return [ds respondsToSelector:q] ? ((NSInteger (*)(id, SEL, id, id))objc_msgSend)(ds, q, self, item) : 0;
}
- (id)child:(NSInteger)index ofItem:(id)item {
    id ds = _dataSource;
    if ([_bound isKindOfClass:[NSTreeNode class]]) return [(item ?: _bound) childNodes][(NSUInteger)index];
    SEL q = @selector(outlineView:child:ofItem:);
    return [ds respondsToSelector:q] ? ((id (*)(id, SEL, id, NSInteger, id))objc_msgSend)(ds, q, self, index, item) : nil;
}
- (NSArray *)_bn_childrenOf:(id)item {
    NSMutableArray *children = [NSMutableArray array];
    NSInteger n = [self numberOfChildrenOfItem:item];
    for (NSInteger i = 0; i < n; i++) {
        id c = [self child:i ofItem:item];
        if (c) [children addObject:c];
    }
    return children;
}
- (BOOL)isExpandable:(id)item {
    id ds = _dataSource;
    if ([_bound isKindOfClass:[NSTreeNode class]]) return ![(item ?: _bound) isLeaf];
    SEL q = @selector(outlineView:isItemExpandable:);
    return [ds respondsToSelector:q] ? ((BOOL (*)(id, SEL, id, id))objc_msgSend)(ds, q, self, item) : [self numberOfChildrenOfItem:item] > 0;
}
- (void)_bn_list:(id)parent level:(NSInteger)level into:(NSMutableArray *)list {
    if (level > 200) return;
    NSInteger count = [self numberOfChildrenOfItem:parent];
    for (NSInteger index = 0; index < count; index++) {
        id item = [self child:index ofItem:parent];
        BNOutlineRow *r = [BNOutlineRow new];
        r->item = item;
        r->parent = parent;
        r->level = level;
        r->index = index;
        [list addObject:r];
        if (item && [_expanded containsObject:item]) [self _bn_list:item level:level + 1 into:list];
    }
}
- (void)_bn_listRows {
    if (_listed) return;
    _listed = YES;
    NSMutableArray *list = [NSMutableArray array];
    [self _bn_list:nil level:0 into:list];
    _list = list;
}
- (NSInteger)_bn_countRows {
    [self _bn_listRows];
    return (NSInteger)_list.count;
}
- (void)_bn_forgetRows {
    _listed = NO;
    [super _bn_forgetRows];
}
- (void)noteNumberOfRowsChanged {
    _listed = NO;
    [super noteNumberOfRowsChanged];
}
- (void *)_bn_key:(NSInteger)row { return (__bridge void *)[self itemAtRow:row]; }
- (BNOutlineRow *)_bn_rowAt:(NSInteger)row {
    [self _bn_listRows];
    return row >= 0 && row < (NSInteger)_list.count ? _list[(NSUInteger)row] : nil;
}
- (id)itemAtRow:(NSInteger)row {
    BNOutlineRow *r = [self _bn_rowAt:row];
    /* a data source in the middle of a change may have had no item to give */
    if (r && !r->item) r->item = [self child:r->index ofItem:r->parent];
    return r ? r->item : nil;
}
- (NSInteger)rowForItem:(id)item {
    if (!item) return -1;
    [self _bn_listRows];
    NSUInteger n = _list.count;
    for (NSUInteger i = 0; i < n; i++)
        if (_list[i]->item == item) return (NSInteger)i;
    for (NSUInteger i = 0; i < n; i++)
        if ([[self itemAtRow:(NSInteger)i] isEqual:item]) return (NSInteger)i;
    return -1;
}
- (NSInteger)levelForRow:(NSInteger)row {
    BNOutlineRow *r = [self _bn_rowAt:row];
    return r ? r->level : -1;
}
- (NSInteger)levelForItem:(id)item { return [self levelForRow:[self rowForItem:item]]; }
- (id)parentForItem:(id)item {
    BNOutlineRow *r = [self _bn_rowAt:[self rowForItem:item]];
    return r ? r->parent : nil;
}
- (NSInteger)childIndexForItem:(id)item {
    BNOutlineRow *r = [self _bn_rowAt:[self rowForItem:item]];
    return r ? r->index : -1;
}
- (BOOL)isItemExpanded:(id)item { return item && [_expanded containsObject:item]; }

/* Lists the rows again, keeping the views and selection of the items that
 * stay. Item changes come here and not through -reloadData: subclasses
 * expand items from their own -reloadData. */
- (void)_bn_relist {
    NSArray<BNOutlineRow *> *old = _listed ? _list : @[];
    _listed = NO;
    [self _bn_listRows];
    CFMutableDictionaryRef now = CFDictionaryCreateMutable(NULL, 0, NULL, NULL);
    for (NSUInteger i = _list.count; i--;)
        if (_list[i]->item) CFDictionarySetValue(now, (__bridge void *)_list[i]->item, (void *)(i + 1));
    [self _bn_renumber:^NSInteger(NSInteger row) {
        if (row >= (NSInteger)old.count) return -1;
        return (NSInteger)(intptr_t)CFDictionaryGetValue(now, (__bridge void *)old[(NSUInteger)row]->item) - 1;
    } count:(NSInteger)_list.count];
    CFRelease(now);
    for (NSNumber *row in _rows) {
        NSTableRowView *rv = _rows[row];
        if ([rv->_disclosure isKindOfClass:[NSButton class]])
            ((NSButton *)rv->_disclosure).state = [self isItemExpanded:[self itemAtRow:row.integerValue]];
    }
    [self _bn_finishUpdate];
}
- (BOOL)_bn_delegateAllows:(SEL)q item:(id)item {
    id d = _delegate;
    return ![d respondsToSelector:q] || ((BOOL (*)(id, SEL, id, id))objc_msgSend)(d, q, self, item);
}
- (void)_bn_post:(NSString *)name method:(SEL)method item:(id)item {
    [self _bn_post:name method:method info:@{@"NSObject" : item}];
}
/* Adds what opened to "opened", innermost first. */
- (void)_bn_expand:(id)item children:(BOOL)children opened:(NSMutableArray *)opened {
    BOOL changed = NO;
    if (item && ![_expanded containsObject:item] && [self isExpandable:item] &&
        [self _bn_delegateAllows:@selector(outlineView:shouldExpandItem:) item:item]) {
        [self _bn_post:NSOutlineViewItemWillExpandNotification method:@selector(outlineViewItemWillExpand:) item:item];
        [_expanded addObject:item];
        changed = YES;
    }
    if (children)
        for (id c in [self _bn_childrenOf:item]) [self _bn_expand:c children:YES opened:opened];
    if (changed) [opened addObject:item];
}
- (void)expandItem:(id)item expandChildren:(BOOL)children {
    [self _bn_listRows];
    NSMutableArray *opened = [NSMutableArray array];
    [self _bn_expand:item children:children || !item opened:opened];
    if (!opened.count) return;
    [self _bn_relist];  /* observers find the new rows */
    for (id i in opened)
        [self _bn_post:NSOutlineViewItemDidExpandNotification method:@selector(outlineViewItemDidExpand:) item:i];
}
- (void)expandItem:(id)item { [self expandItem:item expandChildren:NO]; }
- (void)_bn_collapse:(id)item children:(BOOL)children closed:(NSMutableArray *)closed {
    if (children)
        for (id c in [self _bn_childrenOf:item]) [self _bn_collapse:c children:YES closed:closed];
    if (item && [_expanded containsObject:item] && [self _bn_delegateAllows:@selector(outlineView:shouldCollapseItem:) item:item]) {
        [self _bn_post:NSOutlineViewItemWillCollapseNotification method:@selector(outlineViewItemWillCollapse:) item:item];
        [_expanded removeObject:item];
        [closed addObject:item];
    }
}
- (void)collapseItem:(id)item collapseChildren:(BOOL)children {
    [self _bn_listRows];
    NSMutableArray *closed = [NSMutableArray array];
    [self _bn_collapse:item children:children || !item closed:closed];
    if (!closed.count) return;
    [self _bn_relist];
    for (id i in closed)
        [self _bn_post:NSOutlineViewItemDidCollapseNotification method:@selector(outlineViewItemDidCollapse:) item:i];
}
- (void)collapseItem:(id)item { [self collapseItem:item collapseChildren:NO]; }
- (void)reloadItem:(id)item reloadChildren:(BOOL)children {
    if (!item) {
        [self _bn_reload];
        return;
    }
    if (children) [self _bn_relist];
    NSInteger row = [self rowForItem:item];
    if (row < 0) return;
    NSInteger end = row + 1, level = [self levelForRow:row];
    while (children && end < self.numberOfRows && [self levelForRow:end] > level) end++;
    for (NSInteger i = row; i < end; i++) {
        NSTableRowView *rv = _rows[@(i)];
        if (!rv) continue;
        [_rows removeObjectForKey:@(i)];
        [self _bn_retire:rv row:i];
    }
    [self _bn_heightsChanged];
    if (!self.window) [self _bn_fillRows];
}
- (void)reloadItem:(id)item { [self reloadItem:item reloadChildren:NO]; }
- (void)insertItemsAtIndexes:(NSIndexSet *)i inParent:(id)parent withAnimation:(NSUInteger)a { [self _bn_relist]; }
- (void)removeItemsAtIndexes:(NSIndexSet *)i inParent:(id)parent withAnimation:(NSUInteger)a { [self _bn_relist]; }
- (void)moveItemAtIndex:(NSInteger)from inParent:(id)a toIndex:(NSInteger)to inParent:(id)b { [self _bn_relist]; }

/* ---- the triangles ---- */

- (BOOL)_bn_showsOutlineCell:(NSInteger)row {
    id item = [self itemAtRow:row];
    return item && [self isExpandable:item] && [self _bn_delegateAllows:@selector(outlineView:shouldShowOutlineCellForItem:) item:item];
}
- (CGFloat)_bn_indentOf:(NSInteger)row { return MAX(0, [self levelForRow:row]) * _indentationPerLevel; }
- (NSRect)frameOfOutlineCellAtRow:(NSInteger)row {
    if (![self _bn_showsOutlineCell:row]) return NSZeroRect;
    NSRect r = [self rectOfRow:row], c = [self rectOfColumn:[self _bn_outlineColumn]];
    CGFloat side = self._bn_sideInset, x = MAX(c.origin.x, side) + [self _bn_indentOf:row];
    if (side && [self _bn_isGroup:row]) x = NSMaxX(r) - side - 16;
    return NSMakeRect(x + 2, r.origin.y + floor((r.size.height - 14) / 2), 14, 14);
}
- (NSInteger)_bn_outlineColumn {
    NSUInteger i = self.outlineTableColumn ? [_columns indexOfObjectIdenticalTo:self.outlineTableColumn] : NSNotFound;
    return i == NSNotFound ? 0 : (NSInteger)i;
}
- (NSRect)frameOfCellAtColumn:(NSInteger)column row:(NSInteger)row {
    NSRect f = [super frameOfCellAtColumn:column row:row];
    if (NSIsEmptyRect(f) || (column >= 0 && column != [self _bn_outlineColumn])) return f;
    CGFloat in = [self _bn_indentOf:row] + (column < 0 && self._bn_isSourceList ? 0 : 16);
    f.origin.x += in;
    f.size.width = MAX(0, f.size.width - in);
    return f;
}
- (void)_bn_decorateRow:(NSTableRowView *)rv row:(NSInteger)row {
    if (![self _bn_showsOutlineCell:row]) return;
    NSButton *b = (NSButton *)[self makeViewWithIdentifier:NSOutlineViewDisclosureButtonKey owner:self];
    if (![b isKindOfClass:[NSButton class]]) b = [[BNDisclosureButton alloc] initWithFrame:NSZeroRect];
    b.target = self;
    b.action = @selector(_bn_toggleFrom:);
    b.state = [self isItemExpanded:[self itemAtRow:row]];
    rv->_disclosure = b;
    [rv addSubview:b];
}
- (void)_bn_placeRow:(NSTableRowView *)rv row:(NSInteger)row {
    [super _bn_placeRow:rv row:row];
    NSRect f = [self frameOfOutlineCellAtRow:row];
    f.origin.y -= rv.frame.origin.y;
    if (rv->_disclosure) rv->_disclosure.frame = f;
}
- (void)_bn_toggle:(NSInteger)row children:(BOOL)children {
    id item = [self itemAtRow:row];
    if (!item) return;
    if ([self isItemExpanded:item]) [self collapseItem:item collapseChildren:children];
    else [self expandItem:item expandChildren:children];
}
- (void)_bn_toggleFrom:(NSButton *)b {
    NSInteger row = [self rowForView:b];
    [self _bn_toggle:row children:([NSApp currentEvent].modifierFlags & NSEventModifierFlagOption) != 0];
    b.state = [self isItemExpanded:[self itemAtRow:[self rowForView:b]]];
    b.needsDisplay = YES;
}
- (BOOL)_bn_clickOutlineCellAt:(NSPoint)p row:(NSInteger)row {
    if (self._bn_isViewBased || row < 0 || !NSPointInRect(p, [self frameOfOutlineCellAtRow:row])) return NO;
    [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp untilDate:[NSDate distantFuture] inMode:NSEventTrackingRunLoopMode dequeue:YES];
    [self _bn_toggle:row children:NO];
    return YES;
}
- (void)drawRow:(NSInteger)row clipRect:(NSRect)clip {
    [super drawRow:row clipRect:clip];
    NSRect f = [self frameOfOutlineCellAtRow:row];
    if (NSIsEmptyRect(f)) return;
    CGFloat x = NSMidX(f), y = NSMidY(f);
    BOOL open = [self isItemExpanded:[self itemAtRow:row]];
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:open ? NSMakePoint(x - 4, y - 2) : NSMakePoint(x - 2, y - 4)];
    [p lineToPoint:open ? NSMakePoint(x, y + 2) : NSMakePoint(x + 2, y)];
    [p lineToPoint:open ? NSMakePoint(x + 4, y - 2) : NSMakePoint(x - 2, y + 4)];
    p.lineWidth = 1.5;
    [([self isRowSelected:row] && self._bn_isEmphasized ? [NSColor alternateSelectedControlTextColor] : [NSColor secondaryLabelColor]) setStroke];
    [p stroke];
}
- (void)keyDown:(NSEvent *)event {
    NSInteger row = self.selectedRow;
    BOOL option = (event.modifierFlags & NSEventModifierFlagOption) != 0;
    if (row >= 0 && (event.keyCode == 123 || event.keyCode == 124) &&
        !(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl))) {
        id item = [self itemAtRow:row], parent = [self parentForItem:item];
        if (event.keyCode == 124) {
            [self expandItem:item expandChildren:option];
        } else if ([self isItemExpanded:item]) {
            [self collapseItem:item collapseChildren:option];
        } else if (parent) {
            [self _bn_selectByUser:[NSIndexSet indexSetWithIndex:(NSUInteger)[self rowForItem:parent]]];
            [self scrollRowToVisible:self.selectedRow];
        }
        return;
    }
    [super keyDown:event];
}

/* ---- drag and drop ---- */

- (BOOL)_bn_write:(NSIndexSet *)rows to:(NSPasteboard *)pb {
    id ds = _dataSource;
    SEL q = @selector(outlineView:writeItems:toPasteboard:);
    return [ds respondsToSelector:q] && ((BOOL (*)(id, SEL, id, id, id))objc_msgSend)(ds, q, self, [self _bn_itemsAt:rows], pb);
}
- (NSArray *)_bn_itemsAt:(NSIndexSet *)rows {
    NSMutableArray *items = [NSMutableArray array];
    [rows enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        id item = [self itemAtRow:(NSInteger)i];
        if (item) [items addObject:item];
    }];
    return items;
}
- (void)setDropItem:(id)item dropChildIndex:(NSInteger)index {
    _dropItem = item;
    _dropChild = index;
    NSInteger row = item ? [self rowForItem:item] : -1;
    if (index == NSOutlineViewDropOnItemIndex) {
        [self setDropRow:row dropOperation:NSTableViewDropOn];
        return;
    }
    /* above that child, past what the ones before it have open */
    NSInteger level = row < 0 ? 0 : [self levelForRow:row] + 1, at = row + 1, seen = 0;
    for (; at < self.numberOfRows && [self levelForRow:at] >= level; at++)
        if ([self levelForRow:at] == level && seen++ == index) break;
    [self setDropRow:at dropOperation:NSTableViewDropAbove];
}
- (void)_bn_proposeDropAt:(NSPoint)p {
    [super _bn_proposeDropAt:p];
    NSInteger row = _dropRow;
    if (_dropOperation == NSTableViewDropOn) {
        _dropItem = [self itemAtRow:row];
        _dropChild = NSOutlineViewDropOnItemIndex;
        return;
    }
    BNOutlineRow *below = [self _bn_rowAt:row];
    _dropItem = below ? below->parent : nil;
    _dropChild = below ? below->index : [self numberOfChildrenOfItem:nil];
}
- (NSDragOperation)_bn_validateDrop:(id<NSDraggingInfo>)info {
    id ds = _dataSource;
    SEL q = @selector(outlineView:validateDrop:proposedItem:proposedChildIndex:);
    return [ds respondsToSelector:q] ? ((NSUInteger (*)(id, SEL, id, id, id, NSInteger))objc_msgSend)(ds, q, self, info, _dropItem, _dropChild)
                                     : NSDragOperationNone;
}
- (BOOL)_bn_acceptDrop:(id<NSDraggingInfo>)info {
    id ds = _dataSource;
    SEL q = @selector(outlineView:acceptDrop:item:childIndex:);
    BOOL ok = [ds respondsToSelector:q] && ((BOOL (*)(id, SEL, id, id, id, NSInteger))objc_msgSend)(ds, q, self, info, _dropItem, _dropChild);
    _dropItem = nil;
    return ok;
}
- (CGFloat)_bn_dropIndent { return _dropItem ? ([self levelForItem:_dropItem] + 1) * _indentationPerLevel : 0; }
@end
