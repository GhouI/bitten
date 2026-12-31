/* NSApplication: launching, the event loop, its windows and modal sessions
 * (run on the main run loop), activation and hiding, the menus and the icon,
 * and the about panel (written to stderr: there is no panel to show). */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#import "AppKitApplications.h"
#import "AppKitInternal.h"
#import "AppKitMenuBar.h"

NSString *const NSApplicationLaunchUserNotificationKey = @"NSApplicationLaunchUserNotificationKey";

NSApplication *NSApp;

extern int bitten_display_event_fd(void);
extern int _dispatch_get_main_queue_port_4CF(void);

@interface NSApplication (BittenDisplayPump)
+ (void)_bn_pumpDisplayEvents;
+ (int)_bn_setTracking:(int)depth;
- (void)_bn_tell:(NSNotificationName)name delegate:(SEL)sel;
- (void)_bn_terminateNow;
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

NSImage *bn_program_icon(void); /* AppKitFileIcons.m */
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
    if (self.isHidden) return;
    [self _bn_tell:NSApplicationWillHideNotification delegate:@selector(applicationWillHide:)];
    props(self)[@"hidden"] = @YES;
    for (NSWindow *w in self.windows)
        if (w.isVisible) {
            [w orderOut:nil];
            props(self)[[NSString stringWithFormat:@"hid%ld", (long)w.windowNumber]] = @YES;
        }
    [self deactivate];
    [self _bn_tell:NSApplicationDidHideNotification delegate:@selector(applicationDidHide:)];
}
- (void)unhideWithoutActivation {
    if (!self.isHidden) return;
    [self _bn_tell:NSApplicationWillUnhideNotification delegate:@selector(applicationWillUnhide:)];
    props(self)[@"hidden"] = @NO;
    for (NSWindow *w in self.windows) {
        NSString *k = [NSString stringWithFormat:@"hid%ld", (long)w.windowNumber];
        if ([props(self)[k] boolValue]) [w orderFront:nil];
        [props(self) removeObjectForKey:k];
    }
    [self _bn_tell:NSApplicationDidUnhideNotification delegate:@selector(applicationDidUnhide:)];
}
- (void)unhide:(id)sender {
    [self unhideWithoutActivation];
    [self activate];
}
- (void)hideOtherApplications:(id)sender {}
- (void)unhideAllApplications:(id)sender { [self unhide:sender]; }
/* Nor does this do anything on a Mac until the other asks to be active. */
- (void)yieldActivationToApplication:(id)application {}
- (void)yieldActivationToApplicationWithBundleIdentifier:(NSString *)identifier {}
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
/* A modal session run in steps: each step handles what is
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
- (BOOL)_isRunningModal { return modal_running; } /* Gecko asks these */
- (BOOL)_isRunningAppModal { return modal_running; }
- (NSWindow *)modalWindow { return modal_running ? modal_window : nil; }
- (NSApplicationPresentationOptions)presentationOptions { return [props(self)[@"presentation"] unsignedIntegerValue]; }
- (void)setPresentationOptions:(NSApplicationPresentationOptions)o {
    props(self)[@"presentation"] = @(o);
    bn_menu_bar_changed();
}
- (NSApplicationPresentationOptions)currentSystemPresentationOptions { return self.presentationOptions; }
/* Whether any window can be seen. A change is announced on a later turn, as
 * the window server does: windows shown and hidden together are one. */
- (NSApplicationOcclusionState)occlusionState {
    for (NSWindow *w in self.windows)
        if (w.occlusionState & NSWindowOcclusionStateVisible) return NSApplicationOcclusionStateVisible;
    return 0;
}
- (void)_bn_occlusionChanged {
    static BOOL queued;
    static NSApplicationOcclusionState told;
    if (queued) return;
    queued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        queued = NO;
        NSApplicationOcclusionState now = self.occlusionState;
        if (now == told) return;
        told = now;
        [self _bn_tell:NSApplicationDidChangeOcclusionStateNotification delegate:@selector(applicationDidChangeOcclusionState:)];
    });
}
- (NSUserInterfaceLayoutDirection)userInterfaceLayoutDirection { return NSUserInterfaceLayoutDirectionLeftToRight; }
- (void)disableRelaunchOnLogin {}
- (void)enableRelaunchOnLogin {}
- (BOOL)isAutomaticCustomizeTouchBarMenuItemEnabled { return NO; }
- (void)setAutomaticCustomizeTouchBarMenuItemEnabled:(BOOL)e {}
- (void)replyToApplicationShouldTerminate:(BOOL)shouldTerminate {
    if (shouldTerminate) [self _bn_terminateNow];
}
/* After events, and when setWindowsNeedUpdate: asks: each visible window
 * updates and its toolbar validates its items. Timers and drawing alone do
 * not bring it about, as on macOS. */
