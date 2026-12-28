/* Auto Layout: constraints, anchors and layout guides, and what views know of
 * them. AppKitLayoutPass.m solves them. */
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdarg.h>
#import "AppKitLayoutPrivate.h"
#import "AppKitAssociated.h"

const char bn_constraints_key, bn_safe_guide_key, bn_margins_guide_key;
static const char kGuides;
/* Views whose constraints need updating, by address (a set rather than a
 * flag on each view, so a pass with none flagged need not visit the tree). */
static CFMutableSetRef flagged;
/* Views that hold constraints or make their own (stack views), by
 * address. Each pass runs as views are drawn; with none of these there is
 * nothing to solve, and the tree is not searched for constraints. */
CFMutableSetRef bn_layout_sources;
void bn_layout_note_source(NSView *v) {
    if (!bn_layout_sources) bn_layout_sources = CFSetCreateMutable(NULL, 0, NULL);
    CFSetAddValue(bn_layout_sources, (__bridge void *)v);
}
void bn_layout_view_freed(NSView *v) {
    if (flagged) CFSetRemoveValue(flagged, (__bridge void *)v);
    if (bn_layout_sources) CFSetRemoveValue(bn_layout_sources, (__bridge void *)v);
}

/* ---- anchors ---- */

@implementation NSLayoutAnchor
+ (instancetype)_bn_anchor:(id)item attribute:(NSLayoutAttribute)a {
    NSLayoutAnchor *x = [self new];
    x->_item = item;
    x->_attr = a;
    return x;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (id)item { return _item; }
- (NSLayoutAttribute)_bn_attribute { return _attr; }
- (NSString *)name {
    static NSArray *names;
    if (!names) names = @[@"none", @"left", @"right", @"top", @"bottom", @"leading", @"trailing", @"width",
                          @"height", @"centerX", @"centerY", @"lastBaseline", @"firstBaseline"];
    return _attr >= 0 && (NSUInteger)_attr < names.count ? names[_attr] : @"offset";
}
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[NSLayoutAnchor class]]) return NO;
    NSLayoutAnchor *a = o;
    return a->_item == _item && a->_attr == _attr && a->_from == _from && a->_to == _to;
}
- (NSUInteger)hash { return (NSUInteger)(__bridge void *)_item ^ (NSUInteger)_attr; }
- (NSString *)description { return [NSString stringWithFormat:@"%@.%@", _item, self.name]; }

- (NSLayoutConstraint *)_bn_to:(NSLayoutAnchor *)a rel:(NSLayoutRelation)r m:(CGFloat)m c:(CGFloat)c {
    NSLayoutConstraint *k = [NSLayoutConstraint alloc];
    return [k initWithBNFirst:self relation:r second:a multiplier:m constant:c];
}
- (NSLayoutConstraint *)constraintEqualToAnchor:(NSLayoutAnchor *)a { return [self _bn_to:a rel:0 m:1 c:0]; }
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToAnchor:(NSLayoutAnchor *)a { return [self _bn_to:a rel:1 m:1 c:0]; }
- (NSLayoutConstraint *)constraintLessThanOrEqualToAnchor:(NSLayoutAnchor *)a { return [self _bn_to:a rel:-1 m:1 c:0]; }
- (NSLayoutConstraint *)constraintEqualToAnchor:(NSLayoutAnchor *)a constant:(CGFloat)c { return [self _bn_to:a rel:0 m:1 c:c]; }
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToAnchor:(NSLayoutAnchor *)a constant:(CGFloat)c {
    return [self _bn_to:a rel:1 m:1 c:c];
}
- (NSLayoutConstraint *)constraintLessThanOrEqualToAnchor:(NSLayoutAnchor *)a constant:(CGFloat)c {
    return [self _bn_to:a rel:-1 m:1 c:c];
}
@end

