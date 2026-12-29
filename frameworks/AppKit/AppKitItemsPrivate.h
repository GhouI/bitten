/* What menus and text fields use of AppKitItems.m. */
#import <AppKit/AppKit.h>

/* 0 without a badge */
CGFloat bn_menu_badge_width(NSMenuItem *item);
/* Drawn in the row, ending at right. */
void bn_menu_badge_draw(NSMenuItem *item, CGFloat right, NSRect row, NSColor *color);
/* Escape was pressed in a search field, which may be a toolbar's. */
void bn_search_cancelled(NSSearchField *field);

/* Pops the menu up for a button, which hears what is chosen before the
 * item's action goes out. The first item is left out when it is the button's label. */
@interface NSMenu (BittenButtonMenu)
- (void)_bn_popUpPositioningItem:(NSMenuItem *)item atLocation:(NSPoint)location inView:(NSView *)view
                    withoutLabel:(BOOL)labelled chosen:(void (^)(NSMenuItem *item))chosen;
@end

@interface NSObject (BittenAttachmentDelegate)
- (void)textView:(NSTextView *)view clickedOnCell:(id)cell inRect:(NSRect)frame atIndex:(NSUInteger)i;
- (void)textView:(NSTextView *)view doubleClickedOnCell:(id)cell inRect:(NSRect)frame atIndex:(NSUInteger)i;
@end
