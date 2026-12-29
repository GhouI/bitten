/* NSPredicateEditor: a rule editor whose rows are row templates, and whose
 * value is a predicate. The first menu of a row offers what every template
 * of the row's kind has first; choosing another template's item makes the row
 * that template's. */
#import <AppKit/AppKit.h>
#import "AppKitAssociated.h"
#import "AppKitRuleEditorPrivate.h"

static const char kFrom; /* on an item of the first menu: the template, and the item of it, it stands for */

@implementation NSPredicateEditor {
    NSArray<NSPredicateEditorRowTemplate *> *_templates;
    NSPredicate *_shown; /* what no template shows is kept as it was given */
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _templates = @[ [[NSPredicateEditorRowTemplate alloc] initWithCompoundTypes:@[ @(NSAndPredicateType), @(NSOrPredicateType) ]] ];
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSArray *templates = [c decodeObjectForKey:@"NSPredicateTemplates"];
    if ([templates isKindOfClass:[NSArray class]]) _templates = [templates copy];
    NSPredicate *p = [c decodeObjectForKey:@"NSPredicateEditorPredicate"];
    if ([p isKindOfClass:[NSPredicate class]]) self.objectValue = p;
    return self;
}
- (NSArray<NSPredicateEditorRowTemplate *> *)rowTemplates { return _templates; }
- (void)setRowTemplates:(NSArray<NSPredicateEditorRowTemplate *> *)t {
    NSPredicate *p = self.predicate;
    _templates = [t copy];
    self.objectValue = p;
}
static NSRuleEditorRowType kind(NSPredicateEditorRowTemplate *t) {
    return t.compoundTypes ? NSRuleEditorRowTypeCompound : NSRuleEditorRowTypeSimple;
}

/* ---- a row's template ---- */

- (void)_bn_give:(BNRuleRow *)row template:(NSPredicateEditorRowTemplate *)t {
    row->made = t;
    NSArray<NSView *> *views = t.templateViews;
    for (NSView *v in views) {
        if (![v isKindOfClass:[NSControl class]]) continue;
        ((NSControl *)v).target = self;
        ((NSControl *)v).action = @selector(_bn_edited:);
    }
    if ([views.firstObject isKindOfClass:[NSPopUpButton class]]) [self _bn_offerAll:(NSPopUpButton *)views[0] of:t kind:row->type];
    [self _bn_note:row];
}
/* Adds the other templates' first items to a row's first menu. */
- (void)_bn_offerAll:(NSPopUpButton *)menu of:(NSPredicateEditorRowTemplate *)own kind:(NSRuleEditorRowType)type {
    NSMutableSet *titles = [NSMutableSet setWithArray:menu.itemTitles];
    for (NSPredicateEditorRowTemplate *t in _templates) {
        NSPopUpButton *first = (NSPopUpButton *)t.templateViews.firstObject;
        if (kind(t) != type || ![first isKindOfClass:[NSPopUpButton class]]) continue;
        for (NSMenuItem *i in first.itemArray) {
            if (i.isSeparatorItem || [titles containsObject:i.title]) continue;
            NSMenuItem *copy = [i copy];
            set_assoc(copy, &kFrom, @[ t, i ]);
            [menu.menu addItem:copy];
            [titles addObject:i.title];
        }
    }
    [menu sizeToFit];
}
/* What the program sees of a row: its menus' chosen items and its views. */
- (void)_bn_note:(BNRuleRow *)row {
    NSMutableArray *shown = [NSMutableArray array];
    for (NSView *v in row->made.templateViews) {
        NSMenuItem *i = [v isKindOfClass:[NSPopUpButton class]] ? ((NSPopUpButton *)v).selectedItem : nil;
        [shown addObject:i ? (id)i.title : v];
    }
    [self _bn_setCriteria:shown values:shown of:row];
}
- (void)_bn_fill:(BNRuleRow *)row {
    for (NSPredicateEditorRowTemplate *t in _templates)
        if (kind(t) == row->type) return [self _bn_give:row template:[t copy]];
}
- (NSArray<NSView *> *)_bn_viewsFor:(BNRuleRow *)row { return row->made.templateViews ?: @[]; }
- (NSPredicate *)_bn_predicateFor:(BNRuleRow *)row {
    NSMutableArray *parts = [NSMutableArray array];
    for (BNRuleRow *child in row->children) {
        NSPredicate *p = [self _bn_predicateFor:child];
        if (p) [parts addObject:p];
    }
    return [row->made predicateWithSubpredicates:parts];
}
- (void)_bn_edited:(NSControl *)sender {
    for (BNRuleRow *row in self._bn_rows) {
        NSUInteger at = [row->made.templateViews indexOfObjectIdenticalTo:sender];
        if (!row->made || at == NSNotFound) continue;
        NSArray *from = at == 0 && [sender isKindOfClass:[NSPopUpButton class]] ? assoc(((NSPopUpButton *)sender).selectedItem, &kFrom) : nil;
        if (from) {
            NSPredicateEditorRowTemplate *t = [from[0] copy];
            NSString *title = [from[1] title];
            NSPopUpButton *first = (NSPopUpButton *)t.templateViews.firstObject;
            [first selectItemAtIndex:(NSInteger)[first.itemTitles indexOfObject:title]];
            [self _bn_give:row template:t];
        } else [self _bn_note:row];
        _shown = nil;
        [self _bn_changed:NO byUser:YES];
        return;
    }
}

