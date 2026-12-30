/* The layout pass, which solves a tree's constraints (AppKitSolver.m) and
 * sets frames.
 *
 * It works on the whole tree a view belongs to. Every item that a
 * constraint mentions, and every ancestor of such an item up to the root,
 * gets four variables: left, top, width and height in the root's
 * coordinates, y down. The root keeps its size. A view that translates its
 * autoresizing mask keeps its frame (moving or stretching with its
 * superview as the mask says); any other view gets its intrinsic size as
 * hugging and compression-resistance constraints at their priorities, and
 * is the one whose frame the solution sets. The variables are of frames;
 * anchors and intrinsic sizes are of alignment rectangles, and differ by the
 * view's insets. Stack views add constraints of
 * their own for their arranged views. */
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#import "AppKitLayoutPrivate.h"
#import "AppKitFieldEditor.h"
#include "AppKitSolver.h"

typedef struct {
    int var[8];
    double coef[8];
    int n;
    double c;
} Expr;

static void expr_add(Expr *e, int var, double coef) {
    for (int i = 0; i < e->n; i++)
        if (e->var[i] == var) { e->coef[i] += coef; return; }
    if (e->n < 8) { e->var[e->n] = var; e->coef[e->n] = coef; e->n++; }
}

/* The variables of one item: left, top, width, height (root coords, y down). */
typedef struct { int l, t, w, h; } Vars;

@interface BNLayoutPass : NSObject {
@public
    bn_solver *_s;
    NSMapTable *_items;          /* item -> NSData(Vars) */
    NSView *_root;
}
@end
@implementation BNLayoutPass
- (void)dealloc { bn_solver_free(_s); }
- (BOOL)_bn_has:(id)item { return [_items objectForKey:item] != nil; }
- (Vars)_bn_vars:(id)item {
    NSData *v = [_items objectForKey:item];
    Vars x = {0, 0, 0, 0};
    if (v) [v getBytes:&x length:sizeof x];
    return x;
}
- (void)_bn_addItem:(id)item {
    if (!item || [self _bn_has:item]) return;
    Vars x = {bn_solver_variable(_s), bn_solver_variable(_s), bn_solver_variable(_s), bn_solver_variable(_s)};
    [_items setObject:[NSData dataWithBytes:&x length:sizeof x] forKey:item];
}
@end

static double strength_of(NSLayoutPriority p) {
    if (p >= NSLayoutPriorityRequired) return BN_STRENGTH_REQUIRED;
    if (p < 1) p = 1;
    return pow(10.0, p / 100.0);
}

static void add(BNLayoutPass *P, Expr *e, int relation, NSLayoutPriority p) {
    bn_solver_add(P->_s, e->var, e->coef, e->n, e->c, relation, strength_of(p));
}

/* An anchor's value as an expression (scaled by k), into e. */
static BOOL anchor_expr(BNLayoutPass *P, NSLayoutAnchor *a, double k, Expr *e) {
    if (a->_from || a->_to) {
        return anchor_expr(P, a->_to, k, e) && anchor_expr(P, a->_from, -k, e);
    }
    id item = a->_item;
    if (a->_attr == NSLayoutAttributeFirstBaseline || a->_attr == NSLayoutAttributeLastBaseline)
        for (id in = item; in; in = [in isKindOfClass:[NSView class]] ? [in _bn_baselineViewLast:a->_attr == NSLayoutAttributeLastBaseline] : nil)
            if ([P _bn_has:in]) item = in;
    if (!item || ![P _bn_has:item]) return NO;
    Vars v = [P _bn_vars:item];
    NSView *view = [item isKindOfClass:[NSView class]] ? item : nil;
    NSEdgeInsets in = view ? view.alignmentRectInsets : NSEdgeInsetsZero;
    switch (a->_attr) {
    case NSLayoutAttributeLeft: case NSLayoutAttributeLeading: expr_add(e, v.l, k); e->c += k * in.left; break;
    case NSLayoutAttributeRight: case NSLayoutAttributeTrailing: expr_add(e, v.l, k); expr_add(e, v.w, k); e->c -= k * in.right; break;
    case NSLayoutAttributeTop: expr_add(e, v.t, k); e->c += k * in.top; break;
    case NSLayoutAttributeBottom: expr_add(e, v.t, k); expr_add(e, v.h, k); e->c -= k * in.bottom; break;
    case NSLayoutAttributeWidth: expr_add(e, v.w, k); e->c -= k * (in.left + in.right); break;
    case NSLayoutAttributeHeight: expr_add(e, v.h, k); e->c -= k * (in.top + in.bottom); break;
    case NSLayoutAttributeCenterX: expr_add(e, v.l, k); expr_add(e, v.w, k * 0.5); e->c += k * (in.left - in.right) / 2; break;
    case NSLayoutAttributeCenterY: expr_add(e, v.t, k); expr_add(e, v.h, k * 0.5); e->c += k * (in.top - in.bottom) / 2; break;
    case NSLayoutAttributeFirstBaseline:
        expr_add(e, v.t, k);
        e->c += k * (view ? in.top + view.firstBaselineOffsetFromTop : 0);
        break;
    case NSLayoutAttributeLastBaseline:
        expr_add(e, v.t, k);
        expr_add(e, v.h, k);
        e->c -= k * (view ? in.bottom + view.lastBaselineOffsetFromBottom : 0);
        break;
    default: return NO;
    }
    return YES;
}

