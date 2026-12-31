/* NSSearchField and its cell. */
#import <AppKit/AppKit.h>
#import "AppKitControlsPrivate.h"
#import "AppKitAssociated.h"
#import "AppKitFieldEditor.h"
#include <math.h>

@interface NSSearchFieldCell (BittenMenu)
@property (strong) NSMenu *searchMenuTemplate;
@property (strong) NSButtonCell *searchButtonCell, *cancelButtonCell;
- (NSRect)searchButtonRectForBounds:(NSRect)r;
- (NSRect)cancelButtonRectForBounds:(NSRect)r;
- (NSRect)searchTextRectForBounds:(NSRect)r;
- (void)_bn_drawButtonsInFrame:(NSRect)frame filled:(BOOL)filled;
@end

@interface BNSearchFieldState : NSObject {
  @public
    BOOL sendsWholeSearchString, sendsSearchStringImmediately;
    NSString *recentsAutosaveName;
    NSArray<NSString *> *recentSearches;
    NSInteger maximumRecents;
}
@end
@implementation BNSearchFieldState
- (instancetype)init {
    if ((self = [super init])) {
        recentSearches = @[];
        maximumRecents = 10;
    }
    return self;
}
@end
static const char kSearchFieldKey;

/* A field and its cell keep one state between them. */
#define SEARCH_STATE \
    -(BOOL)sendsWholeSearchString { return self._bn_sf->sendsWholeSearchString; } \
    -(void)setSendsWholeSearchString:(BOOL)b { self._bn_sf->sendsWholeSearchString = b; } \
    -(BOOL)sendsSearchStringImmediately { return self._bn_sf->sendsSearchStringImmediately; } \
    -(void)setSendsSearchStringImmediately:(BOOL)b { self._bn_sf->sendsSearchStringImmediately = b; } \
    -(NSString *)recentsAutosaveName { return self._bn_sf->recentsAutosaveName; } \
    -(void)setRecentsAutosaveName:(NSString *)n { self._bn_sf->recentsAutosaveName = [n copy]; } \
    -(NSArray<NSString *> *)recentSearches { return self._bn_sf->recentSearches; } \
    -(void)setRecentSearches:(NSArray<NSString *> *)a { self._bn_sf->recentSearches = [a copy] ?: @[]; } \
    -(NSInteger)maximumRecents { return self._bn_sf->maximumRecents; } \
    -(void)setMaximumRecents:(NSInteger)m { self._bn_sf->maximumRecents = m; }

@implementation NSSearchField (BittenSearchField)
- (BNSearchFieldState *)_bn_sf { return assoc_box(self, &kSearchFieldKey, [BNSearchFieldState class]); }
SEARCH_STATE
- (BOOL)centersPlaceholder { return [assoc(self, @selector(centersPlaceholder)) ?: @YES boolValue]; }
- (void)setCentersPlaceholder:(BOOL)flag {
    set_assoc(self, @selector(centersPlaceholder), @(flag));
    self.needsDisplay = YES;
}
- (void)setCenteredLook:(BOOL)flag { self.centersPlaceholder = flag; }
- (NSMenu *)searchMenuTemplate { return [(NSSearchFieldCell *)self.cell searchMenuTemplate]; }
- (void)setSearchMenuTemplate:(NSMenu *)menu { [(NSSearchFieldCell *)self.cell setSearchMenuTemplate:menu]; }

/* ---- its look: rounded, the text between a magnifier and a cross ---- */

