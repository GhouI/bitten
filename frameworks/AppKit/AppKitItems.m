/* Menu item badges, the search toolbar item, and the cells that draw text
 * attachments. */
#import <AppKit/AppKit.h>
#import "AppKitAssociated.h"
#import "AppKitItemsPrivate.h"
#include <math.h>

/* ---- badges ---- */

@implementation NSMenuItemBadge {
    NSString *_string;
}
@synthesize itemCount = _itemCount, type = _type;
+ (instancetype)updatesWithCount:(NSInteger)n { return [[self alloc] initWithCount:n type:NSMenuItemBadgeTypeUpdates]; }
+ (instancetype)newItemsWithCount:(NSInteger)n { return [[self alloc] initWithCount:n type:NSMenuItemBadgeTypeNewItems]; }
+ (instancetype)alertsWithCount:(NSInteger)n { return [[self alloc] initWithCount:n type:NSMenuItemBadgeTypeAlerts]; }
- (instancetype)initWithCount:(NSInteger)count { return [self initWithCount:count type:NSMenuItemBadgeTypeNone]; }
- (instancetype)initWithCount:(NSInteger)count type:(NSMenuItemBadgeType)type {
    if (!(self = [super init])) return nil;
    _itemCount = count;
    _type = type;
    return self;
}
- (instancetype)initWithString:(NSString *)string {
    if (!(self = [self initWithCount:0])) return nil;
    _string = [string copy];
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
/* What the menu shows. */
- (NSString *)stringValue {
    if (_string) return _string;
    BOOL one = _itemCount == 1;
    switch (_type) {
    case NSMenuItemBadgeTypeUpdates: return [NSString stringWithFormat:one ? @"%ld update" : @"%ld updates", (long)_itemCount];
    case NSMenuItemBadgeTypeNewItems: return [NSString stringWithFormat:one ? @"%ld new item" : @"%ld new items", (long)_itemCount];
    case NSMenuItemBadgeTypeAlerts: return [NSString stringWithFormat:one ? @"%ld alert" : @"%ld alerts", (long)_itemCount];
    default: return [NSString stringWithFormat:@"%ld", (long)_itemCount];
    }
}
@end

@implementation NSMenuItem (NSMenuItemBadge)
- (NSMenuItemBadge *)badge { return assoc(self, @selector(badge)); }
- (void)setBadge:(NSMenuItemBadge *)b { set_assoc(self, @selector(badge), [b copy]); }
@end

static NSDictionary *badge_text(NSColor *color) {
    return @{NSFontAttributeName : [NSFont systemFontOfSize:11 weight:NSFontWeightMedium], NSForegroundColorAttributeName : color};
}
CGFloat bn_menu_badge_width(NSMenuItem *item) {
    NSString *s = item.badge.stringValue;
    return s.length ? ceil([s sizeWithAttributes:badge_text(NSColor.labelColor)].width) + 12 : 0;
}
void bn_menu_badge_draw(NSMenuItem *item, CGFloat right, NSRect row, NSColor *color) {
    CGFloat w = bn_menu_badge_width(item);
    if (!w) return;
    NSRect r = NSMakeRect(right - w, floor(NSMidY(row) - 7.5), w, 15);
    [[color colorWithAlphaComponent:0.14] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:7.5 yRadius:7.5] fill];
    NSDictionary *text = badge_text(color);
    NSSize s = [item.badge.stringValue sizeWithAttributes:text];
    [item.badge.stringValue drawAtPoint:NSMakePoint(r.origin.x + 6, NSMidY(r) - s.height / 2) withAttributes:text];
}

/* ---- the search field in a toolbar ---- */

static const char kSearchItem;

@implementation NSSearchToolbarItem {
    NSSearchField *_field;
}
@synthesize resignsFirstResponderWithCancel = _resigns, preferredWidthForSearchField = _width;
- (instancetype)initWithItemIdentifier:(NSToolbarItemIdentifier)identifier {
    if (!(self = [super initWithItemIdentifier:identifier])) return nil;
    _resigns = YES;
    _width = 200;
    self.searchField = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, _width, 22)];
    return self;
}
- (NSSearchField *)searchField { return _field; }
- (void)setSearchField:(NSSearchField *)field {
    if (_field) set_assoc(_field, &kSearchItem, nil);
    _field = field;
    if (field) set_assoc(field, &kSearchItem, [NSValue valueWithNonretainedObject:self]);
    [self _bn_size];
    self.view = field;
}
- (void)dealloc { set_assoc(_field, &kSearchItem, nil); }
- (void)_bn_size {
    NSSize s = _field.frame.size;
    if (_field) [_field setFrameSize:NSMakeSize(_width, s.height > 0 ? s.height : 22)];
}
- (void)setPreferredWidthForSearchField:(CGFloat)w {
    _width = w;
    [self _bn_size];
    _field.superview.needsLayout = YES;
}
- (void)beginSearchInteraction { [_field.window makeFirstResponder:_field]; }
- (void)endSearchInteraction {
    if (_field.currentEditor || _field.window.firstResponder == _field) [_field.window makeFirstResponder:nil];
}
@end

