/* NSStackView. It places its views with constraints of its own. */
#import "AppKitLayoutPrivate.h"

@implementation NSStackView {
    NSMutableArray<NSView *> *_arranged;
    NSMapTable<NSView *, NSNumber *> *_custom;
    NSMapTable<NSView *, NSNumber *> *_gravity;
    NSMapTable<NSView *, NSNumber *> *_visibility;
    NSLayoutPriority _hug[2], _clip[2];
    BOOL _alignmentSet;
}
@synthesize orientation = _orientation, alignment = _alignment, edgeInsets = _edgeInsets,
            distribution = _distribution, spacing = _spacing, detachesHiddenViews = _detachesHiddenViews;

+ (instancetype)stackViewWithViews:(NSArray<NSView *> *)views {
    NSStackView *s = [[self alloc] initWithFrame:NSZeroRect];
    for (NSView *v in views) [s addArrangedSubview:v];
    return s;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _arranged = [NSMutableArray array];
        _custom = [NSMapTable weakToStrongObjectsMapTable];
        _gravity = [NSMapTable weakToStrongObjectsMapTable];
        _visibility = [NSMapTable weakToStrongObjectsMapTable];
        _orientation = NSUserInterfaceLayoutOrientationHorizontal;
        _alignment = NSLayoutAttributeCenterY;
        _distribution = NSStackViewDistributionGravityAreas;
        _spacing = 8;
        _detachesHiddenViews = YES;
        _hug[0] = _hug[1] = NSLayoutPriorityDefaultLow;
        _clip[0] = _clip[1] = NSLayoutPriorityRequired;
        bn_layout_note_source(self);
    }
    return self;
}
- (void)_bn_changed {
    bn_layout_note_source(self);
    bn_layout_schedule(self);
}
- (NSUserInterfaceLayoutOrientation)orientation { return _orientation; }
- (NSLayoutAttribute)alignment { return _alignment; }
- (CGFloat)spacing { return _spacing; }
- (NSStackViewDistribution)distribution { return _distribution; }
- (NSEdgeInsets)edgeInsets { return _edgeInsets; }
- (BOOL)detachesHiddenViews { return _detachesHiddenViews; }
- (void)setOrientation:(NSUserInterfaceLayoutOrientation)o {
    _orientation = o;
    if (!_alignmentSet) _alignment = o == NSUserInterfaceLayoutOrientationHorizontal ? NSLayoutAttributeCenterY
                                                                                     : NSLayoutAttributeCenterX;
    [self _bn_changed];
}
- (void)setAlignment:(NSLayoutAttribute)a { _alignment = a; _alignmentSet = YES; [self _bn_changed]; }
- (void)setSpacing:(CGFloat)s { _spacing = s; [self _bn_changed]; }
- (void)setDistribution:(NSStackViewDistribution)d { _distribution = d; [self _bn_changed]; }
- (void)setEdgeInsets:(NSEdgeInsets)e { _edgeInsets = e; [self _bn_changed]; }
- (void)setDetachesHiddenViews:(BOOL)b { _detachesHiddenViews = b; [self _bn_changed]; }

