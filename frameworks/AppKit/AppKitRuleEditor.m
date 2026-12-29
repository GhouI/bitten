/* NSRuleEditor: rows of pop-up menus, texts and views that a delegate
 * describes as a tree of criteria. A row's criteria are a path down that
 * tree; a level with several children is a pop-up of them. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitRuleEditorPrivate.h"

NSRuleEditorPredicatePartKey const NSRuleEditorPredicateLeftExpression = @"NSRuleEditorPredicateLeftExpression",
    NSRuleEditorPredicateRightExpression = @"NSRuleEditorPredicateRightExpression",
    NSRuleEditorPredicateComparisonModifier = @"NSRuleEditorPredicateComparisonModifier",
    NSRuleEditorPredicateOptions = @"NSRuleEditorPredicateOptions",
    NSRuleEditorPredicateOperatorType = @"NSRuleEditorPredicateOperatorType",
    NSRuleEditorPredicateCustomSelector = @"NSRuleEditorPredicateCustomSelector",
    NSRuleEditorPredicateCompoundType = @"NSRuleEditorPredicateCompoundType";

@interface NSColor (BittenStripes)
+ (NSArray<NSColor *> *)alternatingContentBackgroundColors;
@end

@implementation BNRuleRow
@end

@implementation NSRuleEditor {
    __weak id<NSRuleEditorDelegate> _delegate;
    NSMutableArray<BNRuleRow *> *_roots;
    NSMutableIndexSet *_selected;
    NSPredicate *_predicate;
    NSRuleEditorNestingMode _nesting;
    CGFloat _rowHeight;
    BOOL _editable, _canRemoveAll, _sizing;
    Class _rowClass;
}
@synthesize rowTypeKeyPath = _rowTypeKeyPath, subrowsKeyPath = _subrowsKeyPath, criteriaKeyPath = _criteriaKeyPath,
            displayValuesKeyPath = _displayValuesKeyPath;

- (void)_bn_start {
    _roots = [NSMutableArray array];
    _selected = [NSMutableIndexSet indexSet];
    _nesting = NSRuleEditorNestingModeCompound;
    _rowHeight = 25;
    _editable = _canRemoveAll = YES;
    _rowClass = [NSMutableDictionary class];
    _rowTypeKeyPath = @"rowType";
    _subrowsKeyPath = @"subrows";
    _criteriaKeyPath = @"criteria";
    _displayValuesKeyPath = @"displayValues";
}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) [self _bn_start];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    /* The holder of the nib's own (never any) rows. */
    for (NSView *v in [self.subviews copy]) [v removeFromSuperview];
    if ([c containsValueForKey:@"NSRuleEditorSliceHeight"]) _rowHeight = [c decodeDoubleForKey:@"NSRuleEditorSliceHeight"];
    if ([c containsValueForKey:@"NSRuleEditorEditable"]) _editable = [c decodeBoolForKey:@"NSRuleEditorEditable"];
    if ([c containsValueForKey:@"NSRuleEditorNestingMode"]) _nesting = (NSRuleEditorNestingMode)[c decodeIntegerForKey:@"NSRuleEditorNestingMode"];
    if ([c containsValueForKey:@"NSRuleEditorDisallowEmpty"]) _canRemoveAll = ![c decodeBoolForKey:@"NSRuleEditorDisallowEmpty"];
    NSString *s;
    if ([(s = [c decodeObjectForKey:@"NSRuleEditorRowTypeKeyPath"]) isKindOfClass:[NSString class]]) _rowTypeKeyPath = [s copy];
    if ([(s = [c decodeObjectForKey:@"NSRuleEditorSubrowsArrayKeyPath"]) isKindOfClass:[NSString class]]) _subrowsKeyPath = [s copy];
    if ([(s = [c decodeObjectForKey:@"NSRuleEditorItemsKeyPath"]) isKindOfClass:[NSString class]]) _criteriaKeyPath = [s copy];
    if ([(s = [c decodeObjectForKey:@"NSRuleEditorValuesKeyPath"]) isKindOfClass:[NSString class]]) _displayValuesKeyPath = [s copy];
    if ([(s = [c decodeObjectForKey:@"NSRuleEditorRowClass"]) isKindOfClass:[NSString class]])
        _rowClass = NSClassFromString(s) ?: _rowClass;
    id delegate = [c decodeObjectForKey:@"NSRuleEditorDelegate"];
    if (delegate) self.delegate = delegate;
    return self;
}