static int layout_debug = -1;
static void add_constraint(BNLayoutPass *P, NSLayoutConstraint *c) {
    if (layout_debug < 0) layout_debug = getenv("BITTEN_LAYOUT_DEBUG") != NULL;
    Expr e = {{0}, {0}, 0, 0};
    if (!anchor_expr(P, c.firstAnchor, 1, &e) || (c.secondAnchor && !anchor_expr(P, c.secondAnchor, -c.multiplier, &e))) {
        if (layout_debug) fprintf(stderr, "layout: skipped (item not in the pass) %s\n", c.description.UTF8String);
        return;
    }
    e.c -= c.constant;
    int ok = bn_solver_add(P->_s, e.var, e.coef, e.n, e.c, (int)c.relation, strength_of(c.priority));
    if (!ok && layout_debug) fprintf(stderr, "layout: unsatisfiable, dropped %s\n", c.description.UTF8String);
}

/* var = constant, or a + coef*b = constant... small helpers. */
static void eq(BNLayoutPass *P, int a, double ka, int b, double kb, double c, NSLayoutPriority p) {
    Expr e = {{0}, {0}, 0, -c};
    expr_add(&e, a, ka);
    if (b) expr_add(&e, b, kb);
    add(P, &e, BN_EQ, p);
}

/* The bounds that constraints on a view's subviews go by. Scrolling is a change
 * of a clip view's bounds origin: a document pinned to the clip view's edges is
 * there when it is not scrolled, and moves when it is. */
static NSRect layout_bounds(NSView *v) {
    NSRect b = v.bounds;
    if ([v isKindOfClass:[NSClipView class]]) b.origin = NSZeroPoint;
    return b;
}

