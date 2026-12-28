/* Auto Layout's visual format language: "H:|-[find]-[field(>=20)]-|" is the
 * constraints between the views it draws. */
#import "AppKitLayoutPrivate.h"
#import "AppKitThemedCell.h"

typedef struct {
    NSLayoutRelation relation;
    CGFloat constant;
    __unsafe_unretained id view; /* a size that follows another view's */
    CGFloat priority;
} Predicate;

@interface BNVisualFormat : NSObject {
@public
    NSString *_format;
    NSDictionary *_metrics, *_views;
    NSUInteger _at;
    BOOL _vertical;
    BOOL _standard; /* the last connection was a plain "-" */
}
@end

@implementation BNVisualFormat
- (void)fail:(NSString *)why __attribute__((noreturn)) {
    NSString *caret = [@"" stringByPaddingToLength:_at withString:@" " startingAtIndex:0];
    @throw [NSException exceptionWithName:NSInvalidArgumentException
                                   reason:[NSString stringWithFormat:@"Unable to parse constraint format: \n%@ \n%@ \n%@^", why,
                                                                     _format, caret]
                                 userInfo:nil];
}
- (unichar)next {
    while (_at < _format.length && [NSCharacterSet.whitespaceAndNewlineCharacterSet characterIsMember:[_format characterAtIndex:_at]]) _at++;
    return _at < _format.length ? [_format characterAtIndex:_at] : 0;
}
- (BOOL)take:(unichar)c {
    if ([self next] != c) return NO;
    _at++;
    return YES;
}
- (void)expect:(unichar)c {
    if (![self take:c]) [self fail:[NSString stringWithFormat:@"Expected a '%C' here.", c]];
}
- (NSString *)name {
    [self next];
    NSUInteger start = _at;
    while (_at < _format.length) {
        unichar c = [_format characterAtIndex:_at];
        if (c != '_' && c != '.' && c != '$' && ![NSCharacterSet.alphanumericCharacterSet characterIsMember:c]) break;
        _at++;
    }
    return [_format substringWithRange:NSMakeRange(start, _at - start)];
}
- (BOOL)number:(CGFloat *)out {
    unichar c = [self next];
    NSUInteger start = _at, digits = 0;
    if (c == '-' || c == '+') _at++;
    while (_at < _format.length) {
        c = [_format characterAtIndex:_at];
        if (c >= '0' && c <= '9') digits++;
        else if (c != '.') break;
        _at++;
    }
    if (!digits) {
        _at = start;
        return NO;
    }
    *out = [_format substringWithRange:NSMakeRange(start, _at - start)].doubleValue;
    return YES;
}
/* A number, or the name of a metric or, for a size, of a view. */
- (CGFloat)constantOrView:(id __unsafe_unretained *)view {
    CGFloat number;
    if ([self number:&number]) return number;
    NSUInteger start = _at;
    NSString *name = [self name];
    if (!name.length) [self fail:@"Expected a number or a name here."];
    id metric = _metrics[name];
    if (metric) return [metric doubleValue];
    if (view && _views[name]) {
        *view = _views[name];
        return 0;
    }
    _at = start;
    [self fail:[NSString stringWithFormat:@"%@ is not a key in the metrics%s dictionary.", name, view ? " or views" : ""]];
}
- (Predicate)predicateForSize:(BOOL)size {
    Predicate p = {NSLayoutRelationEqual, 0, nil, NSLayoutPriorityRequired};
    unichar c = [self next];
    if (c == '=' || c == '<' || c == '>') {
        _at++;
        [self expect:'='];
        p.relation = c == '=' ? NSLayoutRelationEqual : c == '<' ? NSLayoutRelationLessThanOrEqual : NSLayoutRelationGreaterThanOrEqual;
    }
    id __unsafe_unretained view = nil;
    p.constant = [self constantOrView:size ? &view : NULL];
    p.view = view;
    if ([self take:'@']) p.priority = [self constantOrView:NULL];
    return p;
}
/* What stands between parentheses; returns how many. */
- (int)predicates:(Predicate *)out forSize:(BOOL)size {
    int n = 0;
    do {
        if (n == 8) [self fail:@"Too many predicates."];
        out[n++] = [self predicateForSize:size];
    } while ([self take:',']);
    [self expect:')'];
    return n;
}
/* The gap to the next item: none, "-" (standard), "-8-" or "-(>=8,<=20)-". */
- (int)connection:(Predicate *)out {
    Predicate p = {NSLayoutRelationEqual, 0, nil, NSLayoutPriorityRequired};
    out[0] = p;
    _standard = NO;
    if (![self take:'-']) return 1;
    unichar c = [self next];
    if (c == '[' || c == '|') {
        _standard = YES;
        return 1;
    }
    int n = 1;
    if ([self take:'(']) n = [self predicates:out forSize:NO];
    else out[0].constant = [self constantOrView:NULL];
    [self expect:'-'];
    return n;
}
@end

