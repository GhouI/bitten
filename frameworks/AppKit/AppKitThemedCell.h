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
/* What a pop-up button has at its right end, or a pull-down one (single). */
void bn_draw_menu_arrows(NSRect frame, BOOL single, NSColor *ink);

@interface NSButton (BittenThemed)
- (NSButtonType)_bn_buttonType;
@end
@interface NSButtonCell (BittenThemed)
@property (getter=isTransparent) BOOL transparent;
- (BOOL)_bn_drawThemed:(BNThemedCell)what inFrame:(NSRect)frame;
@end