- (NSArray *)arrangedSubviews { return [_arranged copy]; }
- (void)insertArrangedSubview:(NSView *)v atIndex:(NSInteger)i {
    if (!v) return;
    [_arranged removeObjectIdenticalTo:v];
    if (i < 0 || (NSUInteger)i > _arranged.count) i = (NSInteger)_arranged.count;
    [_arranged insertObject:v atIndex:(NSUInteger)i];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    if (v.superview != self) [self addSubview:v];
    [self _bn_changed];
}
- (void)addArrangedSubview:(NSView *)v { [self insertArrangedSubview:v atIndex:(NSInteger)_arranged.count]; }
- (void)removeArrangedSubview:(NSView *)v { [_arranged removeObjectIdenticalTo:v]; [self _bn_changed]; }
- (NSArray *)views { return self.arrangedSubviews; }
- (void)setViews:(NSArray *)views {
    for (NSView *v in [_arranged copy]) { [self removeArrangedSubview:v]; [v removeFromSuperview]; }
    for (NSView *v in views) [self addArrangedSubview:v];
}
- (NSStackViewGravity)_bn_gravityOf:(NSView *)v {
    NSNumber *n = [_gravity objectForKey:v];
    return n ? (NSStackViewGravity)n.integerValue : NSStackViewGravityLeading;
}
- (NSArray<NSView *> *)viewsInGravity:(NSStackViewGravity)gravity {
    NSMutableArray<NSView *> *res = [NSMutableArray array];
    for (NSView *v in _arranged)
        if ([self _bn_gravityOf:v] == gravity) [res addObject:v];
    return res;
}
- (void)insertView:(NSView *)view atIndex:(NSUInteger)index inGravity:(NSStackViewGravity)gravity {
    if (!view) return;
    [_arranged removeObjectIdenticalTo:view];
    [_gravity setObject:@(gravity) forKey:view];
    /* Find insertion slot inside `_arranged` ordered by gravity (1=Leading, 2=Center, 3=Trailing). */
    NSUInteger pos = 0, seen = 0;
    while (pos < _arranged.count) {
        NSStackViewGravity g = [self _bn_gravityOf:_arranged[pos]];
        if (g > gravity) break;
        if (g == gravity && seen >= index) break;
        if (g == gravity) seen++;
        pos++;
    }
    [_arranged insertObject:view atIndex:pos];
    view.translatesAutoresizingMaskIntoConstraints = NO;
    if (view.superview != self) [self addSubview:view];
    [self _bn_changed];
}
- (void)setViews:(NSArray *)views inGravity:(NSStackViewGravity)gravity {
    for (NSView *old in [self viewsInGravity:gravity]) {
        [self removeArrangedSubview:old];
        [old removeFromSuperview];
    }
    for (NSView *v in views) [self addView:v inGravity:gravity];
}
- (void)addView:(NSView *)view inGravity:(NSStackViewGravity)gravity {
    [self insertView:view atIndex:NSUIntegerMax inGravity:gravity];
}
- (void)setCustomSpacing:(CGFloat)s afterView:(NSView *)v { if (v) [_custom setObject:@(s) forKey:v]; [self _bn_changed]; }
- (CGFloat)customSpacingAfterView:(NSView *)v { NSNumber *n = [_custom objectForKey:v]; return n ? n.doubleValue : _spacing; }
- (NSLayoutPriority)huggingPriorityForOrientation:(NSLayoutConstraintOrientation)o { return _hug[o ? 1 : 0]; }
- (void)setHuggingPriority:(NSLayoutPriority)p forOrientation:(NSLayoutConstraintOrientation)o { _hug[o ? 1 : 0] = p; [self _bn_changed]; }
- (NSLayoutPriority)clippingResistancePriorityForOrientation:(NSLayoutConstraintOrientation)o { return _clip[o ? 1 : 0]; }
- (void)setClippingResistancePriority:(NSLayoutPriority)p forOrientation:(NSLayoutConstraintOrientation)o { _clip[o ? 1 : 0] = p; }
- (void)setVisibilityPriority:(NSLayoutPriority)p forView:(NSView *)v {
    if (!v) return;
    [_visibility setObject:@(p) forKey:v];
    v.hidden = p <= NSStackViewVisibilityPriorityNotVisible;
}
- (NSLayoutPriority)visibilityPriorityForView:(NSView *)v {
    NSNumber *p = [_visibility objectForKey:v];
    return p ? p.floatValue : NSStackViewVisibilityPriorityMustHold;
}
- (void)removeView:(NSView *)v {
    if (v.superview == self) [v removeFromSuperview];
    [self removeArrangedSubview:v];
}
- (void)willRemoveSubview:(NSView *)v {
    [super willRemoveSubview:v];
    if ([_arranged indexOfObjectIdenticalTo:v] != NSNotFound) [self removeArrangedSubview:v];
}

static NSLayoutConstraint *K(id a, NSLayoutAttribute aa, NSLayoutRelation r, id b, NSLayoutAttribute ba, CGFloat c,
                             NSLayoutPriority p) {
    NSLayoutConstraint *k = [NSLayoutConstraint constraintWithItem:a attribute:aa relatedBy:r toItem:b attribute:ba
                                                        multiplier:1 constant:c];
    k.priority = p;
    return k;
}

- (NSArray<NSView *> *)_bn_placedViews {
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    for (NSView *v in _arranged)
        if (v.superview == self && !(_detachesHiddenViews && v.isHidden)) [views addObject:v];
    return views;
}
- (NSView *)_bn_baselineViewLast:(BOOL)last {
    NSArray<NSView *> *views = [self _bn_placedViews];
    return last && _orientation == NSUserInterfaceLayoutOrientationVertical ? views.lastObject : views.firstObject;
}
/* The length a view asks for along an axis: by a constraint of its own, for a
 * stack by what is in it, or by its content. Negative when it asks for none. */