- (void)updateWindows {
    updating_windows = YES;
    [self _bn_tell:NSApplicationWillUpdateNotification delegate:@selector(applicationWillUpdate:)];
    for (NSWindow *w in self.windows) {
        if (!w.isVisible) continue;
        [w _bn_tell:NSWindowDidUpdateNotification delegate:@selector(windowDidUpdate:)];
        NSView *toolbar = w._bn_toolbarView;
        if ([toolbar respondsToSelector:@selector(_bn_validateItems)])
            ((void (*)(id, SEL))objc_msgSend)(toolbar, @selector(_bn_validateItems));
    }
    [self _bn_tell:NSApplicationDidUpdateNotification delegate:@selector(applicationDidUpdate:)];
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
- (NSDockTile *)dockTile {
    NSDockTile *t = objc_getAssociatedObject(self, @selector(dockTile));
    if (!t) {
        t = [[NSDockTile alloc] initWithBNOwner:self];
        objc_setAssociatedObject(self, @selector(dockTile), t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return t;
}
/* The one the program set, or its bundle's. */
- (NSImage *)applicationIconImage { return objc_getAssociatedObject(self, @selector(applicationIconImage)) ?: bn_program_icon(); }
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

/* ---- NSApplication --------------------------------------------------------------- */

@interface BNModalSession : NSObject {
  @public
    NSWindow *window;
    BOOL ended;
}
@end
@implementation BNModalSession
@end
@interface NSApplication (BittenModalSteps)
- (void)_bn_pushModal:(NSWindow *)window;
- (NSModalResponse)_bn_stepModal;
- (void)_bn_popModal;
@end

@implementation NSApplication {
    BOOL _running, _stopped, _active, _announcedActive, _launched;
    NSMenu *_mainMenu;
    NSApplicationActivationPolicy _policy;
    NSAppearance *_appearance;
}
@dynamic effectiveAppearance; /* AppKitAppearance.m */
@synthesize delegate = _delegate;
- (NSAppearance *)appearance { return _appearance; }
/* Every window follows (those without an appearance of their own). */
- (void)setAppearance:(NSAppearance *)appearance {
    if (getenv("BITTEN_APPEARANCE_DEBUG")) fprintf(stderr, "bitten: app appearance %s\n", appearance.name.UTF8String ?: "(none)");
    /* effectiveAppearance is observable (programs restyle on its change) */
    NSArray<NSWindow *> *windows = [bn_all_windows copy];
    NSMutableArray<NSView *> *views = [NSMutableArray array];
    for (NSWindow *w in windows) [views addObjectsFromArray:[w _bn_viewsFollowingAppearance]];
    [self willChangeValueForKey:@"effectiveAppearance"];
    for (NSWindow *w in windows)
        if (!w.appearance) [w willChangeValueForKey:@"effectiveAppearance"];
    for (NSView *v in views) [v willChangeValueForKey:@"effectiveAppearance"];
    _appearance = appearance;
    for (NSWindow *w in windows) [w _bn_appearanceChanged];
    for (NSView *v in views.reverseObjectEnumerator) [v didChangeValueForKey:@"effectiveAppearance"];
    for (NSWindow *w in windows)
        if (!w.appearance) [w didChangeValueForKey:@"effectiveAppearance"];
    [self didChangeValueForKey:@"effectiveAppearance"];
}
+ (NSApplication *)sharedApplication {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSApp = [[self alloc] init];
        NSMenu *main = [[NSMenu alloc] initWithTitle:@"Main Menu"];
        NSString *name = NSProcessInfo.processInfo.processName;
        NSMenu *app = [[NSMenu alloc] initWithTitle:name];
        [app addItemWithTitle:[@"Hide " stringByAppendingString:name] action:@selector(hide:) keyEquivalent:@"h"];
        [app addItem:NSMenuItem.separatorItem];
        [app addItemWithTitle:[@"Quit " stringByAppendingString:name] action:@selector(terminate:) keyEquivalent:@"q"];
        [main addItemWithTitle:name action:NULL keyEquivalent:@""].submenu = app;
        NSApp->_mainMenu = main;
        props(NSApp)[@"defaultMenu"] = main;
        CFRunLoopAddCommonMode(CFRunLoopGetMain(), (__bridge CFRunLoopMode)NSModalPanelRunLoopMode);
        CFRunLoopAddCommonMode(CFRunLoopGetMain(), (__bridge CFRunLoopMode)NSEventTrackingRunLoopMode);
    });
    return NSApp;
}
- (NSArray *)windows { return bn_all_windows ? [bn_all_windows copy] : @[]; }
- (NSWindow *)keyWindow {
    for (NSWindow *w in bn_all_windows)
        if (w.keyWindow) return w;
    return nil;
}
- (NSWindow *)mainWindow {
    for (NSWindow *w in bn_all_windows)
        if (w.isMainWindow) return w;
    return nil;
}
- (NSMenu *)mainMenu { return _mainMenu; }
- (BOOL)_bn_hasMainMenu {
    return _mainMenu.numberOfItems > (_mainMenu == props(self)[@"defaultMenu"] ? 1 : 0);
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    SEL action = item.action;
    if (action == @selector(hide:)) return !self.isHidden;
    if (action == @selector(unhide:)) return self.isHidden;
    if (action == @selector(miniaturizeAll:)) {
        for (NSWindow *w in self.windows)
            if (w.isVisible && (w.styleMask & NSWindowStyleMaskMiniaturizable)) return YES;
        return NO;
    }
    return action && [self respondsToSelector:action];
}
- (void)setMainMenu:(NSMenu *)m {
    if (m != _mainMenu) [props(self) removeObjectForKey:@"defaultMenu"];
    _mainMenu = m;
    bn_menu_bar_changed();
}
/* NSApplication's NSResponder menu is the application's main menu, not a
 * separate contextual menu. Forward through the public accessors. */
- (NSMenu *)menu { return self.mainMenu; }
- (void)setMenu:(NSMenu *)menu { self.mainMenu = menu; }
- (BOOL)isRunning { return _running; }
- (BOOL)isActive { return _active; }
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)p {
    _policy = p;
    return YES;
}
- (void)_post:(NSNotificationName)name {
    [[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
}
/* Tells the delegate (when it has `sel`) and posts `name`. */
- (void)_bn_tell:(NSNotificationName)name delegate:(SEL)sel {
    NSNotification *n = [NSNotification notificationWithName:name object:self userInfo:nil];
    if ([_delegate respondsToSelector:sel]) ((void (*)(id, SEL, id))objc_msgSend)(_delegate, sel, n);
    [[NSNotificationCenter defaultCenter] postNotification:n];
}
- (void)activateIgnoringOtherApps:(BOOL)flag { [self activate]; }
- (void)activate {
    if (_active) return;
    _active = YES;
    bn_menu_bar_changed();
    /* The window server announces it, on a later turn: an app that is still
     * building itself when it asks must not hear of it yet. */
    dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_announceActivation]; });
}
- (void)deactivate {
    if (!_active) return;
    _active = NO;
    bn_menu_bar_changed();
    dispatch_async(dispatch_get_main_queue(), ^{ [self _bn_announceActivation]; });
}
/* What was asked for last counts: a change taken back is not announced. */
- (void)_bn_announceActivation {
    if (_active == _announcedActive) return;
    _announcedActive = _active;
    if (!_active) {
        [self _bn_tell:NSApplicationWillResignActiveNotification delegate:@selector(applicationWillResignActive:)];
        [self _bn_tell:NSApplicationDidResignActiveNotification delegate:@selector(applicationDidResignActive:)];
        [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceDidDeactivateApplicationNotification
                                                                      object:NSWorkspace.sharedWorkspace
                                                                    userInfo:@{NSWorkspaceApplicationKey : [NSRunningApplication currentApplication]}];
        return;
    }
    [self _bn_tell:NSApplicationWillBecomeActiveNotification delegate:@selector(applicationWillBecomeActive:)];
    [self _bn_tell:NSApplicationDidBecomeActiveNotification delegate:@selector(applicationDidBecomeActive:)];
    [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceDidActivateApplicationNotification
                                                                  object:NSWorkspace.sharedWorkspace
                                                                userInfo:@{NSWorkspaceApplicationKey : [NSRunningApplication currentApplication]}];
}
/* The files named on the command line, which AppKit opens at launch. "-key
 * value" pairs are defaults, not files. A program that reads its own command
 * line turns this off with NSTreatUnknownArgumentsAsOpen. */
