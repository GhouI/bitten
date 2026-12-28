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
/* The view inside this one whose baseline is its own (stack views), or nil. */
- (NSView *)_bn_baselineViewLast:(BOOL)last;
/* Whether the view keeps `v` at these distances from its own edges. */
- (BOOL)_bn_getInsets:(NSEdgeInsets *)insets ofSubview:(NSView *)v;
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
/* The constraints a visual format string draws (AppKitVisualFormat.m). */
NSArray<NSLayoutConstraint *> *bn_layout_visual_format(NSString *format, NSLayoutFormatOptions options, NSDictionary *metrics,
                                                       NSDictionary *views);
/* The standard gap between two views, or a view and the superview it is in:
 * Interface Builder's "standard value", and "-" in a visual format. */
CGFloat bn_layout_standard_gap(id one, id other, BOOL vertical);
NSSize bn_layout_content_size(NSView *pane);
/* Has the view's window laid out and drawn again. */
void bn_layout_schedule(NSView *v);