static NSLayoutConstraint *bn_format_constraint(id a, NSLayoutAttribute aa, id b, NSLayoutAttribute ba, Predicate p) {
    NSLayoutConstraint *c = [NSLayoutConstraint constraintWithItem:a attribute:aa relatedBy:p.relation toItem:b attribute:ba
                                                        multiplier:1 constant:p.constant];
    c.priority = p.priority;
    return c;
}

NSArray<NSLayoutConstraint *> *bn_layout_visual_format(NSString *format, NSLayoutFormatOptions options, NSDictionary *metrics,
                                                       NSDictionary *views) {
    enum { STANDARD_MARGIN = 20 };
    BNVisualFormat *f = [BNVisualFormat new];
    f->_format = format;
    f->_metrics = metrics;
    f->_views = views;
    if (!format.length) [f fail:@"The format is empty."];
    unichar first = [f next];
    if (first == 'H' || first == 'V') {
        f->_vertical = first == 'V';
        f->_at++;
        [f expect:':'];
    }
    NSUInteger direction = options & NSLayoutFormatDirectionMask;
    NSLayoutAttribute lead = NSLayoutAttributeLeading, trail = NSLayoutAttributeTrailing;
    if (f->_vertical) lead = NSLayoutAttributeTop, trail = NSLayoutAttributeBottom;
    else if (direction == NSLayoutFormatDirectionLeftToRight) lead = NSLayoutAttributeLeft, trail = NSLayoutAttributeRight;
    else if (direction == NSLayoutFormatDirectionRightToLeft) lead = NSLayoutAttributeRight, trail = NSLayoutAttributeLeft;
    BOOL backwards = lead == NSLayoutAttributeRight;
    NSLayoutAttribute size = f->_vertical ? NSLayoutAttributeHeight : NSLayoutAttributeWidth;

    NSMutableArray *out = [NSMutableArray array];
    NSMutableArray *drawn = [NSMutableArray array];
    Predicate gaps[8];
    int gapCount = 0;
    BOOL fromEdge = [f take:'|'];
    if (fromEdge) {
        gapCount = [f connection:gaps];
        if (f->_standard) gaps[0].constant = STANDARD_MARGIN;
    }
    id last = nil;
    for (;;) {
        BOOL standard = NO;
        if (last) {
            if (![f next]) break;
            gapCount = [f connection:gaps];
            standard = f->_standard;
            BOOL toEdge = [f next] == '|';
            if (standard && toEdge) gaps[0].constant = STANDARD_MARGIN;
            if ([f take:'|']) {
                NSView *edge = bn_layout_item_view(last);
                if (edge == last) edge = edge.superview;
                if (!edge) [f fail:@"Unable to interpret '|' character, because the related view doesn't have a superview."];
                for (int i = 0; i < gapCount; i++)
                    [out addObject:backwards ? bn_format_constraint(last, trail, edge, trail, gaps[i])
                                             : bn_format_constraint(edge, trail, last, trail, gaps[i])];
                if ([f next]) [f fail:@"Nothing can follow the superview's edge."];
                break;
            }
        }
        [f expect:'['];
        NSUInteger start = f->_at;
        NSString *name = [f name];
        id view = name.length ? views[name] : nil;
        if (!view) {
            f->_at = start;
            [f fail:[NSString stringWithFormat:@"%@ is not a key in the views dictionary.", name]];
        }
        if (fromEdge && !last) {
            NSView *edge = bn_layout_item_view(view);
            if (edge == view) edge = edge.superview;
            if (!edge) [f fail:@"Unable to interpret '|' character, because the related view doesn't have a superview."];
            for (int i = 0; i < gapCount; i++)
                [out addObject:backwards ? bn_format_constraint(edge, lead, view, lead, gaps[i])
                                         : bn_format_constraint(view, lead, edge, lead, gaps[i])];
        } else if (last) {
            if (standard) gaps[0].constant = bn_layout_standard_gap(last, view, f->_vertical);
            BOOL baselines = f->_vertical && (options & NSLayoutFormatSpacingBaselineToBaseline);
            NSLayoutAttribute from = baselines ? NSLayoutAttributeLastBaseline : trail;
            NSLayoutAttribute to = baselines ? NSLayoutAttributeFirstBaseline : lead;
            for (int i = 0; i < gapCount; i++)
                [out addObject:backwards ? bn_format_constraint(last, from, view, to, gaps[i])
                                         : bn_format_constraint(view, to, last, from, gaps[i])];
        }
        if ([f take:'(']) {
            Predicate sizes[8];
            int n = [f predicates:sizes forSize:YES];
            for (int i = 0; i < n; i++)
                [out addObject:bn_format_constraint(view, size, sizes[i].view, sizes[i].view ? size : NSLayoutAttributeNotAnAttribute,
                                                    sizes[i])];
        }
        [f expect:']'];
        [drawn addObject:view];
        last = view;
    }

    Predicate same = {NSLayoutRelationEqual, 0, nil, NSLayoutPriorityRequired};
    for (NSLayoutAttribute a = NSLayoutAttributeLeft; a <= NSLayoutAttributeFirstBaseline; a++) {
        if (!(options & NSLayoutFormatAlignmentMask & (1UL << a))) continue;
        for (NSUInteger i = 1; i < drawn.count; i++) [out addObject:bn_format_constraint(drawn[i], a, drawn[i - 1], a, same)];
    }
    return out;
}

