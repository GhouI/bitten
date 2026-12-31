/* Buttons drawn by their cells alone, with the theme drawing of HITheme.m. */
#import <AppKit/AppKit.h>
#import <AppKit/AppKitCells.h>

typedef NS_ENUM(NSInteger, BNThemedCell) {
    BNThemedNone, BNThemedCheckBox, BNThemedRadio, BNThemedDisclosure, BNThemedPopUp, BNThemedPullDown,
    BNThemedStepper /* state: 1 while its upper half is pressed, 2 for the lower */
};
BOOL bn_draw_themed_cell(NSRect frame, BNThemedCell what, NSControlSize size, NSInteger state, BOOL enabled, BOOL pressed);
/* The line around a control's face: a separator's is too faint on a window. */
NSColor *bn_control_edge(void);
/* How tall layout has a push button or a pop-up button of a control size. */
CGFloat bn_push_height(NSControlSize size);
/* The same, but taller when what is in it would not fit. */
CGFloat bn_push_height_for(CGFloat content, NSControlSize size);
/* The room a push button's frame, or a pop-up button's, has around the bezel. */
NSEdgeInsets bn_push_insets(NSControlSize size);
NSEdgeInsets bn_popup_insets(NSControlSize size);
/* Where the bezel is in a control: as tall as `height`, however tall the
 * frame, and with the room above and below shared as the insets share it. */
NSRect bn_bezel_rect(NSRect bounds, NSEdgeInsets insets, CGFloat height, BOOL flipped);
NSSize bn_button_content(NSSize image, NSSize title, NSCellImagePosition position);
NSRect bn_button_face(NSRect bounds, NSBezelStyle style, NSControlSize size, CGFloat content, BOOL flipped);
CGFloat bn_button_radius(NSBezelStyle style, NSControlSize size, NSRect face);
/* What a pop-up button has at its right end, or a pull-down one (single). */
void bn_draw_menu_arrows(NSRect frame, BOOL single, NSColor *ink);

/* Where a button's image and title go in its content: together in the middle,
 * or at the left (`leading`), the image on the side its position names. */
void bn_button_layout(NSRect content, NSSize image, NSSize title, NSCellImagePosition position, BOOL leading, BOOL flipped,
                      NSRect *imageRect, NSRect *titleRect);
void bn_draw_button_image(NSImage *image, NSRect frame, NSColor *tint, BOOL dim);

@interface NSButton (BittenThemed)
- (NSButtonType)_bn_buttonType;
@end
@interface NSButtonCell (BittenThemed)
@property (getter=isTransparent) BOOL transparent;
- (BOOL)_bn_drawThemed:(BNThemedCell)what inFrame:(NSRect)frame;
@end