/* ---- the value ---- */

- (NSPredicateEditorRowTemplate *)_bn_templateFor:(NSPredicate *)p {
    NSPredicateEditorRowTemplate *best = nil;
    double most = 0;
    for (NSPredicateEditorRowTemplate *t in _templates) {
        double m = [t matchForPredicate:p];
        if (m > most) best = t, most = m;
    }
    return best;
}
- (BNRuleRow *)_bn_rowFor:(NSPredicate *)p under:(BNRuleRow *)parent {
    NSPredicateEditorRowTemplate *t = [self _bn_templateFor:p];
    if (!t) return nil;
    BNRuleRow *row = [BNRuleRow new];
    row->object = [self.rowClass new];
    row->parent = parent;
    row->children = [NSMutableArray array];
    row->type = kind(t);
    [row->object setValue:@(row->type) forKeyPath:self.rowTypeKeyPath];
    NSPredicateEditorRowTemplate *own = [t copy];
    [own setPredicate:p];
    [self _bn_give:row template:own];
    NSMutableArray *objects = [NSMutableArray array];
    for (NSPredicate *part in [t displayableSubpredicatesOfPredicate:p]) {
        BNRuleRow *child = [self _bn_rowFor:part under:row];
        if (!child) continue;
        [row->children addObject:child];
        [objects addObject:child->object];
    }
    [row->object setValue:objects forKeyPath:self.subrowsKeyPath];
    return row;
}
- (id)objectValue { return self.predicate; }
- (void)setObjectValue:(id)p {
    if (p && ![p isKindOfClass:[NSPredicate class]]) return;
    /* A single comparison goes under "All", where rows can be added to it. */
    if ([p isKindOfClass:[NSComparisonPredicate class]] && self.nestingMode != NSRuleEditorNestingModeSingle &&
        self.nestingMode != NSRuleEditorNestingModeList) {
        NSPredicate *all = [NSCompoundPredicate andPredicateWithSubpredicates:@[ p ]];
        if ([self _bn_templateFor:all]) p = all;
    }
    BNRuleRow *row = p ? [self _bn_rowFor:p under:nil] : nil;
    [self._bn_roots removeAllObjects];
    if (row) [self._bn_roots addObject:row];
    _shown = p && !row ? p : nil;
    [self selectRowIndexes:[NSIndexSet indexSet] byExtendingSelection:NO];
    [self _bn_changed:YES byUser:NO];
}
- (NSPredicate *)predicate {
    return self._bn_roots.count ? [self _bn_compute] : _shown; /* a text's end of editing need not have told us */
}
- (void)insertRowAtIndex:(NSInteger)i withType:(NSRuleEditorRowType)type asSubrowOfRow:(NSInteger)parent animate:(BOOL)animate {
    _shown = nil;
    [super insertRowAtIndex:i withType:type asSubrowOfRow:parent animate:animate];
}
@end