- (NSArray<NSURL *> *)_bn_launchDocuments {
    NSMutableArray *documents = [NSMutableArray array];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *key = @"NSTreatUnknownArgumentsAsOpen";
    if ([defaults objectForKey:key] && ![defaults boolForKey:key]) return documents;
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    for (NSUInteger i = 1; i < arguments.count; i++) {
        if ([arguments[i] hasPrefix:@"-"]) {
            if (i + 1 < arguments.count && ![arguments[i + 1] hasPrefix:@"-"]) i++;
        } else if ([NSFileManager.defaultManager fileExistsAtPath:arguments[i]]) {
            [documents addObject:[NSURL fileURLWithPath:arguments[i]]];
        }
    }
    return documents;
}
- (void)finishLaunching {
    if (_launched) return;
    _launched = YES;
    [self _bn_installCoreEventHandlers];
    NSNotification *n = [NSNotification notificationWithName:NSApplicationWillFinishLaunchingNotification
                                                      object:self userInfo:nil];
    if ([_delegate respondsToSelector:@selector(applicationWillFinishLaunching:)])
        [_delegate applicationWillFinishLaunching:n];
    [self _post:NSApplicationWillFinishLaunchingNotification];
    NSArray<NSURL *> *documents = [self _bn_launchDocuments], *sent = bn_launch_urls();
    /* An application finishes launching while it handles the event that
     * launched it, which tells it why it was. */
    [[NSAppleEventManager sharedAppleEventManager] _bn_handling:bn_launch_event([documents arrayByAddingObjectsFromArray:sent])
                                                            run:^{ [self _bn_finishLaunching:documents sent:sent]; }];
}
- (void)_bn_finishLaunching:(NSArray<NSURL *> *)documents sent:(NSArray<NSURL *> *)sent {
    [self _bn_openURLs:documents];
    bn_receive_urls(sent);
    BOOL restored = [self _bn_restoreWindows];
    NSNotification *n = [NSNotification notificationWithName:NSApplicationDidFinishLaunchingNotification object:self userInfo:nil];
    if ([_delegate respondsToSelector:@selector(applicationDidFinishLaunching:)])
        [_delegate applicationDidFinishLaunching:n];
    [self _post:NSApplicationDidFinishLaunchingNotification];
    NSStatusBar *sb = [NSStatusBar systemStatusBar];
    if ([sb respondsToSelector:@selector(_bn_layout)])
        ((void (*)(id, SEL))objc_msgSend)(sb, @selector(_bn_layout));
    [self activate];
    BOOL shouldUntitled = !documents.count && !sent.count && !restored;
    if (shouldUntitled && [_delegate respondsToSelector:@selector(applicationShouldOpenUntitledFile:)])
        shouldUntitled = ((BOOL (*)(id, SEL, id))objc_msgSend)(_delegate, @selector(applicationShouldOpenUntitledFile:), self);
    if (shouldUntitled && [_delegate respondsToSelector:@selector(applicationOpenUntitledFile:)])
        ((BOOL (*)(id, SEL, id))objc_msgSend)(_delegate, @selector(applicationOpenUntitledFile:), self);
}
/* The main thread runs the main run loop from here on, which drains the
 * main dispatch queue: window server events, timers and Swift's MainActor
 * all arrive there as blocks, and run loop observers see each turn. */