/* A view keeping its frame (and its autoresizing mask) relative to its superview. */
static void autoresizing(BNLayoutPass *P, NSView *v) {
    NSView *s = v.superview;
    Vars me = [P _bn_vars:v], sup = [P _bn_vars:s];
    NSRect f = v.frame, sb = layout_bounds(s);
    NSEdgeInsets in;
    if ([s _bn_getInsets:&in ofSubview:v]) {
        eq(P, me.l, 1, sup.l, -1, in.left, NSLayoutPriorityRequired);
        eq(P, me.t, 1, sup.t, -1, in.top, NSLayoutPriorityRequired);
        eq(P, me.w, 1, sup.w, -1, -(in.left + in.right), NSLayoutPriorityRequired);
        eq(P, me.h, 1, sup.h, -1, -(in.top + in.bottom), NSLayoutPriorityRequired);
        return;
    }
    NSAutoresizingMaskOptions m = v.autoresizingMask;
    /* x axis */
    CGFloat left = f.origin.x - sb.origin.x, right = sb.size.width - left - f.size.width;
    BOOL fl = m & NSViewMinXMargin, fw = m & NSViewWidthSizable, fr = m & NSViewMaxXMargin;
    if (fw && !fl && !fr) {
        eq(P, me.l, 1, sup.l, -1, left, NSLayoutPriorityRequired);
        eq(P, me.w, 1, sup.w, -1, -(left + right), NSLayoutPriorityRequired);
    } else {
        if (!fw) eq(P, me.w, 1, 0, 0, f.size.width, NSLayoutPriorityRequired);
        else eq(P, me.w, 1, sup.w, -(sb.size.width > 0 ? f.size.width / sb.size.width : 0), 0, NSLayoutPriorityRequired);
        if (fl && !fr) {                                   /* right margin fixed */
            Expr e = {{0}, {0}, 0, right};
            expr_add(&e, me.l, 1); expr_add(&e, me.w, 1); expr_add(&e, sup.l, -1); expr_add(&e, sup.w, -1);
            add(P, &e, BN_EQ, NSLayoutPriorityRequired);
        } else if (fl && fr && sb.size.width > 0) {        /* centre where it was, proportionally */
            Expr e = {{0}, {0}, 0, 0};
            expr_add(&e, me.l, 1); expr_add(&e, me.w, 0.5); expr_add(&e, sup.l, -1);
            expr_add(&e, sup.w, -(left + f.size.width / 2) / sb.size.width);
            add(P, &e, BN_EQ, NSLayoutPriorityRequired);
        } else {
            eq(P, me.l, 1, sup.l, -1, left, NSLayoutPriorityRequired);
        }
    }
    /* y axis, in top-down terms */
    CGFloat top, bottom;
    BOOL ft, fb;
    if (s.isFlipped) {
        top = f.origin.y - sb.origin.y;
        ft = m & NSViewMinYMargin;
        fb = m & NSViewMaxYMargin;
    } else {
        top = sb.size.height - (f.origin.y - sb.origin.y) - f.size.height;
        ft = m & NSViewMaxYMargin;
        fb = m & NSViewMinYMargin;
    }
    bottom = sb.size.height - top - f.size.height;
    BOOL fh = m & NSViewHeightSizable;
    if (fh && !ft && !fb) {
        eq(P, me.t, 1, sup.t, -1, top, NSLayoutPriorityRequired);
        eq(P, me.h, 1, sup.h, -1, -(top + bottom), NSLayoutPriorityRequired);
    } else {
        if (!fh) eq(P, me.h, 1, 0, 0, f.size.height, NSLayoutPriorityRequired);
        else eq(P, me.h, 1, sup.h, -(sb.size.height > 0 ? f.size.height / sb.size.height : 0), 0, NSLayoutPriorityRequired);
        if (ft && !fb) {                                   /* bottom margin fixed */
            Expr e = {{0}, {0}, 0, bottom};
            expr_add(&e, me.t, 1); expr_add(&e, me.h, 1); expr_add(&e, sup.t, -1); expr_add(&e, sup.h, -1);
            add(P, &e, BN_EQ, NSLayoutPriorityRequired);
        } else if (ft && fb && sb.size.height > 0) {
            Expr e = {{0}, {0}, 0, 0};
            expr_add(&e, me.t, 1); expr_add(&e, me.h, 0.5); expr_add(&e, sup.t, -1);
            expr_add(&e, sup.h, -(top + f.size.height / 2) / sb.size.height);
            add(P, &e, BN_EQ, NSLayoutPriorityRequired);
        } else {
            eq(P, me.t, 1, sup.t, -1, top, NSLayoutPriorityRequired);
        }
    }
}

/* A scroll view places its clip view and scrollers itself, whatever they say. */
static BOOL keeps_frame(NSView *v) {
    if (v.translatesAutoresizingMaskIntoConstraints) return YES;
    if (![v.superview isKindOfClass:[NSScrollView class]]) return NO;
    NSScrollView *s = (NSScrollView *)v.superview;
    return v == s.contentView || v == s.verticalScroller || v == s.horizontalScroller;
}

/* The weakest wish: stay where it is in its superview, so an unconstrained
 * edge does not move. */