- (BOOL)isFlipped { return YES; }
- (id<NSRuleEditorDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSRuleEditorDelegate>)d {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (_delegate) [center removeObserver:_delegate name:NSRuleEditorRowsDidChangeNotification object:self];
    _delegate = d;
    if ([d respondsToSelector:@selector(ruleEditorRowsDidChange:)])
        [center addObserver:d selector:@selector(ruleEditorRowsDidChange:) name:NSRuleEditorRowsDidChangeNotification object:self];
}
- (void)dealloc {
    if (_delegate) [NSNotificationCenter.defaultCenter removeObserver:_delegate name:NSRuleEditorRowsDidChangeNotification object:self];
}
- (NSRuleEditorNestingMode)nestingMode { return _nesting; }
- (void)setNestingMode:(NSRuleEditorNestingMode)m {
    _nesting = m;
    [self _bn_showRows];
}
- (CGFloat)rowHeight { return _rowHeight; }
- (void)setRowHeight:(CGFloat)h {
    _rowHeight = h;
    [self _bn_showRows];
}
- (BOOL)isEditable { return _editable; }
- (void)setEditable:(BOOL)b {
    _editable = b;
    [self _bn_showRows];
}
- (BOOL)canRemoveAllRows { return _canRemoveAll; }
- (void)setCanRemoveAllRows:(BOOL)b {
    _canRemoveAll = b;
    [self _bn_showRows];
}
- (Class)rowClass { return _rowClass; }
- (void)setRowClass:(Class)c { _rowClass = c; }

/* ---- the rows, as they are shown from the top ---- */

static void collect(NSArray<BNRuleRow *> *from, NSMutableArray<BNRuleRow *> *into) {
    for (BNRuleRow *r in from) {
        [into addObject:r];
        collect(r->children, into);
    }
}
- (NSMutableArray<BNRuleRow *> *)_bn_roots { return _roots; }
- (NSArray<BNRuleRow *> *)_bn_rows {
    NSMutableArray *all = [NSMutableArray array];
    collect(_roots, all);
    return all;
}
- (BNRuleRow *)_bn_rowAt:(NSInteger)i {
    NSArray<BNRuleRow *> *all = self._bn_rows;
    if (i < 0 || i >= (NSInteger)all.count)
        [NSException raise:NSRangeException format:@"Row %ld of a rule editor with %lu", (long)i, (unsigned long)all.count];
    return all[(NSUInteger)i];
}
- (NSInteger)numberOfRows { return (NSInteger)self._bn_rows.count; }
/* -1 stands for the editor itself. */
- (NSIndexSet *)subrowIndexesForRow:(NSInteger)i {
    NSArray *all = self._bn_rows;
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (BNRuleRow *r in i < 0 ? _roots : [self _bn_rowAt:i]->children) [set addIndex:[all indexOfObjectIdenticalTo:r]];
    return set;
}
- (NSInteger)parentRowForRow:(NSInteger)i {
    BNRuleRow *p = [self _bn_rowAt:i]->parent;
    return p ? (NSInteger)[self._bn_rows indexOfObjectIdenticalTo:p] : -1;
}
- (NSRuleEditorRowType)rowTypeForRow:(NSInteger)i { return [self _bn_rowAt:i]->type; }
- (NSArray *)criteriaForRow:(NSInteger)i { return [self _bn_rowAt:i]->criteria ?: @[]; }
- (NSArray *)displayValuesForRow:(NSInteger)i { return [self _bn_rowAt:i]->values ?: @[]; }
- (NSInteger)rowForDisplayValue:(id)value {
    NSArray<BNRuleRow *> *all = self._bn_rows;
    for (NSUInteger i = 0; i < all.count; i++)
        if ([all[i]->values containsObject:value]) return (NSInteger)i;
    return -1;
}
- (NSIndexSet *)selectedRowIndexes { return [_selected copy]; }
- (void)selectRowIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend {
    if (!extend) [_selected removeAllIndexes];
    [_selected addIndexes:indexes];
    self.needsDisplay = YES;
}

