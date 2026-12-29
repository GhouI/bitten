/* What menus and text fields use of AppKitItems.m. */
#import <AppKit/AppKit.h>

/* 0 without a badge */
CGFloat bn_menu_badge_width(NSMenuItem *item);
/* Drawn in the row, ending at right. */
void bn_menu_badge_draw(NSMenuItem *item, CGFloat right, NSRect row, NSColor *color);
/* Escape was pressed in a search field, which may be a toolbar's. */
void bn_search_cancelled(NSSearchField *field);

@interface NSObject (BittenAttachmentDelegate)
- (void)textView:(NSTextView *)view clickedOnCell:(id)cell inRect:(NSRect)frame atIndex:(NSUInteger)i;
- (void)textView:(NSTextView *)view doubleClickedOnCell:(id)cell inRect:(NSRect)frame atIndex:(NSUInteger)i;
@end