static BOOL is_check(NSView *v) {
    if (![v isKindOfClass:[NSButton class]]) return NO;
    NSButtonType type = [(NSButton *)v _bn_buttonType];
    return type == NSButtonTypeSwitch || type == NSButtonTypeRadio;
}
static BOOL is_bezel(NSView *v, NSBezelStyle style) {
    return [v isKindOfClass:[NSButton class]] && ![v isKindOfClass:[NSPopUpButton class]] && !is_check(v) &&
           ((NSButton *)v).isBordered && ((NSButton *)v).bezelStyle == style;
}
static BOOL is_label(NSView *v) {
    return [v isKindOfClass:[NSTextField class]] && !((NSTextField *)v).isBezeled && !((NSTextField *)v).isBordered;
}
/* 8 between most views, 20 to the superview's edge; buttons stand further
 * apart, and further from what is above or below them, and check boxes in a
 * column closer. The numbers are those Interface Builder writes. */
CGFloat bn_layout_standard_gap(id one, id other, BOOL vertical) {
    if (![one isKindOfClass:[NSView class]] || ![other isKindOfClass:[NSView class]]) return 8;
    NSView *a = one, *b = other;
    if (a.superview == b || b.superview == a) return 20;
    BOOL regular = [a isKindOfClass:[NSControl class]] ? ((NSControl *)a).controlSize == NSControlSizeRegular : YES;
    if ([b isKindOfClass:[NSControl class]]) regular = regular && ((NSControl *)b).controlSize == NSControlSizeRegular;
    BOOL pushA = is_bezel(a, NSBezelStylePush), pushB = is_bezel(b, NSBezelStylePush);
    if (vertical) {
        if (is_check(a) && is_check(b)) return 6;
        if (!regular) return 8;
        if (pushA && pushB) return 12;
        if (pushA || pushB) return is_label(a) || is_label(b) ? 8 : 20;
        BOOL popA = [a isKindOfClass:[NSPopUpButton class]], popB = [b isKindOfClass:[NSPopUpButton class]];
        return (popA && is_check(b)) || (popB && is_check(a)) ? 20 : 8;
    }
    if (is_bezel(a, NSBezelStyleHelpButton) || is_bezel(b, NSBezelStyleHelpButton)) return 12;
    return regular && pushA && pushB ? 12 : 8;
}