static void stay(BNLayoutPass *P, NSView *v) {
    Vars x = [P _bn_vars:v];
    NSView *s = v.superview;
    NSRect f = v == P->_root || !s ? v.bounds : v.frame, sb = layout_bounds(s);
    if (v == P->_root || !s) f.origin = sb.origin = NSZeroPoint;
    else if (!s.isFlipped) f.origin.y = sb.origin.y + sb.size.height - (f.origin.y - sb.origin.y) - f.size.height;
    Vars sup = v == P->_root || !s ? x : [P _bn_vars:s];
    int at[2] = {x.l, x.t}, from[2] = {sup.l, sup.t}, size[2] = {x.w, x.h};
    double off[2] = {f.origin.x - sb.origin.x, f.origin.y - sb.origin.y}, len[2] = {f.size.width, f.size.height};
    /* a document lies on the bottom of a clip view that is not flipped */
    BOOL onBottom = v != P->_root && !s.isFlipped && [s isKindOfClass:[NSClipView class]];
    for (int i = 0; i < 2; i++) {
        Expr e = {{0}, {0}, 0, -off[i]};
        expr_add(&e, at[i], 1);
        if (from[i] != at[i]) expr_add(&e, from[i], -1);
        if (i && onBottom) {
            e.c = v.frame.origin.y - sb.origin.y;
            expr_add(&e, x.h, 1);
            expr_add(&e, sup.h, -1);
        }
        bn_solver_add(P->_s, e.var, e.coef, e.n, e.c, BN_EQ, 1.0e-3);
        double one = 1;
        bn_solver_add(P->_s, &size[i], &one, 1, -len[i], BN_EQ, 1.0e-3);
    }
}

static void intrinsic(BNLayoutPass *P, NSView *v) {
    Vars x = [P _bn_vars:v];
    stay(P, v);
    NSSize s = v.intrinsicContentSize;
    NSEdgeInsets in = v.alignmentRectInsets;
    if (s.width != NSViewNoIntrinsicMetric && s.width >= 0) {
        Expr e = {{x.w}, {1}, 1, -(s.width + in.left + in.right)};
        add(P, &e, BN_LE, [v contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationHorizontal]);
        add(P, &e, BN_GE, [v contentCompressionResistancePriorityForOrientation:NSLayoutConstraintOrientationHorizontal]);
    }
    if (s.height != NSViewNoIntrinsicMetric && s.height >= 0) {
        Expr e = {{x.h}, {1}, 1, -(s.height + in.top + in.bottom)};
        add(P, &e, BN_LE, [v contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationVertical]);
        add(P, &e, BN_GE, [v contentCompressionResistancePriorityForOrientation:NSLayoutConstraintOrientationVertical]);
    }
    /* Sizes are never negative. */
    Expr w = {{x.w}, {1}, 1, 0}, h = {{x.h}, {1}, 1, 0};
    add(P, &w, BN_GE, NSLayoutPriorityRequired);
    add(P, &h, BN_GE, NSLayoutPriorityRequired);
}

static unsigned rearranged;

/* The position of v under root as subview indices from the top, or nil if
 * v is not in root's tree. Sorting these orders views as a depth-first walk
 * from root would meet them (a view before its subviews). */
static NSArray<NSNumber *> *tree_path(NSView *v, NSView *root) {
    NSMutableArray *path = [NSMutableArray array];
    for (; v != root; v = v.superview) {
        NSView *up = v.superview;
        if (!up) return nil;
        [path insertObject:@([up.subviews indexOfObjectIdenticalTo:v]) atIndex:0];
    }
    return path;
}

/* The constraints of root's tree, in depth-first order: those of the views
 * that hold or make constraints, found from the few such views rather than
 * by visiting every view. */
static void collect(NSView *root, NSMutableArray *out) {
    CFIndex n = bn_layout_sources ? CFSetGetCount(bn_layout_sources) : 0;
    if (!n) return;
    const void **views = malloc(n * sizeof *views);
    CFSetGetValues(bn_layout_sources, views);
    NSMutableArray *found = [NSMutableArray array];
    for (CFIndex i = 0; i < n; i++) {
        NSView *v = (__bridge NSView *)views[i];
        NSArray *path = tree_path(v, root);
        if (path) [found addObject:@[ path, v ]];
    }
    free(views);
    [found sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
        NSArray *p = a[0], *q = b[0];
        for (NSUInteger i = 0; i < p.count && i < q.count; i++) {
            NSComparisonResult r = [p[i] compare:q[i]];
            if (r != NSOrderedSame) return r;
        }
        return p.count < q.count ? NSOrderedAscending : p.count > q.count ? NSOrderedDescending : NSOrderedSame;
    }];
    for (NSArray *pair in found) {
        NSView *v = pair[1];
        NSArray *mine = objc_getAssociatedObject(v, &bn_constraints_key);
        if (mine.count) [out addObjectsFromArray:mine];
        NSArray *g = [v _bn_generatedConstraints];
        if (g) [out addObjectsFromArray:g];
    }
}