@implementation NSLayoutXAxisAnchor
- (NSLayoutDimension *)anchorWithOffsetToAnchor:(NSLayoutXAxisAnchor *)other {
    NSLayoutDimension *d = [NSLayoutDimension new];
    d->_from = self;
    d->_to = other;
    d->_item = _item;
    return d;
}
- (NSLayoutConstraint *)constraintEqualToSystemSpacingAfterAnchor:(NSLayoutXAxisAnchor *)a multiplier:(CGFloat)m {
    return [self _bn_to:a rel:0 m:1 c:8 * m];
}
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToSystemSpacingAfterAnchor:(NSLayoutXAxisAnchor *)a multiplier:(CGFloat)m {
    return [self _bn_to:a rel:1 m:1 c:8 * m];
}
@end

@implementation NSLayoutYAxisAnchor
- (NSLayoutDimension *)anchorWithOffsetToAnchor:(NSLayoutYAxisAnchor *)other {
    NSLayoutDimension *d = [NSLayoutDimension new];
    d->_from = self;
    d->_to = other;
    d->_item = _item;
    return d;
}
- (NSLayoutConstraint *)constraintEqualToSystemSpacingBelowAnchor:(NSLayoutYAxisAnchor *)a multiplier:(CGFloat)m {
    return [self _bn_to:a rel:0 m:1 c:8 * m];
}
@end

@implementation NSLayoutDimension
- (NSLayoutConstraint *)constraintEqualToConstant:(CGFloat)c { return [self _bn_to:nil rel:0 m:0 c:c]; }
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToConstant:(CGFloat)c { return [self _bn_to:nil rel:1 m:0 c:c]; }
- (NSLayoutConstraint *)constraintLessThanOrEqualToConstant:(CGFloat)c { return [self _bn_to:nil rel:-1 m:0 c:c]; }
- (NSLayoutConstraint *)constraintEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m { return [self _bn_to:a rel:0 m:m c:0]; }
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m {
    return [self _bn_to:a rel:1 m:m c:0];
}
- (NSLayoutConstraint *)constraintLessThanOrEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m {
    return [self _bn_to:a rel:-1 m:m c:0];
}
- (NSLayoutConstraint *)constraintEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m constant:(CGFloat)c {
    return [self _bn_to:a rel:0 m:m c:c];
}
- (NSLayoutConstraint *)constraintGreaterThanOrEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m constant:(CGFloat)c {
    return [self _bn_to:a rel:1 m:m c:c];
}
- (NSLayoutConstraint *)constraintLessThanOrEqualToAnchor:(NSLayoutDimension *)a multiplier:(CGFloat)m constant:(CGFloat)c {
    return [self _bn_to:a rel:-1 m:m c:c];
}
@end

static Class anchor_class(NSLayoutAttribute a) {
    switch (a) {
    case NSLayoutAttributeWidth: case NSLayoutAttributeHeight: return [NSLayoutDimension class];
    case NSLayoutAttributeTop: case NSLayoutAttributeBottom: case NSLayoutAttributeCenterY:
    case NSLayoutAttributeFirstBaseline: case NSLayoutAttributeLastBaseline: return [NSLayoutYAxisAnchor class];
    default: return [NSLayoutXAxisAnchor class];
    }
}
static id make_anchor(id item, NSLayoutAttribute a) { return [anchor_class(a) _bn_anchor:item attribute:a]; }

/* The view an item lives in: a view, or a guide's owning view. */
NSView *bn_layout_item_view(id item) {
    if ([item isKindOfClass:[NSView class]]) return item;
    if ([item isKindOfClass:[NSLayoutGuide class]]) return ((NSLayoutGuide *)item).owningView;
    return nil;
}

void bn_layout_schedule(NSView *v) {
    if (!v) return;
    v.needsLayout = YES;
    NSWindow *w = v.window;
    if ([w respondsToSelector:@selector(_bn_scheduleDisplay)])
        ((void (*)(id, SEL))objc_msgSend)(w, @selector(_bn_scheduleDisplay));
}

/* ---- constraints ---- */

