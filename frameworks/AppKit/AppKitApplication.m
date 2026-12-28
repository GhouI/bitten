/* The rest of NSApplication: hiding, the about panel (written to stderr:
 * there is no panel to show), modal sessions run on the main run loop,
 * presentation options and the application's menus and icon. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>

extern int bitten_display_event_fd(void);
extern int _dispatch_get_main_queue_port_4CF(void);

@interface NSApplication (BittenDisplayPump)
+ (void)_bn_pumpDisplayEvents;
+ (int)_bn_setTracking:(int)depth;
@end

static const char app_props;
static NSMutableDictionary *props(NSApplication *a) {
    NSMutableDictionary *d = objc_getAssociatedObject(a, &app_props);
    if (!d) {
        d = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(a, &app_props, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return d;
}
#define OBJ_PROP(type, getter, setter, key)                       \
    -(type)getter { return props(self)[@key]; }                   \
    -(void)setter:(type)v {                                       \
        if (v) props(self)[@key] = v;                             \
        else [props(self) removeObjectForKey:@key];               \
    }

static NSWindow *modal_window;
static NSModalResponse modal_response;
static BOOL modal_running;
static BOOL updating_windows;

@implementation NSApplication (BittenApplicationState)
- (NSApplicationActivationPolicy)activationPolicy {
    NSNumber *n = props(self)[@"policy"];
    return n ? (NSApplicationActivationPolicy)n.integerValue : NSApplicationActivationPolicyRegular;
}
- (void)setActivationPolicyAndActivate:(NSApplicationActivationPolicy)policy {
    [self setActivationPolicy:policy];
    props(self)[@"policy"] = @(policy);
    [self activate];
}
- (BOOL)isHidden { return [props(self)[@"hidden"] boolValue]; }
- (void)hide:(id)sender {
    [[NSNotificationCenter defaultCenter] postNotificationName:NSApplicationWillHideNotification object:self];
    props(self)[@"hidden"] = @YES;
    for (NSWindow *w in self.windows)
        if (w.isVisible) {
            [w orderOut:nil];
            props(self)[[NSString stringWithFormat:@"hid%ld", (long)w.windowNumber]] = @YES;
        }
    [[NSNotificationCenter defaultCenter] postNotificationName:NSApplicationDidHideNotification object:self];
}
- (void)unhideWithoutActivation {
    if (!self.isHidden) return;
    props(self)[@"hidden"] = @NO;
    for (NSWindow *w in self.windows) {
        NSString *k = [NSString stringWithFormat:@"hid%ld", (long)w.windowNumber];
        if ([props(self)[k] boolValue]) [w orderFront:nil];
        [props(self) removeObjectForKey:k];
    }
    [[NSNotificationCenter defaultCenter] postNotificationName:NSApplicationDidUnhideNotification object:self];
}
- (void)unhide:(id)sender {
    [self unhideWithoutActivation];
    [self activate];
}
- (void)hideOtherApplications:(id)sender {}
- (void)unhideAllApplications:(id)sender { [self unhide:sender]; }
- (void)deactivate {}
- (void)yieldActivationToApplication:(id)application {}
- (void)orderFrontStandardAboutPanelWithOptions:(NSDictionary *)options {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    NSString *name = options[@"ApplicationName"] ?: info[@"CFBundleName"] ?: [NSProcessInfo processInfo].processName;
    NSString *version = options[@"ApplicationVersion"] ?: info[@"CFBundleShortVersionString"] ?: @"";
    fprintf(stderr, "bitten: about %s %s\n", name.UTF8String, version.UTF8String);
}
- (void)orderFrontStandardAboutPanel:(id)sender { [self orderFrontStandardAboutPanelWithOptions:@{}]; }
- (void)orderFrontCharacterPalette:(id)sender {}
OBJ_PROP(NSMenu *, appleMenu, setAppleMenu, "appleMenu") /* not declared by AppKit, but SDL calls it */
OBJ_PROP(NSMenu *, windowsMenu, setWindowsMenu, "windowsMenu")
OBJ_PROP(NSMenu *, servicesMenu, setServicesMenu, "servicesMenu")
OBJ_PROP(NSMenu *, helpMenu, setHelpMenu, "helpMenu")
/* The event being handled: the one most recently taken from the queue. */
- (NSEvent *)currentEvent { return props(self)[@"currentEvent"]; }
- (void)_bn_setCurrentEvent:(NSEvent *)event { props(self)[@"currentEvent"] = event; }
- (void)discardEventsMatchingMask:(NSEventMask)mask beforeEvent:(NSEvent *)lastEvent {}
- (NSInteger)requestUserAttention:(NSRequestUserAttentionType)type { return 0; }
- (void)cancelUserAttentionRequest:(NSInteger)request {}

/* A modal session: the window shown and the main run loop run until
 * stopModal (or a stop code) ends it. */