- (void)_bn_storeSubrowsOf:(BNRuleRow *)row {
    if (!row) return;
    NSMutableArray *objects = [NSMutableArray array];
    for (BNRuleRow *r in row->children) [objects addObject:r->object];
    [row->object setValue:objects forKeyPath:_subrowsKeyPath];
}
- (void)_bn_setCriteria:(NSArray *)criteria values:(NSArray *)values of:(BNRuleRow *)row {
    row->criteria = [criteria copy];
    row->values = [values copy];
    [row->object setValue:row->criteria forKeyPath:_criteriaKeyPath];
    [row->object setValue:row->values forKeyPath:_displayValuesKeyPath];
}
- (void)insertRowAtIndex:(NSInteger)i withType:(NSRuleEditorRowType)type asSubrowOfRow:(NSInteger)parent animate:(BOOL)animate {
    BNRuleRow *over = parent < 0 ? nil : [self _bn_rowAt:parent], *row = [BNRuleRow new];
    if (over && over->type != NSRuleEditorRowTypeCompound)
        [NSException raise:NSInvalidArgumentException format:@"Row %ld is not a compound row", (long)parent];
    NSArray *all = self._bn_rows;
    if (i < 0 || i > (NSInteger)all.count || (over && i <= parent))
        [NSException raise:NSInvalidArgumentException format:@"A row cannot be put at %ld", (long)i];
    row->object = [_rowClass new];
    row->parent = over;
    row->children = [NSMutableArray array];
    row->type = type;
    [row->object setValue:@(type) forKeyPath:_rowTypeKeyPath];
    [row->object setValue:[NSMutableArray array] forKeyPath:_subrowsKeyPath];
    NSMutableArray<BNRuleRow *> *beside = over ? over->children : _roots;
    NSUInteger at = 0;
    while (at < beside.count && (NSInteger)[all indexOfObjectIdenticalTo:beside[at]] < i) at++;
    [beside insertObject:row atIndex:at];
    [self _bn_storeSubrowsOf:over];
    [self _bn_fill:row];
    [_selected shiftIndexesStartingAtIndex:(NSUInteger)i by:1];
    [self _bn_changed:YES byUser:NO];
}
- (void)removeRowAtIndex:(NSInteger)i { [self removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:(NSUInteger)i] includeSubrows:NO]; }
/* What was below a removed row takes its place, unless it goes too. */
- (void)removeRowsAtIndexes:(NSIndexSet *)indexes includeSubrows:(BOOL)subrows {
    NSArray<BNRuleRow *> *all = self._bn_rows;
    if (!indexes.count) return;
    if (indexes.lastIndex >= all.count)
        [NSException raise:NSRangeException format:@"Row %lu of a rule editor with %lu", (unsigned long)indexes.lastIndex, (unsigned long)all.count];
    for (NSUInteger i = indexes.lastIndex; i != NSNotFound; i = [indexes indexLessThanIndex:i]) {
        BNRuleRow *row = all[i];
        NSMutableArray<BNRuleRow *> *beside = row->parent ? row->parent->children : _roots;
        NSUInteger at = [beside indexOfObjectIdenticalTo:row];
        if (at == NSNotFound) continue;
        [beside removeObjectAtIndex:at];
        if (!subrows)
            for (BNRuleRow *child in row->children) {
                child->parent = row->parent;
                [beside insertObject:child atIndex:at++];
            }
        [self _bn_storeSubrowsOf:row->parent];
    }
    [_selected removeAllIndexes];
    [self _bn_changed:YES byUser:NO];
}
- (void)setCriteria:(NSArray *)criteria andDisplayValues:(NSArray *)values forRowAtIndex:(NSInteger)i {
    [self _bn_setCriteria:criteria values:values of:[self _bn_rowAt:i]];
    [self _bn_changed:NO byUser:NO];
}
/* Below the selected row, or at the end; what a list may hold decides what
 * the first row is. */