NSDictionary<NSString *, id> *_NSDictionaryOfVariableBindings(NSString *commaSeparatedKeysString, ...) {
    if (!commaSeparatedKeysString.length) return @{};
    NSMutableDictionary<NSString *, id> *bindings = [NSMutableDictionary dictionary];
    NSCharacterSet *whitespace = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    va_list ap;
    va_start(ap, commaSeparatedKeysString);
    for (NSString *piece in [commaSeparatedKeysString componentsSeparatedByString:@","]) {
        NSString *key = [piece stringByTrimmingCharactersInSet:whitespace];
        if (!key.length) continue;
        id value = va_arg(ap, id);
        if (!value) break;
        bindings[key] = value;
    }
    va_end(ap);
    return [bindings copy];
}

@implementation NSLayoutConstraint {
    NSLayoutAnchor *_first, *_second;
    NSLayoutRelation _relation;
    CGFloat _multiplier, _constant;
    BOOL _active;
    __weak NSView *_holder;
}
@synthesize priority = _priority, identifier = _identifier, shouldBeArchived = _shouldBeArchived;

- (instancetype)initWithBNFirst:(NSLayoutAnchor *)first relation:(NSLayoutRelation)r second:(NSLayoutAnchor *)second
                   multiplier:(CGFloat)m constant:(CGFloat)c {
    if ((self = [super init])) {
        _first = first;
        _second = second;
        _relation = r;
        _multiplier = second ? m : 0;
        _constant = c;
        _priority = NSLayoutPriorityRequired;
    }
    return self;
}
+ (instancetype)constraintWithItem:(id)view1 attribute:(NSLayoutAttribute)attr1 relatedBy:(NSLayoutRelation)relation
                            toItem:(id)view2 attribute:(NSLayoutAttribute)attr2 multiplier:(CGFloat)multiplier
                          constant:(CGFloat)c {
    NSLayoutAnchor *second = view2 && attr2 != NSLayoutAttributeNotAnAttribute ? make_anchor(view2, attr2) : nil;
    return [[self alloc] initWithBNFirst:make_anchor(view1, attr1) relation:relation second:second multiplier:multiplier
                              constant:c];
}
+ (NSArray *)constraintsWithVisualFormat:(NSString *)format options:(NSLayoutFormatOptions)opts metrics:(NSDictionary *)m
                                   views:(NSDictionary *)views {
    return bn_layout_visual_format(format, opts, m, views);
}
+ (void)activateConstraints:(NSArray<NSLayoutConstraint *> *)cs { for (NSLayoutConstraint *c in cs) c.active = YES; }
+ (void)deactivateConstraints:(NSArray<NSLayoutConstraint *> *)cs { for (NSLayoutConstraint *c in cs) c.active = NO; }

- (id)firstItem { return _first ? _first->_item : nil; }
- (id)secondItem { return _second ? _second->_item : nil; }
- (NSLayoutAttribute)firstAttribute { return _first ? _first->_attr : NSLayoutAttributeNotAnAttribute; }
- (NSLayoutAttribute)secondAttribute { return _second ? _second->_attr : NSLayoutAttributeNotAnAttribute; }
- (NSLayoutAnchor *)firstAnchor { return _first; }
- (NSLayoutAnchor *)secondAnchor { return _second; }
- (NSLayoutRelation)relation { return _relation; }
- (CGFloat)multiplier { return _second ? _multiplier : 1; }
- (CGFloat)constant { return _constant; }
- (void)setConstant:(CGFloat)c {
    _constant = c;
    if (_active) bn_layout_schedule(_holder);
}
- (void)setPriority:(NSLayoutPriority)p {
    _priority = p;
    if (_active) bn_layout_schedule(_holder);
}
- (BOOL)isActive { return _active; }
- (NSLayoutPriority)priority { return _priority; }

/* The nearest common ancestor of the items' views holds an active constraint. */
- (NSView *)_bn_commonAncestor {
    NSView *a = bn_layout_item_view(self.firstItem), *b = bn_layout_item_view(self.secondItem);
    if (!a) return b;
    if (!b) return a;
    for (NSView *x = a; x; x = x.superview)
        for (NSView *y = b; y; y = y.superview)
            if (x == y) return x;
    return a;
}
- (void)setActive:(BOOL)active {
    if (active == _active) return;
    if (active) [[self _bn_commonAncestor] addConstraint:self];
    else [_holder removeConstraint:self];
}
- (void)_bn_setHolder:(NSView *)v active:(BOOL)a {
    _holder = v;
    _active = a;
    bn_layout_schedule(v);
}
- (NSView *)_bn_holder { return _holder; }

