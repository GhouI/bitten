#import <AppKit/AppKit.h>

int bitten_display_workarea(double *rect);
BOOL bn_desktop_area(NSRect *area);
void bn_menu_viewport(CGFloat width, CGFloat height);
BOOL bn_menu_area(NSRect *area);
void bn_menu_bar_changed(void);
void bn_menu_bar_layout(NSArray<NSStatusItem *> *items);
BOOL bn_menu_bar_event(NSEvent *event, NSWindow *window);
void bn_menu_bar_enter(BOOL entered);
BOOL bn_tracking_bar(void);
BOOL bn_menu_bar_requested(void);
BOOL bn_menu_bar_visible(void);
void bn_menu_changed(NSMenu *menu);
void bn_close_bar_menu(void);
void bn_cancel_bar_window(NSWindow *window);

@interface NSMenu (BittenBar)
- (void)itemChanged:(NSMenuItem *)item;
- (void)_bn_openFromBar:(NSView *)bar at:(NSPoint)point;
@end

@interface BNMenuBarView : NSView
@property (strong) NSMenuItem *selected;
- (void)moveBy:(NSInteger)step;
- (void)track:(NSPoint)point clicked:(BOOL)clicked;
@end