void bn_search_cancelled(NSSearchField *field) {
    NSSearchToolbarItem *item = [assoc(field, &kSearchItem) nonretainedObjectValue];
    if (item.resignsFirstResponderWithCancel) [item endSearchInteraction];
}

/* ---- attachments ---- */

@implementation NSTextAttachmentCell {
    __unsafe_unretained NSTextAttachment *_attachment;
}
- (NSTextAttachment *)attachment { return _attachment; }
- (void)setAttachment:(NSTextAttachment *)a { _attachment = a; }
- (NSImage *)image { return [super image] ?: _attachment.image; }
- (NSSize)cellSize {
    NSImage *i = self.image;
    return i ? i.size : [super cellSize];
}
- (NSPoint)cellBaselineOffset { return NSZeroPoint; }
- (NSRect)cellFrameForTextContainer:(NSTextContainer *)container proposedLineFragment:(NSRect)line glyphPosition:(NSPoint)at
                     characterIndex:(NSUInteger)i {
    return (NSRect){self.cellBaselineOffset, self.cellSize};
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    NSImage *i = self.image;
    if (i) [i drawInRect:frame fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    else [super drawWithFrame:frame inView:view];
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view characterIndex:(NSUInteger)i { [self drawWithFrame:frame inView:view]; }
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view characterIndex:(NSUInteger)i layoutManager:(NSLayoutManager *)m {
    [self drawWithFrame:frame inView:view characterIndex:i];
}
- (void)highlight:(BOOL)on withFrame:(NSRect)frame inView:(NSView *)view {
    self.highlighted = on;
    [self drawWithFrame:frame inView:view];
    if (!on) return;
    [[NSColor.blackColor colorWithAlphaComponent:0.3] setFill];
    NSRectFillUsingOperation(frame, NSCompositingOperationSourceOver);
}
- (BOOL)wantsToTrackMouse { return YES; }
- (BOOL)wantsToTrackMouseForEvent:(NSEvent *)e inRect:(NSRect)frame ofView:(NSView *)view atCharacterIndex:(NSUInteger)i {
    return self.wantsToTrackMouse;
}
/* Follows the pointer until the button is let go; a double click tells the
 * text view's delegate, as a click let go inside does. */
- (BOOL)trackMouse:(NSEvent *)event inRect:(NSRect)frame ofView:(NSView *)view untilMouseUp:(BOOL)whole {
    NSTextView *text = [view isKindOfClass:[NSTextView class]] ? (NSTextView *)view : nil;
    NSUInteger i = 0;
    NSAttributedString *s = text.textStorage;
    while (i < s.length && [s attribute:NSAttachmentAttributeName atIndex:i effectiveRange:NULL] != _attachment) i++;
    return [self trackMouse:event inRect:frame ofView:view atCharacterIndex:i < s.length ? i : NSNotFound untilMouseUp:whole];
}
- (BOOL)trackMouse:(NSEvent *)event inRect:(NSRect)frame ofView:(NSView *)view atCharacterIndex:(NSUInteger)i untilMouseUp:(BOOL)whole {
    id delegate = [view isKindOfClass:[NSTextView class]] ? ((NSTextView *)view).delegate : nil;
    if (event.clickCount == 2 && [delegate respondsToSelector:@selector(textView:doubleClickedOnCell:inRect:atIndex:)]) {
        [delegate textView:(NSTextView *)view doubleClickedOnCell:self inRect:frame atIndex:i];
        return YES;
    }
    for (NSEvent *e = event; e.type != NSEventTypeLeftMouseUp;) {
        e = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged untilDate:NSDate.distantFuture
                                   inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if (!e) return NO;
        if (e.type != NSEventTypeLeftMouseUp && !whole && !NSPointInRect([view convertPoint:e.locationInWindow fromView:nil], frame)) return NO;
        event = e;
    }
    if (!NSPointInRect([view convertPoint:event.locationInWindow fromView:nil], frame)) return NO;
    if ([delegate respondsToSelector:@selector(textView:clickedOnCell:inRect:atIndex:)])
        [delegate textView:(NSTextView *)view clickedOnCell:self inRect:frame atIndex:i];
    return YES;
}
@end