static CGFloat asked_length(NSView *v, BOOL wide) {
    NSLayoutAttribute size = wide ? NSLayoutAttributeWidth : NSLayoutAttributeHeight;
    for (NSLayoutConstraint *k in v.constraints)
        if (k.isActive && k.firstItem == v && !k.secondItem && k.firstAttribute == size && k.relation == NSLayoutRelationEqual &&
            k.priority > NSLayoutPriorityDefaultHigh)
            return k.constant;
    if (![v isKindOfClass:[NSStackView class]]) return wide ? v.intrinsicContentSize.width : v.intrinsicContentSize.height;
    NSStackView *stack = (NSStackView *)v;
    BOOL along = wide == (stack->_orientation == NSUserInterfaceLayoutOrientationHorizontal);
    NSArray<NSView *> *views = [stack _bn_placedViews];
    CGFloat length = 0;
    for (NSView *each in views) {
        CGFloat l = MAX(0, asked_length(each, wide));
        length = along ? length + l + (each == views.lastObject ? 0 : [stack customSpacingAfterView:each]) : MAX(length, l);
    }
    NSEdgeInsets in = stack->_edgeInsets;
    return length + (wide ? in.left + in.right : in.top + in.bottom);
}

/* A constraint of the program's own, or content that would be squeezed, goes
 * before the alignment. */
static const NSLayoutPriority kAlign = 700;