- (NSModalResponse)runModalForWindow:(NSWindow *)window {
    NSWindow *saved = modal_window;
    BOOL wasRunning = modal_running;
    modal_window = window;
    modal_running = YES;
    modal_response = NSModalResponseContinue;
    [window makeKeyAndOrderFront:nil];
    int tracking = [NSApplication _bn_setTracking:0];
    while (modal_running) {
        [NSApplication _bn_pumpDisplayEvents];
        if (!modal_running) break;
        int mfd = _dispatch_get_main_queue_port_4CF();
        int dfd = bitten_display_event_fd();
        struct pollfd fds[2];
        nfds_t nfds = 0;
        if (mfd >= 0) fds[nfds++] = (struct pollfd){ .fd = mfd, .events = POLLIN };
        if (dfd >= 0) fds[nfds++] = (struct pollfd){ .fd = dfd, .events = POLLIN };
        if (nfds > 0) poll(fds, nfds, 50);
        [NSApplication _bn_pumpDisplayEvents];
        if (!modal_running) break;
        [[NSRunLoop mainRunLoop] runMode:NSModalPanelRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    }
    [NSApplication _bn_setTracking:tracking];
    NSModalResponse r = modal_response;
    modal_window = saved;
    modal_running = wasRunning;
    return r;
}
/* A modal session run in steps (AppKitToolkit.m): each step handles what is
 * waiting and returns. */
static NSMutableArray *modal_stack;
- (void)_bn_pushModal:(NSWindow *)window {
    if (!modal_stack) modal_stack = [NSMutableArray array];
    [modal_stack addObject:@[ modal_window ?: [NSNull null], @(modal_running) ]];
    modal_window = window;
    modal_running = YES;
    modal_response = NSModalResponseContinue;
}
- (NSModalResponse)_bn_stepModal {
    if (!modal_running) return modal_response;
    int tracking = [NSApplication _bn_setTracking:0];
    [NSApplication _bn_pumpDisplayEvents];
    [[NSRunLoop mainRunLoop] runMode:NSModalPanelRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.001]];
    [NSApplication _bn_setTracking:tracking];
    return modal_running ? NSModalResponseContinue : modal_response;
}
- (void)_bn_popModal {
    NSArray *saved = modal_stack.lastObject;
    if (!saved) return;
    [modal_stack removeLastObject];
    modal_window = saved[0] == [NSNull null] ? nil : saved[0];
    modal_running = [saved[1] boolValue];
}
- (void)stopModalWithCode:(NSModalResponse)code {
    modal_response = code;
    modal_running = NO;
}
- (void)stopModal { [self stopModalWithCode:NSModalResponseStop]; }
- (void)abortModal { [self stopModalWithCode:NSModalResponseAbort]; }
- (NSWindow *)modalWindow { return modal_running ? modal_window : nil; }
- (NSApplicationPresentationOptions)presentationOptions { return [props(self)[@"presentation"] unsignedIntegerValue]; }
- (void)setPresentationOptions:(NSApplicationPresentationOptions)o { props(self)[@"presentation"] = @(o); }
- (NSApplicationPresentationOptions)currentSystemPresentationOptions { return self.presentationOptions; }
- (NSApplicationOcclusionState)occlusionState { return NSApplicationOcclusionStateVisible; }
- (NSUserInterfaceLayoutDirection)userInterfaceLayoutDirection { return NSUserInterfaceLayoutDirectionLeftToRight; }
- (void)disableRelaunchOnLogin {}
- (void)enableRelaunchOnLogin {}
- (BOOL)isAutomaticCustomizeTouchBarMenuItemEnabled { return NO; }
- (void)setAutomaticCustomizeTouchBarMenuItemEnabled:(BOOL)e {}
- (void)replyToApplicationShouldTerminate:(BOOL)shouldTerminate {
    if (shouldTerminate) exit(0);
}
/* After events, and when setWindowsNeedUpdate: asks: each visible window
 * updates and its toolbar validates its items. Timers and drawing alone do
 * not bring it about, as on macOS. */
- (void)updateWindows {
    updating_windows = YES;
    for (NSWindow *w in self.windows) {
        if (!w.isVisible) continue;
        [w _bn_tell:NSWindowDidUpdateNotification delegate:@selector(windowDidUpdate:)];
        NSView *toolbar = w._bn_toolbarView;
        if ([toolbar respondsToSelector:@selector(_bn_validateItems)])
            ((void (*)(id, SEL))objc_msgSend)(toolbar, @selector(_bn_validateItems));
    }
    updating_windows = NO;
}
- (void)setWindowsNeedUpdate:(BOOL)needUpdate {
    static BOOL queued;
    if (!needUpdate || queued || updating_windows) return;
    queued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        queued = NO;
        [self updateWindows];
    });
}
- (void)arrangeInFront:(id)sender {
    for (NSWindow *w in self.windows) if (w.isVisible) [w orderFront:nil];
}
- (void)miniaturizeAll:(id)sender {
    for (NSWindow *w in self.windows) [w miniaturize:sender];
}
- (void)registerForRemoteNotifications {}
- (void)unregisterForRemoteNotifications {}
- (BOOL)isRegisteredForRemoteNotifications { return NO; }
- (void)registerServicesMenuSendTypes:(NSArray *)sendTypes returnTypes:(NSArray *)returnTypes {}
- (NSWindow *)windowWithWindowNumber:(NSInteger)n {
    for (NSWindow *w in self.windows) if (w.windowNumber == n) return w;
    return nil;
}
- (void)enumerateWindowsWithOptions:(NSUInteger)options usingBlock:(void (^)(NSWindow *, BOOL *))block {
    BOOL stop = NO;
    for (NSWindow *w in self.windows) {
        block(w, &stop);
        if (stop) break;
    }
}
@end