static BOOL in_tree(NSView *v, NSView *root) {
    for (; v; v = v.superview) if (v == root) return YES;
    return NO;
}

static void add_with_ancestors(BNLayoutPass *P, NSView *v) {
    for (; v; v = v.superview) {
        if ([P _bn_has:v]) return;
        [P _bn_addItem:v];
    }
}

static void place(BNLayoutPass *P, NSView *v) {
    for (NSView *sub in v.subviews) {
        if ([P _bn_has:sub] && !keeps_frame(sub)) {
            Vars me = [P _bn_vars:sub], sup = [P _bn_vars:v];
            double l = bn_solver_value(P->_s, me.l), t = bn_solver_value(P->_s, me.t);
            double w = fmax(0, bn_solver_value(P->_s, me.w)), h = fmax(0, bn_solver_value(P->_s, me.h));
            double sl = bn_solver_value(P->_s, sup.l), st = bn_solver_value(P->_s, sup.t);
            double sh = bn_solver_value(P->_s, sup.h);
            NSRect sb = layout_bounds(v);
            double x = l - sl + sb.origin.x;
            double y = v.isFlipped ? t - st + sb.origin.y : (st + sh) - (t + h) + sb.origin.y;
            NSRect f = NSMakeRect(round(x * 2) / 2, round(y * 2) / 2, round(w * 2) / 2, round(h * 2) / 2);
            NSRect old = sub.frame;
            if (fabs(old.origin.x - f.origin.x) > 0.01 || fabs(old.origin.y - f.origin.y) > 0.01 ||
                fabs(old.size.width - f.size.width) > 0.01 || fabs(old.size.height - f.size.height) > 0.01)
                sub.frame = f;
        }
        place(P, sub);
    }
}

/* Text that wraps learns its width only from a solution, and its height from
 * its width: YES when some text is another height in the width it got, so
 * that the constraints are to be solved again. */
static BOOL text_wrapped(BNLayoutPass *P) {
    BOOL again = NO;
    for (id item in P->_items)
        if ([item isKindOfClass:[NSTextField class]] && !keeps_frame(item) &&
            [(NSTextField *)item _bn_laidOutInWidth:bn_solver_value(P->_s, [P _bn_vars:item].w)])
            again = YES;
    return again;
}

static void place_guides(BNLayoutPass *P) {
    for (id item in P->_items) {
        if (![item isKindOfClass:[NSLayoutGuide class]]) continue;
        NSLayoutGuide *g = item;
        NSView *o = g.owningView;
        if (!o || ![P _bn_has:o]) continue;
        Vars me = [P _bn_vars:g], ov = [P _bn_vars:o];
        double l = bn_solver_value(P->_s, me.l) - bn_solver_value(P->_s, ov.l);
        double t = bn_solver_value(P->_s, me.t) - bn_solver_value(P->_s, ov.t);
        double w = bn_solver_value(P->_s, me.w), h = bn_solver_value(P->_s, me.h);
        double oh = bn_solver_value(P->_s, ov.h);
        [g _bn_setFrame:NSMakeRect(l, o.isFlipped ? t : oh - t - h, w, h)];
    }
}

static BOOL in_pass;

/* A view that places its own subviews (split views) moved them: what was
 * solved from their old frames is solved again. */
void bn_layout_note_rearranged(void) { rearranged++; }

static BOOL anchor_in_tree(NSLayoutAnchor *a, NSView *root) {
    if (!a) return YES;
    if (a->_from || a->_to) return anchor_in_tree(a->_from, root) && anchor_in_tree(a->_to, root);
    NSView *v = bn_layout_item_view(a->_item);
    return v && in_tree(v, root);
}