- (void)addRow:(id)sender {
    NSInteger n = self.numberOfRows;
    BOOL compound = _nesting == NSRuleEditorNestingModeCompound || _nesting == NSRuleEditorNestingModeSimple;
    if (!n) return [self insertRowAtIndex:0 withType:compound ? NSRuleEditorRowTypeCompound : NSRuleEditorRowTypeSimple asSubrowOfRow:-1 animate:YES];
    if (_nesting == NSRuleEditorNestingModeSingle) return;
    NSInteger after = _selected.count && _selected.lastIndex < (NSUInteger)n ? (NSInteger)_selected.lastIndex : n - 1;
    [self _bn_insertAfter:[self _bn_rowAt:after] type:NSRuleEditorRowTypeSimple];
}
- (void)_bn_insertAfter:(BNRuleRow *)row type:(NSRuleEditorRowType)type {
    NSArray<BNRuleRow *> *all = self._bn_rows;
    NSInteger at = (NSInteger)[all indexOfObjectIdenticalTo:row];
    if (row->type == NSRuleEditorRowTypeCompound) return [self insertRowAtIndex:at + 1 withType:type asSubrowOfRow:at animate:YES];
    [self insertRowAtIndex:at + 1 withType:type asSubrowOfRow:row->parent ? (NSInteger)[all indexOfObjectIdenticalTo:row->parent] : -1 animate:YES];
}

/* ---- criteria ---- */

