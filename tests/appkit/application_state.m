/* An application tells its delegate and observers when it becomes active or
 * stops being, is hidden and shown again, updates its windows, and when the
 * first of its windows can be seen or the last no longer can. Terminating
 * later still says that it will terminate. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static NSMutableArray<NSString *> *told, *posted;

@interface Delegate : NSObject <NSApplicationDelegate>
@end
@implementation Delegate
#define TELLS(method) - (void)method:(NSNotification *)n { CHECK(n.object == NSApp); [told addObject:n.name]; }
TELLS(applicationWillBecomeActive)
TELLS(applicationDidBecomeActive)
TELLS(applicationWillResignActive)
TELLS(applicationDidResignActive)
TELLS(applicationWillHide)
TELLS(applicationDidHide)
TELLS(applicationWillUnhide)
TELLS(applicationDidUnhide)
TELLS(applicationDidChangeOcclusionState)
TELLS(applicationWillUpdate)
TELLS(applicationDidUpdate)
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender { return NSTerminateLater; }
- (void)applicationWillTerminate:(NSNotification *)n { puts("application_state ok"); }
@end

static void turn(void) {
    [told removeAllObjects];
    [posted removeAllObjects];
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
}
/* What was told since, without the windows' updates. */
static NSString *heard(void) {
    CHECK([told isEqual:posted]);
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *name in told)
        if (![name hasSuffix:@"UpdateNotification"])
            [names addObject:[[name stringByReplacingOccurrencesOfString:@"NSApplication" withString:@""]
                                 stringByReplacingOccurrencesOfString:@"Notification" withString:@""]];
    return [names componentsJoinedByString:@" "];
}
static BOOL visible(void) { return (NSApp.occlusionState & NSApplicationOcclusionStateVisible) != 0; }

int main(void) {
    @autoreleasepool {
        told = [NSMutableArray array];
        posted = [NSMutableArray array];
        [NSApplication sharedApplication];
        Delegate *delegate = [Delegate new];
        NSApp.delegate = delegate;
        for (NSString *name in @[ NSApplicationWillBecomeActiveNotification, NSApplicationDidBecomeActiveNotification,
                                  NSApplicationWillResignActiveNotification, NSApplicationDidResignActiveNotification,
                                  NSApplicationWillHideNotification, NSApplicationDidHideNotification,
                                  NSApplicationWillUnhideNotification, NSApplicationDidUnhideNotification,
                                  NSApplicationWillUpdateNotification, NSApplicationDidUpdateNotification,
                                  NSApplicationDidChangeOcclusionStateNotification ])
            [NSNotificationCenter.defaultCenter addObserverForName:name object:NSApp queue:nil
                                                        usingBlock:^(NSNotification *n) { [posted addObject:n.name]; }];
        [NSApp finishLaunching];
        turn();
        CHECK([heard() isEqual:@"WillBecomeActive DidBecomeActive"] && NSApp.isActive && !visible());

        NSRect frame = NSMakeRect(10, 10, 100, 80);
        NSWindow *one = [[NSWindow alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        NSWindow *two = [[NSWindow alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        [one makeKeyAndOrderFront:nil];
        turn();
        CHECK([heard() isEqual:@"DidChangeOcclusionState"] && visible());
        [two orderFront:nil];
        [one orderOut:nil];
        turn();
        CHECK(!heard().length && visible()); /* another can still be seen */
        [two orderOut:nil];
        turn();
        CHECK([heard() isEqual:@"DidChangeOcclusionState"] && !visible());
        [two orderFront:nil];
        [two orderOut:nil];
        turn();
        CHECK(!heard().length); /* nothing came of it */

        [one orderFront:nil];
        turn();
        [told removeAllObjects];
        [posted removeAllObjects];
        [NSApp hide:nil];
        CHECK([heard() isEqual:@"WillHide DidHide"] && NSApp.isHidden);
        turn();
        CHECK([heard() isEqual:@"DidChangeOcclusionState WillResignActive DidResignActive"] && !NSApp.isActive && !visible());
        [NSApp unhide:nil];
        CHECK([heard() isEqual:@"DidChangeOcclusionState WillResignActive DidResignActive WillUnhide DidUnhide"]);
        turn();
        CHECK([heard() isEqual:@"DidChangeOcclusionState WillBecomeActive DidBecomeActive"] && NSApp.isActive && visible());
        [NSApp deactivate];
        [NSApp activate];
        turn();
        CHECK(!heard().length && NSApp.isActive);

        [told removeAllObjects];
        [posted removeAllObjects];
        [NSApp updateWindows];
        CHECK([told isEqual:(@[ NSApplicationWillUpdateNotification, NSApplicationDidUpdateNotification ])] && [posted isEqual:told]);
        [NSApp terminate:nil];
        [NSApp replyToApplicationShouldTerminate:NO];
        [NSApp replyToApplicationShouldTerminate:YES];
    }
    puts("FAIL: still running");
    return 1;
}
