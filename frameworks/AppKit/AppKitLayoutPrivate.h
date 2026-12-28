/* What Auto Layout's parts share: AppKitLayout.m (anchors, constraints and
 * guides), AppKitLayoutPass.m (solving them) and AppKitStackView.m. */
#import <AppKit/AppKit.h>
#import <AppKit/AppKitLayout.h>

@interface NSLayoutConstraint (BNPrivate)
- (instancetype)initWithBNFirst:(NSLayoutAnchor *)first relation:(NSLayoutRelation)r second:(NSLayoutAnchor *)second
                   multiplier:(CGFloat)m constant:(CGFloat)c;
- (void)_bn_setHolder:(NSView *)v active:(BOOL)a;
- (NSView *)_bn_holder;
@end
@interface NSLayoutGuide (BNPrivate)
- (void)_bn_setFrame:(NSRect)f;
@end
@interface NSView (BNLayoutPrivate)
- (NSMutableArray *)_bn_constraintStore;
- (NSArray<NSLayoutConstraint *> *)_bn_generatedConstraints;
@end
@interface NSLayoutAnchor () {
@public
    __weak id _item;
    NSLayoutAttribute _attr;
    NSLayoutAnchor *_from, *_to;  /* an offset anchor: to - from */
}
@end

/* On a view: its constraints, and its safe area's and margins' guides. */
extern const char bn_constraints_key, bn_safe_guide_key, bn_margins_guide_key;
/* Views that hold constraints or make their own. */
extern CFMutableSetRef bn_layout_sources;
void bn_layout_note_source(NSView *v);
/* The view an item is, or the one a guide belongs to. */
NSView *bn_layout_item_view(id item);
/* Has the view's window laid out and drawn again. */
void bn_layout_schedule(NSView *v);