/* ---- the Dock tile, services, icon ---- */

@implementation NSDockTile {
    NSString *_badgeLabel;
    NSView *_contentView;
    BOOL _showsBadge;
    __weak id _owner;
}
- (instancetype)initWithBNOwner:(id)owner {
    self = [super init];
    _owner = owner;
    _showsBadge = YES;
    return self;
}
- (NSSize)size { return NSMakeSize(128, 128); }
- (NSString *)badgeLabel { return _badgeLabel; }
- (void)setBadgeLabel:(NSString *)l { _badgeLabel = [l copy]; }
- (NSView *)contentView { return _contentView; }
- (void)setContentView:(NSView *)v { _contentView = v; }
- (BOOL)showsApplicationBadge { return _showsBadge; }
- (void)setShowsApplicationBadge:(BOOL)b { _showsBadge = b; }
- (id)owner { return _owner; }
- (void)display {}
@end

@implementation NSApplication (BittenServices)
/* Asked for matches by the Help menu's search field. The menus drawn here
 * have none, so handlers are kept and not called. */
- (NSMutableArray *)_bn_searchHandlers {
    NSMutableArray *a = objc_getAssociatedObject(self, _cmd);
    if (!a) objc_setAssociatedObject(self, _cmd, a = [NSMutableArray array], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return a;
}
- (void)registerUserInterfaceItemSearchHandler:(id<NSUserInterfaceItemSearching>)handler {
    if (handler && [self._bn_searchHandlers indexOfObjectIdenticalTo:handler] == NSNotFound) [self._bn_searchHandlers addObject:handler];
}
- (void)unregisterUserInterfaceItemSearchHandler:(id<NSUserInterfaceItemSearching>)handler {
    if (handler) [self._bn_searchHandlers removeObjectIdenticalTo:handler];
}
- (BOOL)searchString:(NSString *)find inUserInterfaceItemString:(NSString *)text searchRange:(NSRange)range foundRange:(NSRange *)found {
    NSRange r = [text rangeOfString:find options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch range:range];
    if (found) *found = r;
    return r.location != NSNotFound;
}
- (id)servicesProvider { return objc_getAssociatedObject(self, @selector(servicesProvider)); }
- (void)setServicesProvider:(id)p {
    objc_setAssociatedObject(self, @selector(servicesProvider), p, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)registerServicesMenuSendTypes:(NSArray<NSPasteboardType> *)send returnTypes:(NSArray<NSPasteboardType> *)ret {}
- (NSDockTile *)dockTile {
    NSDockTile *t = objc_getAssociatedObject(self, @selector(dockTile));
    if (!t) {
        t = [[NSDockTile alloc] initWithBNOwner:self];
        objc_setAssociatedObject(self, @selector(dockTile), t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return t;
}
/* The bundle's icon (CFBundleIconFile), or the generic application icon. */
- (NSImage *)applicationIconImage {
    NSImage *i = objc_getAssociatedObject(self, @selector(applicationIconImage));
    if (i) return i;
    NSString *name = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleIconFile"];
    if (name.length) {
        NSString *path = [[NSBundle mainBundle] pathForResource:name.stringByDeletingPathExtension
                                                         ofType:name.pathExtension.length ? name.pathExtension : @"icns"];
        if (path) i = [[NSImage alloc] initWithContentsOfFile:path];
    }
    if (!i) i = [NSImage imageNamed:NSImageNameApplicationIcon];
    if (i) objc_setAssociatedObject(self, @selector(applicationIconImage), i, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return i;
}
- (void)setApplicationIconImage:(NSImage *)i {
    objc_setAssociatedObject(self, @selector(applicationIconImage), i, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* Front to back: the key window, then visible windows, then the rest. */
- (NSArray<NSWindow *> *)orderedWindows {
    NSMutableArray *front = [NSMutableArray array], *rest = [NSMutableArray array];
    NSWindow *key = self.keyWindow;
    if (key) [front addObject:key];
    for (NSWindow *w in [self.windows reverseObjectEnumerator]) {
        if (w == key) continue;
        [(w.isVisible ? front : rest) addObject:w];
    }
    [front addObjectsFromArray:rest];
    return front;
}
- (BOOL)isFullKeyboardAccessEnabled { return NO; }
@end
