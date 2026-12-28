/* The key view loop: which view Tab and Shift-Tab move the focus to. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <math.h>
#import "AppKitAssociated.h"

@interface BNWeakView : NSObject {
  @public
    __weak NSView *view;
}
@end
@implementation BNWeakView
+ (instancetype)boxWith:(NSView *)v {
    if (!v) return nil;
    BNWeakView *b = [self new];
    b->view = v;
    return b;
}
@end

static const char kNextKeyViewKey;
static const char kPrevKeyViewKey;

@interface NSView (BittenKeyViews)
- (void)_bn_setPreviousKeyView:(NSView *)v;
@end

@implementation NSView (BittenKeyViews)
- (BOOL)canBecomeKeyView {
    if (self.isHiddenOrHasHiddenAncestor || !self.acceptsFirstResponder) return NO;
    if ([self isKindOfClass:[NSControl class]] && !((NSControl *)self).isEnabled) return NO;
    return YES;
}
- (NSView *)nextKeyView {
    BNWeakView *b = objc_getAssociatedObject(self, &kNextKeyViewKey);
    return b ? b->view : nil;
}
- (NSView *)previousKeyView {
    BNWeakView *b = objc_getAssociatedObject(self, &kPrevKeyViewKey);
    return b ? b->view : nil;
}
- (void)_bn_setPreviousKeyView:(NSView *)v {
    objc_setAssociatedObject(self, &kPrevKeyViewKey, [BNWeakView boxWith:v], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)setNextKeyView:(NSView *)next {
    NSView *oldNext = self.nextKeyView;
    if (oldNext == next) return;
    if (oldNext && oldNext.previousKeyView == self) [oldNext _bn_setPreviousKeyView:nil];
    objc_setAssociatedObject(self, &kNextKeyViewKey, [BNWeakView boxWith:next], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (next) [next _bn_setPreviousKeyView:self];
}
- (NSView *)nextValidKeyView {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSView *v = self.nextKeyView;
    while (v && ![seen containsObject:v]) {
        [seen addObject:v];
        if (v.canBecomeKeyView) return v;
        if (v == self) break;
        v = v.nextKeyView;
    }
    return nil;
}
- (NSView *)previousValidKeyView {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSView *v = self.previousKeyView;
    while (v && ![seen containsObject:v]) {
        [seen addObject:v];
        if (v.canBecomeKeyView) return v;
        if (v == self) break;
        v = v.previousKeyView;
    }
    return nil;
}
@end

@implementation NSWindow (BittenKeyViews)
/* The key-view loop: eligible key views in reading order (top to bottom,
 * then left to right) through the window. */