static void register_anchor_items(BNLayoutPass *P, NSLayoutAnchor *a) {
    if (!a) return;
    if (a->_from || a->_to) {
        register_anchor_items(P, a->_from);
        register_anchor_items(P, a->_to);
        return;
    }
    id item = a->_item;
    if (!item) return;
    if ([item isKindOfClass:[NSLayoutGuide class]]) {
        add_with_ancestors(P, ((NSLayoutGuide *)item).owningView);
        [P _bn_addItem:item];
    } else {
        add_with_ancestors(P, item);
    }
}

/* A window's own size holds more firmly than a view hugs its content (250)
 * and less than it resists being squeezed (750): 500 on macOS. The wishes
 * of a pass add up here, so it has the weight of some thousand huggings. */
static const NSLayoutPriority kWindowHold = 600;

@interface NSWindow (BittenLayout) /* AppKitWindow.m */
- (BOOL)_bn_followsContent;
- (void)_bn_contentWantsClientSize:(NSSize)size;
@end

static void solve(NSView *root) {
    @autoreleasepool {
        NSMutableArray *all = [NSMutableArray array];
        collect(root, all);
        if (all.count) {
            BNLayoutPass *P = [BNLayoutPass new];
            P->_s = bn_solver_new();
            P->_items = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality |
                                                           NSPointerFunctionsStrongMemory
                                              valueOptions:NSPointerFunctionsStrongMemory];
            P->_root = root;
            NSMutableArray *usable = [NSMutableArray array];
            for (NSLayoutConstraint *c in all) {
                if (!c.firstAnchor || !anchor_in_tree(c.firstAnchor, root) ||
                    (c.secondAnchor && !anchor_in_tree(c.secondAnchor, root)))
                    continue;
                [usable addObject:c];
                register_anchor_items(P, c.firstAnchor);
                register_anchor_items(P, c.secondAnchor);
            }
            /* Structure: the root's size, frames kept by masks, intrinsic sizes, guides. */
            NSArray *items = [[P->_items keyEnumerator] allObjects];
            NSWindow *window = root.window;
            NSView *content = window.contentView;
            BOOL follows = content && content.superview == root && [P _bn_has:content] && [window _bn_followsContent];
            NSLayoutPriority hold = follows ? kWindowHold : NSLayoutPriorityRequired;
            NSSize size = root.bounds.size;
            for (id item in items) {
                Vars x = [P _bn_vars:item];
                if (item == root) {
                    eq(P, x.l, 1, 0, 0, 0, NSLayoutPriorityRequired);
                    eq(P, x.t, 1, 0, 0, 0, NSLayoutPriorityRequired);
                    eq(P, x.w, 1, 0, 0, size.width, hold);
                    eq(P, x.h, 1, 0, 0, size.height, hold);
                } else if (follows && item == content) {
                    Vars r = [P _bn_vars:root];
                    NSRect f = content.frame;
                    eq(P, x.l, 1, 0, 0, f.origin.x, NSLayoutPriorityRequired);
                    eq(P, x.t, 1, 0, 0, size.height - NSMaxY(f), NSLayoutPriorityRequired);
                    eq(P, x.w, 1, r.w, -1, f.size.width - size.width, NSLayoutPriorityRequired);
                    eq(P, x.h, 1, r.h, -1, f.size.height - size.height, NSLayoutPriorityRequired);
                } else if ([item isKindOfClass:[NSLayoutGuide class]]) {
                    NSLayoutGuide *g = item;
                    NSView *o = g.owningView;
                    Vars ov = [P _bn_vars:o];
                    NSEdgeInsets in = NSEdgeInsetsZero;
                    if (g == objc_getAssociatedObject(o, &bn_safe_guide_key)) in = o.safeAreaInsets;
                    BOOL builtIn = g == objc_getAssociatedObject(o, &bn_safe_guide_key) ||
                                   g == objc_getAssociatedObject(o, &bn_margins_guide_key);
                    if (builtIn) {
                        eq(P, x.l, 1, ov.l, -1, in.left, NSLayoutPriorityRequired);
                        eq(P, x.t, 1, ov.t, -1, in.top, NSLayoutPriorityRequired);
                        eq(P, x.w, 1, ov.w, -1, -(in.left + in.right), NSLayoutPriorityRequired);
                        eq(P, x.h, 1, ov.h, -1, -(in.top + in.bottom), NSLayoutPriorityRequired);
                    }
                } else {
                    NSView *v = item;
                    if (keeps_frame(v)) autoresizing(P, v);
                    else intrinsic(P, v);
                }
            }
            if (layout_debug > 0)
                fprintf(stderr, "layout: pass over %s: %lu constraints, %lu usable, %lu items\n",
                        object_getClassName(root), (unsigned long)all.count, (unsigned long)usable.count,
                        (unsigned long)P->_items.count);
            for (NSLayoutConstraint *c in usable) add_constraint(P, c);
            if (text_wrapped(P)) rearranged++;
            else if (follows) {
                Vars r = [P _bn_vars:root];
                NSSize want = NSMakeSize(ceil(bn_solver_value(P->_s, r.w) - 0.01), ceil(bn_solver_value(P->_s, r.h) - 0.01));
                if (fabs(want.width - size.width) > 0.5 || fabs(want.height - size.height) > 0.5) {
                    [window _bn_contentWantsClientSize:want];
                    rearranged++;
                    return;
                }
            }
            place(P, root);
            place_guides(P);
        }
    }
}

