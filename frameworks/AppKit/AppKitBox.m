/* NSBox. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <math.h>
#import "AppKitControlsPrivate.h"

@interface BNBoxState : NSObject {
  @public
    NSString *title;
    NSInteger titlePosition, boxType, borderType;
    NSColor *borderColor, *fillColor;
    CGFloat borderWidth, cornerRadius;
    NSSize contentViewMargins;
    BOOL transparent;
    NSView *contentView;
}
@end
@implementation BNBoxState
- (instancetype)init {
    if ((self = [super init])) {
        title = @"Box";
        borderWidth = 1;
        contentViewMargins = NSMakeSize(5, 5);
        titlePosition = 2; /* at the top */
    }
    return self;
}
@end
static const char kBoxKey;

@interface NSBox (BittenTitleFont)
@property (strong) NSFont *titleFont;
@end
@implementation NSBox (BittenBox)
- (BNBoxState *)_bn_bx { return assoc_box(self, &kBoxKey, [BNBoxState class]); }
- (NSString *)title { return self._bn_bx->title; }
- (void)setTitle:(NSString *)t { self._bn_bx->title = [t copy]; [self _bn_placeContent]; self.needsDisplay = YES; }
- (NSInteger)titlePosition { return self._bn_bx->titlePosition; }
- (void)setTitlePosition:(NSInteger)p {
    if (self.titlePosition == p) return;
    self._bn_bx->titlePosition = p;
    [self _bn_alignmentChanged];
}
- (NSInteger)boxType { return self._bn_bx->boxType; }
- (void)setBoxType:(NSInteger)t {
    if (self.boxType == t) return;
    self._bn_bx->boxType = t;
    [self _bn_alignmentChanged];
}
- (NSInteger)borderType { return self._bn_bx->borderType; }
- (void)setBorderType:(NSInteger)t { self._bn_bx->borderType = t; [self _bn_placeContent]; self.needsDisplay = YES; }
- (NSColor *)borderColor { return self._bn_bx->borderColor ?: [NSColor separatorColor]; }
- (void)setBorderColor:(NSColor *)c { self._bn_bx->borderColor = c; self.needsDisplay = YES; }
- (NSColor *)fillColor { return self._bn_bx->fillColor ?: [NSColor clearColor]; }
- (void)setFillColor:(NSColor *)c { self._bn_bx->fillColor = c; self.needsDisplay = YES; }
- (CGFloat)borderWidth { return self._bn_bx->borderWidth; }
- (void)setBorderWidth:(CGFloat)w { self._bn_bx->borderWidth = w; [self _bn_placeContent]; self.needsDisplay = YES; }
- (CGFloat)cornerRadius { return self._bn_bx->cornerRadius; }
- (void)setCornerRadius:(CGFloat)r { self._bn_bx->cornerRadius = r; self.needsDisplay = YES; }
- (NSSize)contentViewMargins { return self._bn_bx->contentViewMargins; }
- (void)setContentViewMargins:(NSSize)m { self._bn_bx->contentViewMargins = m; [self _bn_placeContent]; }
- (BOOL)isTransparent { return self._bn_bx->transparent; }
- (void)setTransparent:(BOOL)t {
    if (self.isTransparent == t) return;
    self._bn_bx->transparent = t;
    [self _bn_alignmentChanged];
}
- (void)_bn_alignmentChanged {
    [self _bn_placeContent];
    [self invalidateIntrinsicContentSize];
    self.needsDisplay = YES;
}
- (NSEdgeInsets)alignmentRectInsets {
    BNBoxState *s = self._bn_bx;
    /* A transparent primary group keeps the frame outside its alignment
     * rectangle, but its content reaches the frame, not an imaginary border. */
    if (s->boxType == 0 && s->transparent && !s->titlePosition) return NSEdgeInsetsMake(2, 3, 4, 3);
    return [super alignmentRectInsets];
}
/* The title of a plain box stands above its frame, or below it. */
- (NSDictionary *)_bn_titleAttributes {
    return @{NSFontAttributeName : self.titleFont, NSForegroundColorAttributeName : NSColor.labelColor};
}
- (CGFloat)_bn_titleHeight {
    BNBoxState *s = self._bn_bx;
    if (s->boxType != 0 || !s->titlePosition || !s->title.length) return 0;
    return ceil([s->title sizeWithAttributes:self._bn_titleAttributes].height) + 2;
}
- (NSRect)_bn_frameRect {
    NSRect r = self.bounds;
    CGFloat h = [self _bn_titleHeight];
    BOOL below = self._bn_bx->titlePosition >= 4;
    if (below != self.isFlipped) r.origin.y += h;
    r.size.height -= h;
    return r;
}
- (CGFloat)_bn_borderLine {
    BNBoxState *s = self._bn_bx;
    if (s->boxType == 0 && s->transparent) return 0;
    return s->boxType == 0 || s->borderType ? s->borderWidth : 0;
}
- (void)_bn_placeContent {
    BNBoxState *s = self._bn_bx;
    if (!s->contentView) return;
    CGFloat line = self._bn_borderLine;
    NSRect r = [self _bn_frameRect];
    CGFloat dx = MIN(r.size.width / 2, line + s->contentViewMargins.width),
            dy = MIN(r.size.height / 2, line + s->contentViewMargins.height);
    s->contentView.frame = NSInsetRect(r, MAX(0, dx), MAX(0, dy));
}
/* How far the content view is from the edges, for Auto Layout: a box it
 * sizes is as large as what is in it asks. */