static void bn_clear_key_view_links(NSView *v) {
    if (!v) return;
    objc_setAssociatedObject(v, &kNextKeyViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(v, &kPrevKeyViewKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (NSView *sub in v.subviews) bn_clear_key_view_links(sub);
}
static void bn_collect_key_views(NSView *v, NSMutableArray<NSView *> *out) {
    if (v.isHidden) return;
    BOOL takes = NO;
    if ([v isKindOfClass:[NSTextField class]]) {
        takes = ((NSTextField *)v).isEditable && ((NSTextField *)v).isEnabled && v.canBecomeKeyView;
    } else if ([v isKindOfClass:[NSTextView class]]) {
        takes = ((NSTextView *)v).isEditable && !((NSTextView *)v).isFieldEditor && v.canBecomeKeyView;
    } else if ([v isKindOfClass:[NSButton class]]) {
        takes = NO;
    } else if ([v isKindOfClass:[NSControl class]]) {
        static Class table;
        if (!table) table = NSClassFromString(@"NSTableView");
        takes = table && [v isKindOfClass:table] && ((NSControl *)v).isEnabled && v.canBecomeKeyView;
    } else {
        takes = v.canBecomeKeyView;
    }
    if (takes && v.window) [out addObject:v];
    for (NSView *sub in v.subviews) bn_collect_key_views(sub, out);
}
- (NSArray<NSView *> *)_bn_keyViewLoop {
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    if (self.contentView) bn_collect_key_views(self.contentView, views);
    [views sortUsingComparator:^NSComparisonResult(NSView *a, NSView *b) {
        NSRect ra = [a convertRect:a.bounds toView:nil], rb = [b convertRect:b.bounds toView:nil];
        CGFloat ta = NSMaxY(ra), tb = NSMaxY(rb); /* window coordinates: higher is nearer the top */
        if (fabs(ta - tb) > 1) return ta > tb ? NSOrderedAscending : NSOrderedDescending;
        if (NSMinX(ra) != NSMinX(rb)) return NSMinX(ra) < NSMinX(rb) ? NSOrderedAscending : NSOrderedDescending;
        return NSOrderedSame;
    }];
    return views;
}
/* The view that has focus: a text field being edited, not its field editor. */
- (NSView *)_bn_focusedKeyView {
    id fr = self.firstResponder;
    if ([fr isKindOfClass:[NSTextView class]] && ((NSTextView *)fr).isFieldEditor &&
        [((NSTextView *)fr).delegate isKindOfClass:[NSView class]])
        return (NSView *)((NSTextView *)fr).delegate;
    return [fr isKindOfClass:[NSView class]] ? fr : nil;
}
- (void)recalculateKeyViewLoop {
    /* Flush pending layout, rebuild the circular nextKeyView/previousKeyView
     * chain from live geometry, and migrate focus only if the currently
     * focused view was removed or hidden. */
    [self.contentView layoutSubtreeIfNeeded];
    bn_clear_key_view_links(self.contentView);
    NSArray<NSView *> *loop = [self _bn_keyViewLoop];
    for (NSUInteger i = 0; i < loop.count; i++) {
        loop[i].nextKeyView = loop[(i + 1) % loop.count];
    }
    NSView *focused = [self _bn_focusedKeyView];
    if (!focused) return;
    BOOL available = focused.window == self && !focused.isHiddenOrHasHiddenAncestor;
    if (!available) [self makeFirstResponder:loop.firstObject];
}
- (void)_bn_selectKeyView:(NSInteger)step {
    if (self.autorecalculatesKeyViewLoop) [self recalculateKeyViewLoop];
    NSView *focused = [self _bn_focusedKeyView];
    if (focused) {
        NSView *next = step > 0 ? focused.nextValidKeyView : focused.previousValidKeyView;
        if (next && next.window == self) {
            [self makeFirstResponder:next];
            return;
        }
    }
    NSArray<NSView *> *loop = [self _bn_keyViewLoop];
    if (!loop.count) return;
    NSUInteger at = [loop indexOfObjectIdenticalTo:focused];
    NSUInteger next = at == NSNotFound ? (step > 0 ? 0 : loop.count - 1)
                                       : (at + loop.count + (NSUInteger)(step > 0 ? 1 : loop.count - 1)) % loop.count;
    [self makeFirstResponder:loop[next]];
}
/* A view that becomes first responder may ask which way the focus came. */
static const char kSelectionDirectionKey;
static void bn_moving(NSWindow *w, NSInteger direction, void (^move)(void)) {
    objc_setAssociatedObject(w, &kSelectionDirectionKey, @(direction), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    move();
    objc_setAssociatedObject(w, &kSelectionDirectionKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSUInteger)keyViewSelectionDirection {
    return [objc_getAssociatedObject(self, &kSelectionDirectionKey) unsignedIntegerValue]; /* direct, next, previous */
}
- (void)selectNextKeyView:(id)sender { bn_moving(self, 1, ^{ [self _bn_selectKeyView:1]; }); }
- (void)selectPreviousKeyView:(id)sender { bn_moving(self, 2, ^{ [self _bn_selectKeyView:-1]; }); }
- (void)selectKeyViewFollowingView:(NSView *)view { bn_moving(self, 1, ^{ [self _bn_selectAfter:view]; }); }
- (void)selectKeyViewPrecedingView:(NSView *)view { bn_moving(self, 2, ^{ [self _bn_selectBefore:view]; }); }
- (void)_bn_selectAfter:(NSView *)view {
    if (self.autorecalculatesKeyViewLoop) [self recalculateKeyViewLoop];
    NSView *next = view.nextValidKeyView;
    if (next && next.window == self) {
        [self makeFirstResponder:next];
        return;
    }
    NSArray<NSView *> *loop = [self _bn_keyViewLoop];
    NSUInteger at = [loop indexOfObjectIdenticalTo:view];
    if (loop.count) [self makeFirstResponder:loop[at == NSNotFound ? 0 : (at + 1) % loop.count]];
}
- (void)_bn_selectBefore:(NSView *)view {
    if (self.autorecalculatesKeyViewLoop) [self recalculateKeyViewLoop];
    NSView *prev = view.previousValidKeyView;
    if (prev && prev.window == self) {
        [self makeFirstResponder:prev];
        return;
    }
    NSArray<NSView *> *loop = [self _bn_keyViewLoop];
    NSUInteger at = [loop indexOfObjectIdenticalTo:view];
    if (loop.count) [self makeFirstResponder:loop[at == NSNotFound ? loop.count - 1 : (at + loop.count - 1) % loop.count]];
}
@end