/* Solves the constraints of the tree rooted at root and sets frames. */
void bn_layout_tree(NSView *root) {
    if (in_pass || !root) return;
    if (layout_debug < 0) layout_debug = getenv("BITTEN_LAYOUT_DEBUG") != NULL;
    in_pass = YES;
    [root updateConstraintsForSubtreeIfNeeded];
    for (int i = 0; i < 4; i++) {
        unsigned before = rearranged;
        solve(root);
        if (rearranged == before) break;
    }
    in_pass = NO;
}

/* Minimum size of `root` that satisfies all constraints in its subtree,
 * without mutating any view frames. Matches AppKit's -[NSView fittingSize]. */
static NSSize fitting_size(NSView *root, NSSize def, NSSize near, NSLayoutPriority hold);
/* Weaker than hugging (250) and compression resistance (750). */
static const NSLayoutPriority kCompression = 50, kWindowSize = 500;
NSSize bn_fitting_size(NSView *root) {
    if (!root) return NSZeroSize;
    NSSize fallback = root.intrinsicContentSize;
    NSSize def = NSMakeSize(fallback.width == NSViewNoIntrinsicMetric ? root.frame.size.width : fallback.width,
                            fallback.height == NSViewNoIntrinsicMetric ? root.frame.size.height : fallback.height);
    if (in_pass) return def;
    [root updateConstraintsForSubtreeIfNeeded];
    return fitting_size(root, def, NSZeroSize, kCompression);
}
/* The size a pane's contents ask for by their constraints, zero when there
 * are none; asked during a pass. */
NSSize bn_layout_content_size(NSView *pane) { return fitting_size(pane, NSZeroSize, NSZeroSize, kCompression); }
/* The size a window's content takes when it had `size`: that one, but where
 * the constraints that go before a window's own size want another. */
