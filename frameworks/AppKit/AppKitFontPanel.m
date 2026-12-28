/* NSFontPanel, which has no window here. */
#import <AppKit/AppKit.h>

@interface NSFontPanel : NSPanel
@property (nullable, strong) NSView *accessoryView;
@property (getter=isEnabled) BOOL enabled;
@end

static NSFontPanel *font_panel;

@implementation NSFontPanel {
    NSFont *_font;
}
+ (NSFontPanel *)sharedFontPanel {
    if (!font_panel) {
        font_panel = [[NSFontPanel alloc] initWithContentRect:NSMakeRect(200, 200, 445, 270)
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                              NSWindowStyleMaskResizable | 1 << 4 /* utility window */
                                                      backing:NSBackingStoreBuffered defer:YES];
        font_panel.title = @"Fonts";
        font_panel.enabled = YES;
        font_panel.releasedWhenClosed = NO;
    }
    return font_panel;
}
+ (BOOL)sharedFontPanelExists { return font_panel != nil; }
- (void)setPanelFont:(NSFont *)font isMultiple:(BOOL)multiple { _font = font; }
- (NSFont *)panelConvertFont:(NSFont *)font { return _font ?: font; }
- (BOOL)worksWhenModal { return YES; }
- (void)reloadDefaultFontFamilies {}
- (void)setSelectedAttributes:(NSDictionary *)attributes isMultiple:(BOOL)multiple {
    NSFont *font = attributes[NSFontAttributeName];
    if (font) [self setPanelFont:font isMultiple:multiple];
}
@end
