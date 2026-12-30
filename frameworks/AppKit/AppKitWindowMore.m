/* Seldom used members of NSWindow: what a window can do, its limits in full
 * screen, and older ways to change it. */
#import <AppKit/AppKit.h>
#include <float.h>
#import "AppKitAssociated.h"

@interface NSWindow (BittenWindowMoreUses)
- (void)miniaturize:(id)sender;
- (void)deminiaturize:(id)sender;
- (void)zoom:(id)sender;
@end

#define ASSOC_SIZE(getter, setter, initial)                                                                    \
    -(NSSize)getter { NSValue *v = assoc(self, @selector(getter)); return v ? v.sizeValue : (initial); }       \
    -(void)setter:(NSSize)v { set_assoc(self, @selector(getter), [NSValue valueWithSize:v]); }

@implementation NSWindow (BittenWindowMore)
ASSOC_SIZE(minFullScreenContentSize, setMinFullScreenContentSize, NSZeroSize)
ASSOC_SIZE(maxFullScreenContentSize, setMaxFullScreenContentSize, NSMakeSize(FLT_MAX, FLT_MAX))
- (BOOL)isResizable { return (self.styleMask & NSWindowStyleMaskResizable) != 0; }
- (BOOL)isMiniaturizable { return (self.styleMask & NSWindowStyleMaskMiniaturizable) != 0; }
- (BOOL)isZoomable { return self.isResizable; }
- (BOOL)hasCloseBox { return (self.styleMask & NSWindowStyleMaskClosable) != 0; }
- (BOOL)hasTitleBar { return (self.styleMask & NSWindowStyleMaskTitled) != 0; }
- (BOOL)isFloatingPanel { return NO; } /* a panel answers for itself */
- (BOOL)isModalPanel { return NSApp.modalWindow == self; }
- (void)setIsMiniaturized:(BOOL)flag { flag ? [self miniaturize:nil] : [self deminiaturize:nil]; }
- (void)setIsZoomed:(BOOL)flag { if (flag != self.isZoomed) [self zoom:nil]; }
+ (void)removeFrameUsingName:(NSString *)name {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:[@"NSWindow Frame " stringByAppendingString:name]];
}
+ (void)menuChanged:(NSMenu *)menu {}
- (void)insertTitlebarAccessoryViewController:(NSTitlebarAccessoryViewController *)controller atIndex:(NSInteger)index {
    NSMutableArray *all = [self.titlebarAccessoryViewControllers mutableCopy] ?: [NSMutableArray array];
    [all insertObject:controller atIndex:(NSUInteger)index];
    self.titlebarAccessoryViewControllers = all;
}
/* The handler gets nil when the time is over, and ends the tracking by `stop`. */
- (void)trackEventsMatchingMask:(NSEventMask)mask timeout:(NSTimeInterval)timeout mode:(NSRunLoopMode)mode
                        handler:(void (^)(NSEvent *, BOOL *))handler {
    for (BOOL stop = NO; !stop;) {
        NSDate *until = timeout >= DBL_MAX ? NSDate.distantFuture : [NSDate dateWithTimeIntervalSinceNow:timeout];
        handler([NSApp nextEventMatchingMask:mask untilDate:until inMode:mode dequeue:YES], &stop);
    }
}
- (NSObject<NSAppearanceCustomization> *)appearanceSource { return assoc(self, @selector(appearanceSource)) ?: (id)NSApp; }
- (void)setAppearanceSource:(NSObject<NSAppearanceCustomization> *)source {
    objc_setAssociatedObject(self, @selector(appearanceSource), source, OBJC_ASSOCIATION_ASSIGN);
}
- (NSArray *)drawers { return @[]; }
/* The one display shows sRGB. */
- (BOOL)canRepresentDisplayGamut:(NSInteger)gamut { return gamut == 1; }
- (BOOL)canStoreColor { return YES; }
+ (NSInteger)defaultDepthLimit { return 520; } /* 24-bit RGB */
ASSOC_NUMBER(BOOL, canBecomeVisibleWithoutLogin, setCanBecomeVisibleWithoutLogin, NO, boolValue)
ASSOC_NUMBER(NSUInteger, preferredBackingLocation, setPreferredBackingLocation, 0, unsignedIntegerValue)
- (NSUInteger)backingLocation { return 0; }
/* Windows are not restored at launch, so none has a picture taken for it. */
- (void)disableSnapshotRestoration {}
- (void)enableSnapshotRestoration {}
- (BOOL)hasActiveWindowSharingSession { return NO; }
- (NSUserInterfaceLayoutDirection)windowTitlebarLayoutDirection { return NSApp.userInterfaceLayoutDirection; }
- (void)updateConstraintsIfNeeded { [self.contentView updateConstraintsForSubtreeIfNeeded]; }
@end