- (NSTextFieldBezelStyle)bezelStyle { return NSTextFieldRoundedBezel; }
- (NSString *)_bn_shownPlaceholder { return self.placeholderString ?: @"Search"; }
- (NSSize)intrinsicContentSize {
    static const CGFloat heights[] = {22, 19, 16, 28};
    NSControlSize size = self.controlSize;
    return NSMakeSize(NSViewNoIntrinsicMetric, heights[size <= NSControlSizeLarge ? size : NSControlSizeRegular]);
}
- (NSSize)fittingSize {
    CGFloat w = self.frame.size.width;
    return NSMakeSize(w > 0 ? w : 100, self.intrinsicContentSize.height);
}
- (NSEdgeInsets)_bn_insets {
    NSRect b = self.bounds, text = [(NSSearchFieldCell *)self.cell searchTextRectForBounds:b];
    CGFloat line = ceil(self.font.ascender - self.font.descender), above = MAX(0, floor((b.size.height - line) / 2));
    return NSEdgeInsetsMake(above, NSMinX(text), above, MAX(0, NSMaxX(b) - NSMaxX(text)));
}
- (NSRect)_bn_searchBounds {
    NSRect b = self.bounds;
    if (!self.centersPlaceholder || self.stringValue.length || self._bn_editor) return b;
    NSAttributedString *a = self.placeholderAttributedString;
    if (!a.length && !self.placeholderString.length) return b;
    CGFloat width = a.length ? a.size.width : [self.placeholderString sizeWithAttributes:@{NSFontAttributeName : self.font}].width;
    NSSearchFieldCell *cell = self.cell;
    NSRect text = [cell searchTextRectForBounds:b], button = [cell searchButtonRectForBounds:b];
    CGFloat center = (NSMinX(button) + NSMinX(text) + ceil(width)) / 2;
    b.origin.x += MAX(0, MIN(floor(NSMidX(b) - center), NSWidth(text) - ceil(width)));
    return b;
}
- (void)_bn_drawText:(NSAttributedString *)text inRect:(NSRect)rect {
    CGFloat dx = NSMinX(self._bn_searchBounds) - NSMinX(self.bounds);
    rect.origin.x += dx;
    if (dx > 0) rect.size.width = MIN(rect.size.width - dx, ceil(text.size.width));
    [super _bn_drawText:text inRect:rect];
}
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    [(NSSearchFieldCell *)self.cell _bn_drawButtonsInFrame:self._bn_searchBounds filled:self.stringValue.length > 0];
}
- (void)mouseDown:(NSEvent *)event {
    NSSearchFieldCell *cell = self.cell;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (self.isEnabled && self.stringValue.length && cell.cancelButtonCell &&
        NSPointInRect(p, [cell cancelButtonRectForBounds:self.bounds])) {
        self.stringValue = @"";
        self.needsDisplay = YES;
        [self sendAction:self.action to:self.target];
    } else if (self.isEnabled && self.searchMenuTemplate && NSPointInRect(p, [cell searchButtonRectForBounds:self._bn_searchBounds]))
        [self.searchMenuTemplate popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, NSMaxY(self.bounds)) inView:self];
    else
        [super mouseDown:event];
}
@end
@implementation NSSearchFieldCell (BittenSearchField)
- (BNSearchFieldState *)_bn_sf {
    id owner = [self.controlView isKindOfClass:[NSSearchField class]] ? self.controlView : self;
    return assoc_box(owner, &kSearchFieldKey, [BNSearchFieldState class]);
}
SEARCH_STATE
- (NSButtonCell *)_bn_button:(SEL)key symbol:(NSString *)symbol {
    NSButtonCell *cell = assoc(self, key);
    if (cell) return cell;
    cell = [[NSButtonCell alloc] initImageCell:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil]];
    cell.bordered = NO;
    set_assoc(self, key, cell);
    return cell;
}
/* NSNull stands for a button the program took away. */
static NSButtonCell *shown(NSButtonCell *cell) { return (id)cell == NSNull.null ? nil : cell; }
- (NSButtonCell *)searchButtonCell { return shown([self _bn_button:@selector(searchButtonCell) symbol:@"magnifyingglass"]); }
- (void)setSearchButtonCell:(NSButtonCell *)cell { set_assoc(self, @selector(searchButtonCell), cell ?: (id)NSNull.null); }
- (void)resetSearchButtonCell { set_assoc(self, @selector(searchButtonCell), nil); }
- (NSButtonCell *)cancelButtonCell { return shown([self _bn_button:@selector(cancelButtonCell) symbol:@"xmark.circle.fill"]); }
- (void)setCancelButtonCell:(NSButtonCell *)cell { set_assoc(self, @selector(cancelButtonCell), cell ?: (id)NSNull.null); }
- (void)resetCancelButtonCell { set_assoc(self, @selector(cancelButtonCell), nil); }
- (NSMenu *)searchMenuTemplate { return assoc(self, @selector(searchMenuTemplate)); }
- (void)setSearchMenuTemplate:(NSMenu *)menu { set_assoc(self, @selector(searchMenuTemplate), menu); }
- (NSRect)searchButtonRectForBounds:(NSRect)r { return NSMakeRect(NSMinX(r) + 4, NSMidY(r) - 8, 16, 16); }
- (NSRect)cancelButtonRectForBounds:(NSRect)r { return NSMakeRect(NSMaxX(r) - 20, NSMidY(r) - 8, 16, 16); }
- (NSRect)searchTextRectForBounds:(NSRect)r { return NSMakeRect(NSMinX(r) + 22, NSMinY(r), MAX(NSWidth(r) - 44, 0), NSHeight(r)); }
- (NSTextFieldBezelStyle)bezelStyle { return NSTextFieldRoundedBezel; }
- (void)_bn_drawButtonsInFrame:(NSRect)frame filled:(BOOL)filled {
    [self.searchButtonCell.image _bn_drawTemplateInRect:[self searchButtonRectForBounds:frame] color:NSColor.secondaryLabelColor];
    if (filled)
        [self.cancelButtonCell.image _bn_drawTemplateInRect:[self cancelButtonRectForBounds:frame] color:NSColor.secondaryLabelColor];
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    [super drawWithFrame:frame inView:view];
    [self _bn_drawButtonsInFrame:frame filled:self.stringValue.length > 0];
}
@end