- (NSString *)description {
    static const char *rel[] = {"<=", "==", ">="};
    NSMutableString *s = [NSMutableString stringWithFormat:@"<NSLayoutConstraint %p %@ %s ", (void *)self, _first,
                                                           rel[_relation + 1]];
    if (_second) [s appendFormat:@"%g*%@ + ", _multiplier, _second];
    [s appendFormat:@"%g @%g>", _constant, _priority];
    return s;
}
@end

/* ---- layout guides ---- */

@implementation NSLayoutGuide {
    NSRect _frame;
}
@synthesize owningView = _owningView, identifier = _identifier;
- (instancetype)init {
    if ((self = [super init])) _identifier = @"";
    return self;
}
- (NSRect)frame { return _frame; }
- (void)_bn_setFrame:(NSRect)f { _frame = f; }
- (BOOL)hasAmbiguousLayout { return NO; }
- (NSLayoutXAxisAnchor *)leadingAnchor { return make_anchor(self, NSLayoutAttributeLeading); }
- (NSLayoutXAxisAnchor *)trailingAnchor { return make_anchor(self, NSLayoutAttributeTrailing); }
- (NSLayoutXAxisAnchor *)leftAnchor { return make_anchor(self, NSLayoutAttributeLeft); }
- (NSLayoutXAxisAnchor *)rightAnchor { return make_anchor(self, NSLayoutAttributeRight); }
- (NSLayoutYAxisAnchor *)topAnchor { return make_anchor(self, NSLayoutAttributeTop); }
- (NSLayoutYAxisAnchor *)bottomAnchor { return make_anchor(self, NSLayoutAttributeBottom); }
- (NSLayoutDimension *)widthAnchor { return make_anchor(self, NSLayoutAttributeWidth); }
- (NSLayoutDimension *)heightAnchor { return make_anchor(self, NSLayoutAttributeHeight); }
- (NSLayoutXAxisAnchor *)centerXAnchor { return make_anchor(self, NSLayoutAttributeCenterX); }
- (NSLayoutYAxisAnchor *)centerYAnchor { return make_anchor(self, NSLayoutAttributeCenterY); }
@end

/* ---- views ---- */

static const char k_tamic, k_needsLayout;
@interface BNLayoutSignature : NSObject {
  @public
    CGFloat width, height;
    NSUInteger count;
}
@end
@implementation BNLayoutSignature
@end

/* A view that left its superview: what tied it, or views inside it, to the
 * views above goes with it. */
void bn_layout_view_removed(NSView *view, NSView *from) {
    for (NSView *above = from; above; above = above.superview) {
        NSArray *held = objc_getAssociatedObject(above, &bn_constraints_key);
        for (NSLayoutConstraint *c in [held copy]) {
            NSView *a = bn_layout_item_view(c.firstItem), *b = bn_layout_item_view(c.secondItem);
            if ([a isDescendantOf:view] || [b isDescendantOf:view]) [above removeConstraint:c];
        }
    }
}