/* The arranged views placed one after another along the axis, aligned across it. */
- (NSArray<NSLayoutConstraint *> *)_bn_generatedConstraints {
    NSMutableArray *out = [NSMutableArray array];
    NSArray<NSView *> *views = [self _bn_placedViews];
    BOOL h = _orientation == NSUserInterfaceLayoutOrientationHorizontal;
    NSLayoutAttribute lead = h ? NSLayoutAttributeLeading : NSLayoutAttributeTop;
    NSLayoutAttribute trail = h ? NSLayoutAttributeTrailing : NSLayoutAttributeBottom;
    NSLayoutAttribute size = h ? NSLayoutAttributeWidth : NSLayoutAttributeHeight;
    NSLayoutAttribute xlead = h ? NSLayoutAttributeTop : NSLayoutAttributeLeading;
    NSLayoutAttribute xtrail = h ? NSLayoutAttributeBottom : NSLayoutAttributeTrailing;
    NSLayoutAttribute xsize = h ? NSLayoutAttributeHeight : NSLayoutAttributeWidth;
    CGFloat inLead = h ? _edgeInsets.left : _edgeInsets.top, inTrail = h ? _edgeInsets.right : _edgeInsets.bottom;
    CGFloat inXLead = h ? _edgeInsets.top : _edgeInsets.left, inXTrail = h ? _edgeInsets.bottom : _edgeInsets.right;
    NSLayoutPriority hugMain = _hug[h ? 0 : 1], hugCross = _hug[h ? 1 : 0];
    if (!views.count) {
        [out addObject:K(self, size, 0, nil, 0, inLead + inTrail, hugMain)];
        return out;
    }
    /* along the axis */
    BOOL useGravity = (_distribution == NSStackViewDistributionGravityAreas);
    BOOL hasNonLeading = NO;
    if (useGravity) {
        for (NSView *v in views)
            if ([self _bn_gravityOf:v] != NSStackViewGravityLeading) { hasNonLeading = YES; break; }
    }
    if (useGravity && hasNonLeading) {
        NSMutableArray<NSView *> *leadV = [NSMutableArray array];
        NSMutableArray<NSView *> *centV = [NSMutableArray array];
        NSMutableArray<NSView *> *trailV = [NSMutableArray array];
        for (NSView *v in views) {
            NSStackViewGravity g = [self _bn_gravityOf:v];
            if (g == NSStackViewGravityTrailing) [trailV addObject:v];
            else if (g == NSStackViewGravityCenter) [centV addObject:v];
            else [leadV addObject:v];
        }
        /* Chain inside each gravity group with exact spacing. */
        NSArray<NSArray<NSView *> *> *groups = @[leadV, centV, trailV];
        for (NSArray<NSView *> *grp in groups) {
            for (NSUInteger i = 1; i < grp.count; i++) {
                CGFloat gap = [self customSpacingAfterView:grp[i - 1]];
                [out addObject:K(grp[i], lead, 0, grp[i - 1], trail, gap, NSLayoutPriorityRequired)];
            }
        }
        /* Anchor leading group to leading edge, trailing group to trailing edge, center group to center. */
        if (leadV.count)
            [out addObject:K(leadV[0], lead, 0, self, lead, inLead, NSLayoutPriorityRequired)];
        else
            [out addObject:K(views[0], lead, NSLayoutRelationGreaterThanOrEqual, self, lead, inLead, NSLayoutPriorityRequired)];
        if (trailV.count)
            [out addObject:K(self, trail, 0, trailV.lastObject, trail, inTrail, NSLayoutPriorityRequired)];
        else {
            [out addObject:K(self, trail, NSLayoutRelationGreaterThanOrEqual, views.lastObject, trail, inTrail, NSLayoutPriorityRequired)];
            [out addObject:K(self, trail, 0, views.lastObject, trail, inTrail, hugMain)];
        }
        if (centV.count) {
            NSLayoutAttribute mainCenter = h ? NSLayoutAttributeCenterX : NSLayoutAttributeCenterY;
            if (centV.count == 1) {
                [out addObject:K(centV[0], mainCenter, 0, self, mainCenter, (inLead - inTrail) / 2, NSLayoutPriorityDefaultHigh)];
            } else {
                [out addObject:K(centV[centV.count / 2], mainCenter, 0, self, mainCenter, (inLead - inTrail) / 2, NSLayoutPriorityDefaultHigh)];
            }
        }
        /* Non-overlap between distinct gravity groups, with soft hugging so fittingSize stays compact. */
        NSView *prevLast = nil;
        for (NSArray<NSView *> *grp in groups) {
            if (!grp.count) continue;
            if (prevLast) {
                CGFloat gap = [self customSpacingAfterView:prevLast];
                [out addObject:K(grp[0], lead, NSLayoutRelationGreaterThanOrEqual, prevLast, trail, gap, NSLayoutPriorityRequired)];
                [out addObject:K(grp[0], lead, 0, prevLast, trail, gap, hugMain)];
            }
            prevLast = grp.lastObject;
        }
    } else {
        [out addObject:K(views[0], lead, 0, self, lead, inLead, NSLayoutPriorityRequired)];
        for (NSUInteger i = 1; i < views.count; i++) {
            CGFloat gap = [self customSpacingAfterView:views[i - 1]];
            NSLayoutRelation r = _distribution == NSStackViewDistributionEqualSpacing ? NSLayoutRelationGreaterThanOrEqual : 0;
            [out addObject:K(views[i], lead, r, views[i - 1], trail, gap, NSLayoutPriorityRequired)];
            if (_distribution == NSStackViewDistributionFillEqually)
                [out addObject:K(views[i], size, 0, views[0], size, 0, NSLayoutPriorityRequired)];
        }
        if (useGravity) {
            [out addObject:K(self, trail, NSLayoutRelationGreaterThanOrEqual, views.lastObject, trail, inTrail,
                             NSLayoutPriorityRequired)];
            [out addObject:K(self, trail, 0, views.lastObject, trail, inTrail, hugMain)];
        } else {
            [out addObject:K(self, trail, 0, views.lastObject, trail, inTrail, NSLayoutPriorityRequired)];
        }
    }
    /* across it: held to its largest view, so that it neither stretches nor
     * squeezes the others, and as loosely as any to one that asks for no size */
    NSView *largest = nil;
    CGFloat most = -1;
    for (NSView *v in views) {
        CGFloat length = asked_length(v, !h);
        if (length > most) {
            most = length;
            largest = v;
        } else if (length < 0)
            [out addObject:K(self, xsize, 0, v, xsize, inXLead + inXTrail, MAX(1, MIN(hugCross, NSLayoutPriorityDefaultLow) - 1))];
    }
    if (largest) [out addObject:K(self, xsize, 0, largest, xsize, inXLead + inXTrail, MAX(1, hugCross - 1))];
    for (NSView *v in views) {
        [out addObject:K(v, xlead, NSLayoutRelationGreaterThanOrEqual, self, xlead, inXLead, NSLayoutPriorityRequired)];
        [out addObject:K(self, xtrail, NSLayoutRelationGreaterThanOrEqual, v, xtrail, inXTrail, NSLayoutPriorityRequired)];
        switch (_alignment) {
        case NSLayoutAttributeTop: case NSLayoutAttributeLeading: case NSLayoutAttributeLeft:
            [out addObject:K(v, xlead, 0, self, xlead, inXLead, kAlign)];
            break;
        case NSLayoutAttributeBottom: case NSLayoutAttributeTrailing: case NSLayoutAttributeRight:
            [out addObject:K(self, xtrail, 0, v, xtrail, inXTrail, kAlign)];
            break;
        case NSLayoutAttributeFirstBaseline: case NSLayoutAttributeLastBaseline:
            if (v != views[0])
                [out addObject:K(v, _alignment, 0, views[0], _alignment, 0, NSLayoutPriorityRequired)];
            break;
        case NSLayoutAttributeWidth: case NSLayoutAttributeHeight: case NSLayoutAttributeNotAnAttribute:
            [out addObject:K(v, xlead, 0, self, xlead, inXLead, NSLayoutPriorityRequired)];
            [out addObject:K(self, xtrail, 0, v, xtrail, inXTrail, NSLayoutPriorityRequired)];
            break;
        default: {
            NSLayoutAttribute center = h ? NSLayoutAttributeCenterY : NSLayoutAttributeCenterX;
            [out addObject:K(v, center, 0, self, center, (inXLead - inXTrail) / 2, kAlign)];
        }
        }
    }
    return out;
}
@end