- (BOOL)_bn_getInsets:(NSEdgeInsets *)insets ofSubview:(NSView *)v {
    BNBoxState *s = self._bn_bx;
    if (!v || v != s->contentView || self.translatesAutoresizingMaskIntoConstraints || !v.translatesAutoresizingMaskIntoConstraints)
        return NO;
    CGFloat dx = MAX(0, self._bn_borderLine + s->contentViewMargins.width);
    CGFloat dy = MAX(0, self._bn_borderLine + s->contentViewMargins.height), title = self._bn_titleHeight;
    BOOL below = s->titlePosition >= 4;
    *insets = NSEdgeInsetsMake(dy + (below ? 0 : title), dx, dy + (below ? title : 0), dx);
    return YES;
}
- (void)resizeSubviewsWithOldSize:(NSSize)old {
    [super resizeSubviewsWithOldSize:old];
    [self _bn_placeContent];
}
- (NSView *)contentView {
    BNBoxState *s = self._bn_bx;
    if (!s->contentView) {
        s->contentView = [[NSView alloc] initWithFrame:self.bounds];
        [self _bn_placeContent];
        [self addSubview:s->contentView];
    }
    return s->contentView;
}
- (void)setContentView:(NSView *)v {
    BNBoxState *s = self._bn_bx;
    [s->contentView removeFromSuperview];
    s->contentView = v;
    if (v) {
        [self _bn_placeContent];
        [self addSubview:v];
    }
}
- (void)sizeToFit {}
- (void)drawRect:(NSRect)dirty {
    BNBoxState *s = self._bn_bx;
    if (s->transparent) return;
    NSRect b = self.bounds;
    if (s->boxType == 2 /* NSBoxSeparator */) {
        [[NSColor separatorColor] setFill];
        /* one line, in the middle of however much room the box has */
        if (b.size.width >= b.size.height) b = NSMakeRect(b.origin.x, floor(NSMidY(b)), b.size.width, 1);
        else b = NSMakeRect(floor(NSMidX(b)), b.origin.y, 1, b.size.height);
        NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
        return;
    }
    if ([self _bn_titleHeight] > 0) {
        NSSize size = [s->title sizeWithAttributes:self._bn_titleAttributes];
        BOOL below = s->titlePosition >= 4;
        [s->title drawAtPoint:NSMakePoint(8, below != self.isFlipped ? 0 : NSMaxY(b) - ceil(size.height))
               withAttributes:self._bn_titleAttributes];
        b = [self _bn_frameRect];
    }
    if (s->boxType == 0 && !s->fillColor && !s->borderColor && b.size.width > 1 && b.size.height > 1) {
        NSBezierPath *frame = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:5 yRadius:5];
        [[NSColor.labelColor colorWithAlphaComponent:0.03] setFill];
        [frame fill];
        [NSColor.separatorColor setStroke];
        [frame stroke];
        return;
    }
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5)
                                                      xRadius:s->cornerRadius yRadius:s->cornerRadius];
    if (s->fillColor) { [s->fillColor setFill]; [p fill]; }
    if (s->borderWidth > 0 && s->borderColor) { [s->borderColor setStroke]; [p stroke]; }
}
static const char title_cell_key, title_font_key;
- (NSFont *)titleFont { return objc_getAssociatedObject(self, &title_font_key) ?: [NSFont systemFontOfSize:11]; }
- (void)setTitleFont:(NSFont *)f {
    objc_setAssociatedObject(self, &title_font_key, f, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.needsDisplay = YES;
}
- (id)titleCell {
    NSTextFieldCell *cell = objc_getAssociatedObject(self, &title_cell_key);
    if (!cell) {
        cell = [[NSTextFieldCell alloc] initTextCell:self.title ?: @""];
        objc_setAssociatedObject(self, &title_cell_key, cell, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    cell.stringValue = self.title ?: @"";
    cell.font = self.titleFont;
    return cell;
}
- (void)setFrameFromContentFrame:(NSRect)content {
    NSSize m = self.contentViewMargins;
    CGFloat line = self._bn_borderLine;
    self.frame = NSMakeRect(content.origin.x - m.width - line, content.origin.y - m.height - line,
                            content.size.width + 2 * (m.width + line), content.size.height + 2 * (m.height + line) + self._bn_titleHeight);
}
@end