@implementation NSView (NSConstraintBasedLayout)
- (NSMutableArray *)_bn_constraintStore {
    NSMutableArray *a = objc_getAssociatedObject(self, &bn_constraints_key);
    if (!a) {
        a = [NSMutableArray array];
        objc_setAssociatedObject(self, &bn_constraints_key, a, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        bn_layout_note_source(self);
    }
    return a;
}
- (NSArray *)constraints { return [objc_getAssociatedObject(self, &bn_constraints_key) copy] ?: @[]; }
- (void)addConstraint:(NSLayoutConstraint *)c {
    if (!c) return;
    NSView *old = [c _bn_holder];
    if (old && old != self) [[old _bn_constraintStore] removeObjectIdenticalTo:c];
    NSMutableArray *a = [self _bn_constraintStore];
    if ([a indexOfObjectIdenticalTo:c] == NSNotFound) [a addObject:c];
    [c _bn_setHolder:self active:YES];
}
- (void)addConstraints:(NSArray *)cs { for (NSLayoutConstraint *c in cs) [self addConstraint:c]; }
- (void)removeConstraint:(NSLayoutConstraint *)c {
    if (!c) return;
    [[self _bn_constraintStore] removeObjectIdenticalTo:c];
    if ([c _bn_holder] == self) [c _bn_setHolder:nil active:NO];
    bn_layout_schedule(self);
}
- (void)removeConstraints:(NSArray *)cs { for (NSLayoutConstraint *c in [cs copy]) [self removeConstraint:c]; }

- (NSArray *)layoutGuides { return [objc_getAssociatedObject(self, &kGuides) copy] ?: @[]; }
- (void)addLayoutGuide:(NSLayoutGuide *)g {
    NSMutableArray *a = objc_getAssociatedObject(self, &kGuides);
    if (!a) objc_setAssociatedObject(self, &kGuides, a = [NSMutableArray array], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (g && [a indexOfObjectIdenticalTo:g] == NSNotFound) [a addObject:g];
    g.owningView = self;
}
- (void)removeLayoutGuide:(NSLayoutGuide *)g {
    [objc_getAssociatedObject(self, &kGuides) removeObjectIdenticalTo:g];
    if (g.owningView == self) g.owningView = nil;
}
- (NSLayoutGuide *)_bn_guide:(const void *)key {
    NSLayoutGuide *g = objc_getAssociatedObject(self, key);
    if (!g) {
        g = [NSLayoutGuide new];
        g.owningView = self;
        objc_setAssociatedObject(self, key, g, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return g;
}
- (NSLayoutGuide *)safeAreaLayoutGuide { return [self _bn_guide:&bn_safe_guide_key]; }
- (NSLayoutGuide *)layoutMarginsGuide { return [self _bn_guide:&bn_margins_guide_key]; }

- (NSLayoutXAxisAnchor *)leadingAnchor { return make_anchor(self, NSLayoutAttributeLeading); }
- (NSLayoutXAxisAnchor *)trailingAnchor { return make_anchor(self, NSLayoutAttributeTrailing); }
- (NSLayoutXAxisAnchor *)leftAnchor { return make_anchor(self, NSLayoutAttributeLeft); }
- (NSLayoutXAxisAnchor *)rightAnchor { return make_anchor(self, NSLayoutAttributeRight); }
- (NSLayoutYAxisAnchor *)topAnchor { return make_anchor(self, NSLayoutAttributeTop); }
- (NSLayoutYAxisAnchor *)bottomAnchor { return make_anchor(self, NSLayoutAttributeBottom); }
- (NSLayoutDimension *)widthAnchor { return make_anchor(self, NSLayoutAttributeWidth); }
- (NSLayoutDimension *)heightAnchor { return make_anchor(self, NSLayoutAttributeHeight); }
- (NSLayoutXAxisAnchor *)centerXAnchor { return make_anchor(self, NSLayoutAttributeCenterX); }
- (NSLayoutYAxisAnchor *)centerYAnchor { return make_anchor(self, NSLayoutAttributeCenterY); }
- (NSLayoutYAxisAnchor *)firstBaselineAnchor { return make_anchor(self, NSLayoutAttributeFirstBaseline); }
- (NSLayoutYAxisAnchor *)lastBaselineAnchor { return make_anchor(self, NSLayoutAttributeLastBaseline); }

/* Text sits about a quarter of a line above a control's bottom edge. */
- (CGFloat)firstBaselineOffsetFromTop {
    NSSize s = self.intrinsicContentSize;
    CGFloat h = s.height != NSViewNoIntrinsicMetric ? s.height : self.frame.size.height;
    return h - self.lastBaselineOffsetFromBottom;
}
- (CGFloat)lastBaselineOffsetFromBottom {
    NSSize s = self.intrinsicContentSize;
    return s.height != NSViewNoIntrinsicMetric ? floor(s.height * 0.25) : 0;
}

- (BOOL)needsUpdateConstraints { return flagged && CFSetContainsValue(flagged, (__bridge void *)self); }
- (void)setNeedsUpdateConstraints:(BOOL)b {
    if (b) {
        if (!flagged) flagged = CFSetCreateMutable(NULL, 0, NULL);
        CFSetAddValue(flagged, (__bridge void *)self);
        bn_layout_schedule(self);
    } else if (flagged)
        CFSetRemoveValue(flagged, (__bridge void *)self);
}
- (void)updateConstraints {}
- (void)updateConstraintsForSubtreeIfNeeded {
    /* Each layout pass asks the whole tree; usually no view is flagged. */
    if (!flagged || !CFSetGetCount(flagged)) return;
    for (NSView *v in self.subviews) [v updateConstraintsForSubtreeIfNeeded];
    if (self.needsUpdateConstraints) {
        self.needsUpdateConstraints = NO;
        [self updateConstraints];
    }
}
- (NSArray *)constraintsAffectingLayoutForOrientation:(NSLayoutConstraintOrientation)o {
    NSMutableArray *out = [NSMutableArray array];
    for (NSView *v = self; v; v = v.superview)
        for (NSLayoutConstraint *c in v.constraints)
            if (c.firstItem == self || c.secondItem == self) [out addObject:c];
    return out;
}
- (BOOL)hasAmbiguousLayout { return NO; }

/* Constraints a view adds to the pass itself (stack views). */
- (NSArray<NSLayoutConstraint *> *)_bn_generatedConstraints { return nil; }
- (BOOL)_bn_getInsets:(NSEdgeInsets *)insets ofSubview:(NSView *)v { return NO; }
- (NSView *)_bn_baselineViewLast:(BOOL)last { return nil; }
- (BOOL)translatesAutoresizingMaskIntoConstraints {
    NSNumber *n = assoc(self, &k_tamic);
    return n ? n.boolValue : YES;
}
- (void)setTranslatesAutoresizingMaskIntoConstraints:(BOOL)b { set_assoc(self, &k_tamic, @(b)); }
- (NSSize)intrinsicContentSize { return NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric); }
- (void)invalidateIntrinsicContentSize { self.needsLayout = YES; }
extern NSSize bn_fitting_size(NSView *root);
- (NSSize)fittingSize {
    return bn_fitting_size(self);
}
- (BOOL)needsLayout { return [assoc(self, &k_needsLayout) boolValue]; }
- (void)setNeedsLayout:(BOOL)b {
    set_assoc(self, &k_needsLayout, @(b));
    if (!b) return;
    /* A layout pass soon (the window lays out before it draws); what
     * layout moves repaints itself. Not a repaint of this view. */
    if (self.window) [self.window _bn_invalidateRect:NSZeroRect];
    else self.needsDisplay = YES;
}
/* Solves the tree's constraints (AppKitLayoutPass.m), then lets views lay out. */
extern void bn_layout_tree(NSView *root);
- (void)layoutSubtreeIfNeeded {
    NSView *root = self;
    while (root.superview) root = root.superview;
    bn_layout_tree(root);
    [self _bn_layoutSubtree];
}
/* As in AppKit, a view lays out when asked to and also when its size or
 * its subviews changed since it last did (frame changes mark views as
 * needing layout there), the first time included. */
static const char k_laidOut;
- (void)_bn_layoutSubtree {
    NSSize size = self.bounds.size;
    NSArray *subviews = self.subviews;
    NSUInteger count = subviews.count;
    /* The size and subview count it last laid out with, kept in place (this
     * runs for every view on every layout pass: no string or object made). */
    BNLayoutSignature *sig = objc_getAssociatedObject(self, &k_laidOut);
    BOOL changed = !sig || sig->width != size.width || sig->height != size.height || sig->count != count;
    if (self.needsLayout || changed) {
        self.needsLayout = NO;
        if (!sig) {
            sig = [BNLayoutSignature new];
            objc_setAssociatedObject(self, &k_laidOut, sig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        sig->width = size.width;
        sig->height = size.height;
        sig->count = count;
        [self layout];
    }
    for (NSView *v in self.subviews) [v _bn_layoutSubtree];
}
@end