static NSInteger children_of(NSRuleEditor *e, id criterion, NSRuleEditorRowType type) {
    return [e.delegate ruleEditor:e numberOfChildrenForCriterion:criterion withRowType:type];
}
/* Goes on down the first children from where the row's path ends. */
- (void)_bn_extend:(NSArray *)criteria values:(NSArray *)values of:(BNRuleRow *)row {
    NSMutableArray *path = [criteria mutableCopy] ?: [NSMutableArray array], *shown = [values mutableCopy] ?: [NSMutableArray array];
    NSInteger index = (NSInteger)[self._bn_rows indexOfObjectIdenticalTo:row];
    id<NSRuleEditorDelegate> d = _delegate;
    while (d && path.count < 64 && children_of(self, path.lastObject, row->type) > 0) {
        id next = [d ruleEditor:self child:0 forCriterion:path.lastObject withRowType:row->type];
        id value = [d ruleEditor:self displayValueForCriterion:next inRow:index];
        if (!next || !value) break;
        [path addObject:next];
        [shown addObject:value];
    }
    [self _bn_setCriteria:path values:shown of:row];
}
- (void)_bn_fill:(BNRuleRow *)row { [self _bn_extend:nil values:nil of:row]; }
/* Keeps what of each row the delegate still has. */
- (void)reloadCriteria {
    for (BNRuleRow *row in self._bn_rows) {
        NSMutableArray *path = [NSMutableArray array], *shown = [NSMutableArray array];
        for (NSUInteger i = 0; i < row->criteria.count; i++) {
            BOOL found = NO;
            for (NSInteger k = 0, n = children_of(self, path.lastObject, row->type); k < n && !found; k++)
                found = [[_delegate ruleEditor:self child:k forCriterion:path.lastObject withRowType:row->type] isEqual:row->criteria[i]];
            if (!found) break;
            [path addObject:row->criteria[i]];
            [shown addObject:row->values[i]];
        }
        [self _bn_extend:path values:shown of:row];
    }
    [self _bn_changed:NO byUser:NO];
}
- (void)_bn_chose:(NSPopUpButton *)menu {
    NSArray *chosen = menu.selectedItem.representedObject; /* the level, and the criterion there */
    if (![chosen isKindOfClass:[NSArray class]]) return;
    NSUInteger level = [chosen[0] unsignedIntegerValue];
    for (BNRuleRow *row in self._bn_rows) {
        if (![row->views containsObject:menu]) continue;
        if ([row->criteria[level] isEqual:chosen[1]]) return;
        NSArray *path = [[row->criteria subarrayWithRange:NSMakeRange(0, level)] arrayByAddingObject:chosen[1]];
        id value = [_delegate ruleEditor:self displayValueForCriterion:chosen[1] inRow:(NSInteger)[self._bn_rows indexOfObjectIdenticalTo:row]];
        [self _bn_extend:path values:[[row->values subarrayWithRange:NSMakeRange(0, level)] arrayByAddingObject:value ?: @""] of:row];
        [self _bn_changed:NO byUser:YES];
        return;
    }
}
static NSTextField *label(NSString *s) {
    NSTextField *t = [NSTextField labelWithString:s];
    t.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    [t sizeToFit];
    return t;
}
- (NSArray<NSView *> *)_bn_viewsFor:(BNRuleRow *)row {
    NSMutableArray *views = [NSMutableArray array];
    NSInteger index = (NSInteger)[self._bn_rows indexOfObjectIdenticalTo:row];
    for (NSUInteger i = 0; i < row->values.count; i++) {
        id value = row->values[i], above = i ? row->criteria[i - 1] : nil;
        NSInteger n = _delegate ? children_of(self, above, row->type) : 0;
        if ([value isKindOfClass:[NSView class]]) {
            [views addObject:value];
            continue;
        }
        if (n < 2) {
            [views addObject:label([value isKindOfClass:[NSMenuItem class]] ? [value title] : [value description])];
            continue;
        }
        NSPopUpButton *menu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 19) pullsDown:NO];
        menu.controlSize = NSControlSizeSmall;
        menu.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        menu.target = self;
        menu.action = @selector(_bn_chose:);
        for (NSInteger k = 0; k < n; k++) {
            id criterion = [_delegate ruleEditor:self child:k forCriterion:above withRowType:row->type];
            BOOL current = [criterion isEqual:row->criteria[i]];
            id shown = current ? value : [_delegate ruleEditor:self displayValueForCriterion:criterion inRow:index];
            NSMenuItem *item = [shown isKindOfClass:[NSMenuItem class]] ? [shown copy]
                               : [[NSMenuItem alloc] initWithTitle:[shown isKindOfClass:[NSView class]] ? @"" : [shown description] ?: @""
                                                            action:NULL keyEquivalent:@""];
            if (!item.isSeparatorItem) item.representedObject = @[ @(i), criterion ];
            [menu.menu addItem:item];
            if (current) [menu selectItem:item];
        }
        [menu sizeToFit];
        [views addObject:menu];
    }
    return views;
}

/* ---- predicates ---- */