NSSize bn_layout_size_near(NSView *content, NSSize size) {
    if (in_pass) return size;
    [content updateConstraintsForSubtreeIfNeeded];
    return fitting_size(content, size, size, kWindowSize);
}
static NSSize fitting_size_once(NSView *root, NSSize def, NSSize near, NSLayoutPriority hold, BOOL *again);
static NSSize fitting_size(NSView *root, NSSize def, NSSize near, NSLayoutPriority hold) {
    BOOL again = NO;
    NSSize s = fitting_size_once(root, def, near, hold, &again);
    for (int i = 0; again && i < 3; i++) {
        again = NO;
        s = fitting_size_once(root, def, near, hold, &again);
    }
    return s;
}
static NSSize fitting_size_once(NSView *root, NSSize def, NSSize near, NSLayoutPriority hold, BOOL *again) {
    @autoreleasepool {
        NSMutableArray *all = [NSMutableArray array];
        collect(root, all);
        if (!all.count) return def;
        BNLayoutPass *P = [BNLayoutPass new];
        P->_s = bn_solver_new();
        P->_items = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality |
                                                       NSPointerFunctionsStrongMemory
                                          valueOptions:NSPointerFunctionsStrongMemory];
        P->_root = root;
        NSMutableArray *usable = [NSMutableArray array];
        for (NSLayoutConstraint *c in all) {
            if (!c.firstAnchor || !anchor_in_tree(c.firstAnchor, root) ||
                (c.secondAnchor && !anchor_in_tree(c.secondAnchor, root)))
                continue;
            [usable addObject:c];
            register_anchor_items(P, c.firstAnchor);
            register_anchor_items(P, c.secondAnchor);
        }
        if (!usable.count) return def;
        Vars rv = [P _bn_vars:root];
        NSArray *items = [[P->_items keyEnumerator] allObjects];
        for (id item in items) {
            Vars x = [P _bn_vars:item];
            if (item == root) {
                eq(P, x.l, 1, 0, 0, 0, NSLayoutPriorityRequired);
                eq(P, x.t, 1, 0, 0, 0, NSLayoutPriorityRequired);
                Expr w0 = {{x.w}, {1}, 1, 0}, h0 = {{x.h}, {1}, 1, 0};
                add(P, &w0, BN_GE, NSLayoutPriorityRequired);
                add(P, &h0, BN_GE, NSLayoutPriorityRequired);
                eq(P, x.w, 1, 0, 0, near.width, hold);
                eq(P, x.h, 1, 0, 0, near.height, hold);
                NSSize isz = root.intrinsicContentSize;
                NSEdgeInsets in = root.alignmentRectInsets;
                if (isz.width != NSViewNoIntrinsicMetric && isz.width >= 0) {
                    Expr e = {{x.w}, {1}, 1, -(isz.width + in.left + in.right)};
                    add(P, &e, BN_LE, [root contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationHorizontal]);
                    add(P, &e, BN_GE, [root contentCompressionResistancePriorityForOrientation:NSLayoutConstraintOrientationHorizontal]);
                }
                if (isz.height != NSViewNoIntrinsicMetric && isz.height >= 0) {
                    Expr e = {{x.h}, {1}, 1, -(isz.height + in.top + in.bottom)};
                    add(P, &e, BN_LE, [root contentHuggingPriorityForOrientation:NSLayoutConstraintOrientationVertical]);
                    add(P, &e, BN_GE, [root contentCompressionResistancePriorityForOrientation:NSLayoutConstraintOrientationVertical]);
                }
            } else if ([item isKindOfClass:[NSLayoutGuide class]]) {
                NSLayoutGuide *g = item;
                NSView *o = g.owningView;
                Vars ov = [P _bn_vars:o];
                NSEdgeInsets in = NSEdgeInsetsZero;
                if (g == objc_getAssociatedObject(o, &bn_safe_guide_key)) in = o.safeAreaInsets;
                BOOL builtIn = g == objc_getAssociatedObject(o, &bn_safe_guide_key) ||
                               g == objc_getAssociatedObject(o, &bn_margins_guide_key);
                if (builtIn) {
                    eq(P, x.l, 1, ov.l, -1, in.left, NSLayoutPriorityRequired);
                    eq(P, x.t, 1, ov.t, -1, in.top, NSLayoutPriorityRequired);
                    eq(P, x.w, 1, ov.w, -1, -(in.left + in.right), NSLayoutPriorityRequired);
                    eq(P, x.h, 1, ov.h, -1, -(in.top + in.bottom), NSLayoutPriorityRequired);
                }
            } else {
                NSView *v = item;
                if (keeps_frame(v)) autoresizing(P, v);
                else intrinsic(P, v);
            }
        }
        for (NSLayoutConstraint *c in usable) add_constraint(P, c);
        *again = text_wrapped(P);
        CGFloat w = bn_solver_value(P->_s, rv.w);
        CGFloat h = bn_solver_value(P->_s, rv.h);
        if (w < 0 || isnan(w)) w = 0;
        if (h < 0 || isnan(h)) h = 0;
        return NSMakeSize(ceil(w), ceil(h));
    }
}
