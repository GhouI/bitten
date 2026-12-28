/* Buttons drawn by their cells alone, with the theme drawing of HITheme.m. */
#import <AppKit/AppKit.h>
#import <AppKit/AppKitCells.h>

typedef NS_ENUM(NSInteger, BNThemedCell) {
    BNThemedNone, BNThemedCheckBox, BNThemedRadio, BNThemedDisclosure, BNThemedPopUp, BNThemedPullDown
};
BOOL bn_draw_themed_cell(NSRect frame, BNThemedCell what, NSControlSize size, NSInteger state, BOOL enabled, BOOL pressed);

@interface NSButton (BittenThemed)
- (NSButtonType)_bn_buttonType;
@end
@interface NSButtonCell (BittenThemed)
@property (getter=isTransparent) BOOL transparent;
- (BOOL)_bn_drawThemed:(BNThemedCell)what inFrame:(NSRect)frame;
@end