static NSPredicate *join(id type, NSArray *parts) {
    return [[NSCompoundPredicate alloc] initWithType:(NSCompoundPredicateType)[type unsignedIntegerValue] subpredicates:parts];
}
- (NSArray<NSPredicate *> *)_bn_subpredicatesOf:(BNRuleRow *)row {
    NSMutableArray *parts = [NSMutableArray array];
    for (BNRuleRow *child in row->children) {
        NSPredicate *p = [self _bn_predicateFor:child];
        if (p) [parts addObject:p];
    }
    return parts;
}
- (NSPredicate *)_bn_predicateFor:(BNRuleRow *)row {
    id<NSRuleEditorDelegate> d = _delegate;
    if (![d respondsToSelector:@selector(ruleEditor:predicatePartsForCriterion:withDisplayValue:inRow:)]) return nil;
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    NSInteger index = (NSInteger)[self._bn_rows indexOfObjectIdenticalTo:row];
    for (NSUInteger i = 0; i < row->criteria.count; i++) {
        NSDictionary *part = [d ruleEditor:self predicatePartsForCriterion:row->criteria[i] withDisplayValue:row->values[i] inRow:index];
        if (part) [all addEntriesFromDictionary:part];
    }
    if (row->type == NSRuleEditorRowTypeCompound)
        return all[NSRuleEditorPredicateCompoundType] ? join(all[NSRuleEditorPredicateCompoundType], [self _bn_subpredicatesOf:row]) : nil;
    NSExpression *left = all[NSRuleEditorPredicateLeftExpression], *right = all[NSRuleEditorPredicateRightExpression];
    NSString *selector = all[NSRuleEditorPredicateCustomSelector];
    if (!left || !right) return nil;
    if (selector) return [NSComparisonPredicate predicateWithLeftExpression:left rightExpression:right customSelector:NSSelectorFromString(selector)];
    if (!all[NSRuleEditorPredicateOperatorType]) return nil;
    return [NSComparisonPredicate predicateWithLeftExpression:left rightExpression:right
                                                     modifier:[all[NSRuleEditorPredicateComparisonModifier] unsignedIntegerValue]
                                                         type:[all[NSRuleEditorPredicateOperatorType] unsignedIntegerValue]
                                                      options:[all[NSRuleEditorPredicateOptions] unsignedIntegerValue]];
}
- (NSPredicate *)predicateForRow:(NSInteger)i { return [self _bn_predicateFor:[self _bn_rowAt:i]]; }
/* Several rows at the top must all hold. */
- (NSPredicate *)_bn_compute {
    NSMutableArray *parts = [NSMutableArray array];
    for (BNRuleRow *row in _roots) {
        NSPredicate *p = [self _bn_predicateFor:row];
        if (p) [parts addObject:p];
    }
    return parts.count > 1 ? [NSCompoundPredicate andPredicateWithSubpredicates:parts] : parts.firstObject;
}
- (void)reloadPredicate {
    [self willChangeValueForKey:@"predicate"];
    _predicate = [self _bn_compute];
    [self didChangeValueForKey:@"predicate"];
}
- (NSPredicate *)predicate { return _predicate; }
- (void)_bn_changed:(BOOL)rows byUser:(BOOL)user {
    [self _bn_showRows];
    [self reloadPredicate];
    if (rows) [NSNotificationCenter.defaultCenter postNotificationName:NSRuleEditorRowsDidChangeNotification object:self];
    if (user) [self sendAction:self.action to:self.target];
}

/* ---- on screen ---- */