- (void)run {
    BOOL outer = _running;
    _running = YES;
    _stopped = NO;
    [self finishLaunching];
    while (!_stopped) [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
    _stopped = NO; /* ends the innermost run only */
    _running = outer;
}
- (void)stop:(id)sender {
    if (self.modalWindow) [self stopModal];
    else _stopped = YES;
}
- (void)terminate:(id)sender {
    if ([_delegate respondsToSelector:@selector(applicationShouldTerminate:)] &&
        [_delegate applicationShouldTerminate:self] != NSTerminateNow)
        return; /* later, replyToApplicationShouldTerminate: decides */
    [self _bn_terminateNow];
}
- (void)_bn_terminateNow {
    [self _bn_saveWindows];
    [self _bn_tell:NSApplicationWillTerminateNotification delegate:@selector(applicationWillTerminate:)];
    exit(0);
}
- (void *)beginModalSessionForWindow:(NSWindow *)window {
    BNModalSession *s = [BNModalSession new];
    s->window = window;
    [self _bn_pushModal:window];
    [window makeKeyAndOrderFront:nil];
    return (__bridge_retained void *)s;
}
- (NSModalResponse)runModalSession:(void *)session { return session ? [self _bn_stepModal] : NSModalResponseStop; }
- (void)endModalSession:(void *)session {
    if (!session) return;
    BNModalSession *s = (__bridge_transfer BNModalSession *)session;
    if (!s->ended) [self _bn_popModal];
    s->ended = YES;
}
- (void)beginSheet:(NSWindow *)sheet modalForWindow:(NSWindow *)window modalDelegate:(id)delegate
       didEndSelector:(SEL)didEnd contextInfo:(void *)info {
    void (^done)(NSModalResponse) = ^(NSModalResponse code) {
        if (delegate && didEnd)
            ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, didEnd, sheet, code, info);
    };
    if (window) [window beginSheet:sheet completionHandler:done];
    else done([self runModalForWindow:sheet]);
}
/* The Services menu's question; no services here. */
- (id)validRequestorForSendType:(NSPasteboardType)sendType returnType:(NSPasteboardType)returnType { return nil; }
- (NSGraphicsContext *)context { return NSGraphicsContext.currentContext; }
- (void)preventWindowOrdering {}
- (void)reportException:(NSException *)exception { NSLog(@"%@: %@", exception.name, exception.reason); }
- (void)updateWindowsItem:(NSWindow *)window {}
- (void)runPageLayout:(id)sender {}
- (void)endSheet:(NSWindow *)sheet returnCode:(NSInteger)code {
    if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet returnCode:code];
    else if (NSApp.modalWindow == sheet) [NSApp stopModalWithCode:code];
}
- (void)endSheet:(NSWindow *)sheet { [self endSheet:sheet returnCode:NSModalResponseStop]; }
- (NSWindow *)makeWindowsPerform:(SEL)selector inOrder:(BOOL)ordered {
    for (NSWindow *w in self.windows)
        if ([w respondsToSelector:selector] && ((id (*)(id, SEL))objc_msgSend)(w, selector)) return w;
    return nil;
}
- (NSUInteger)enabledRemoteNotificationTypes { return 0; }
- (void)activateContextHelpMode:(id)sender {}
- (void)extendStateRestoration {}
- (void)completeStateRestoration {}
- (BOOL)isProtectedDataAvailable { return YES; }
@end

const double NSAppKitVersionNumber = 2487.0;

extern void _bn_load_main_nib_or_storyboard(NSApplication *app);

int NSApplicationMain(int argc, const char *argv[]) {
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    NSString *clsName = info[@"NSPrincipalClass"];
    Class appClass = clsName.length ? NSClassFromString(clsName) : nil;
    if (!appClass || ![appClass respondsToSelector:@selector(sharedApplication)]) appClass = [NSApplication class];
    NSApplication *app = [appClass sharedApplication];
    _bn_load_main_nib_or_storyboard(app);
    [app run];
    return 0;
}

/* For programs whose main is not NSApplicationMain. */
BOOL NSApplicationLoad(void) { return [NSApplication sharedApplication] != nil; }
