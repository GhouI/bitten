/* What AppKit's files use of one another, by the file that has it. */
#ifndef BN_APPKIT_INTERNAL_H
#define BN_APPKIT_INTERNAL_H
#import <AppKit/AppKit.h>

/* ---- AppKitWindow.m ---- */

/* Every window there is. */
extern NSMutableArray<NSWindow *> *bn_all_windows;
/* Debugging: prints the return addresses of the caller's frames. */
void bn_debug_callers(void);

/* ---- AppKitWindowDisplay.m ---- */

@interface NSWindow (BittenPartialDisplay)
- (void)_bn_markRect:(NSRect)r;
- (void)_bn_invalidateRect:(NSRect)r;
- (void)_bn_scheduleDisplay;
@end
@interface NSView (BittenContentsDiff)
- (BOOL)_bn_contentsChange:(NSRect *)changed;
@end

/* ---- AppKitView.m ---- */

@interface NSView (BittenWindowChanges)
- (void)_setWindow:(NSWindow *)window;
- (void)_bn_forgetWindow:(NSWindow *)w;
- (void)_bn_invalidateOwnArea;
@end

/* ---- AppKitControllers.m ---- */

void bn_view_visibility(NSView *view, BOOL visible);
NSViewController *bn_view_controller(NSView *view);
@interface NSView (BittenResponders)
- (NSResponder *)_bn_responderAbove;
@end
void bn_tree_visibility(NSView *root, BOOL visible);

/* ---- AppKitEvents.m ---- */

@interface NSView (BittenTrackingState)
- (void)_bn_setTrackingAreasNeedUpdate;
@end

/* ---- AppKitAppearance.m ---- */

@interface NSWindow (BittenTitleBarViews)
- (NSView *)_bn_frameView;
- (void)_bn_layoutTitleBar;
- (BOOL)_bn_hidesWindowButton:(NSWindowButton)b;
- (void)_bn_sendStyle;
- (void)_bn_sheetGone; /* put away: no longer a sheet of the window it was on */
- (uint32_t)_bn_styleFlags;
@end
@interface NSWindow (BittenAppearanceChange)
- (void)_bn_appearanceChanged;
- (NSArray<NSView *> *)_bn_viewsFollowingAppearance;
@end

/* ---- AppKitScreen.m ---- */

/* A rect with its edges on whole pixels of a screen of that scale. */
NSRect bn_pixel_aligned(NSRect r, CGFloat scale);

#endif

/* AppKitFocusRing.m */
@interface NSWindow (BittenFocusRing)
- (NSView *)_bn_ringView; /* the view that has the keyboard, if it shows a ring */
- (void)_bn_ringChanged;  /* who has the keyboard, or whether the window does */
@end
@interface NSView (BittenLayerShadow)
- (void)_bn_giveLayerShadow; /* AppKitViewSettings.m */
@end