- (NSButton *)_bn_button:(NSString *)image action:(SEL)action {
    NSButton *b = [NSButton buttonWithImage:[NSImage imageNamed:image] target:self action:action];
    b.bezelStyle = NSBezelStyleRoundRect;
    b.controlSize = NSControlSizeSmall;
    return b;
}
- (void)_bn_showRows {
    NSMutableSet *kept = [NSMutableSet set];
    for (BNRuleRow *row in self._bn_rows) {
        row->views = [self _bn_viewsFor:row];
        if (!row->remove) row->remove = [self _bn_button:@"NSRemoveTemplate" action:@selector(_bn_pressedRemove:)];
        if (!row->add) row->add = [self _bn_button:@"NSAddTemplate" action:@selector(_bn_pressedAdd:)];
        for (NSView *v in row->views) {
            if ([v isKindOfClass:[NSControl class]]) ((NSControl *)v).enabled = _editable;
            [kept addObject:v];
        }
        BOOL alone = _nesting == NSRuleEditorNestingModeSingle, top = !row->parent, many = _roots.count > 1;
        row->add.hidden = !_editable || alone;
        row->remove.hidden = !_editable || alone;
        row->remove.enabled = many || _canRemoveAll || !top;
        [kept addObject:row->add];
        [kept addObject:row->remove];
    }
    for (NSView *v in [self.subviews copy])
        if (![kept containsObject:v]) [v removeFromSuperview];
    for (NSView *v in kept)
        if (v.superview != self) [self addSubview:v];
    [self _bn_fit];
    [self invalidateIntrinsicContentSize];
    [self _bn_place];
    self.needsDisplay = YES;
}
/* In a scroll view the editor is as tall as its rows, or as what shows it. */
- (void)_bn_fit {
    NSScrollView *scroll = self.enclosingScrollView;
    if (!scroll || scroll.documentView != self || _sizing) return;
    _sizing = YES;
    CGFloat h = MAX(ceil(self.numberOfRows * _rowHeight), scroll.contentSize.height);
    if (h != self.frame.size.height) [self setFrameSize:NSMakeSize(self.frame.size.width, h)];
    _sizing = NO;
}
- (void)_bn_place {
    NSArray<BNRuleRow *> *all = self._bn_rows;
    CGFloat right = self.bounds.size.width - 8;
    for (NSUInteger i = 0; i < all.count; i++) {
        BNRuleRow *row = all[i];
        CGFloat top = i * _rowHeight, x = 7;
        for (BNRuleRow *up = row->parent; up; up = up->parent) x += 30;
        CGFloat most = row->add.isHidden ? right : right - 56;
        for (NSView *v in row->views) {
            NSSize s = v.frame.size;
            if (s.width <= 0 || s.height <= 0) s = v.fittingSize;
            CGFloat w = v == row->views.lastObject && ![v isKindOfClass:[NSPopUpButton class]] ? MIN(MAX(s.width, 0), MAX(20, most - x)) : s.width;
            v.frame = NSMakeRect(x, top + floor((_rowHeight - s.height) / 2), w, s.height);
            x += w + 6;
        }
        CGFloat y = top + floor((_rowHeight - 18) / 2);
        row->remove.frame = NSMakeRect(right - 50, y, 22, 18);
        row->add.frame = NSMakeRect(right - 24, y, 22, 18);
    }
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self _bn_fit];
    [self _bn_place];
}
- (void)viewDidMoveToSuperview {
    [super viewDidMoveToSuperview];
    [self _bn_fit];
}
- (NSSize)intrinsicContentSize { return NSMakeSize(NSViewNoIntrinsicMetric, ceil(self.numberOfRows * _rowHeight)); }
- (void)drawRect:(NSRect)dirty {
    NSArray *stripes = NSColor.alternatingContentBackgroundColors;
    NSInteger n = self.numberOfRows;
    for (NSInteger i = 0; i < n; i++) {
        NSRect r = NSMakeRect(0, i * _rowHeight, self.bounds.size.width, _rowHeight);
        [([_selected containsIndex:(NSUInteger)i] ? NSColor.selectedContentBackgroundColor : stripes[(NSUInteger)i % stripes.count]) setFill];
        NSRectFill(r);
        [NSColor.separatorColor setFill];
        NSRectFillUsingOperation(NSMakeRect(0, NSMaxY(r) - 1, r.size.width, 1), NSCompositingOperationSourceOver);
    }
}
- (void)mouseDown:(NSEvent *)event {
    NSInteger i = (NSInteger)floor([self convertPoint:event.locationInWindow fromView:nil].y / _rowHeight);
    NSIndexSet *hit = i >= 0 && i < self.numberOfRows ? [NSIndexSet indexSetWithIndex:(NSUInteger)i] : [NSIndexSet indexSet];
    [self selectRowIndexes:hit byExtendingSelection:(event.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagCommand)) != 0];
}
- (void)_bn_pressedAdd:(NSButton *)sender {
    for (BNRuleRow *row in self._bn_rows) {
        if (row->add != sender) continue;
        /* With Option, a group. */
        BOOL group = _nesting == NSRuleEditorNestingModeCompound && (NSEvent.modifierFlags & NSEventModifierFlagOption);
        [self _bn_insertAfter:row type:group ? NSRuleEditorRowTypeCompound : NSRuleEditorRowTypeSimple];
        [self sendAction:self.action to:self.target];
        return;
    }
}
- (void)_bn_pressedRemove:(NSButton *)sender {
    NSArray<BNRuleRow *> *all = self._bn_rows;
    for (NSUInteger i = 0; i < all.count; i++) {
        if (all[i]->remove != sender) continue;
        [self removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:i] includeSubrows:YES];
        [self sendAction:self.action to:self.target];
        return;
    }
}
@end
