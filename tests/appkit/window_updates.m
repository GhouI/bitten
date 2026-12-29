// Windows update (and toolbars validate) after events, in the run loop and in
// modal sessions, and when asked to; not each time a session looks for events,
// so validating may ask for a redraw without starting an endless loop of both.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef struct _NSModalSession *NSModalSession;
@interface NSApplication (Test)
- (NSModalSession)beginModalSessionForWindow:(NSWindow *)window;
- (NSModalResponse)runModalSession:(NSModalSession)session;
- (void)endModalSession:(NSModalSession)session;
@end

static int updates, events, validated, drawn;

@interface CountingApplication : NSApplication
@end
@implementation CountingApplication
- (void)updateWindows { updates++; [super updateWindows]; }
- (void)sendEvent:(NSEvent *)event { events++; [super sendEvent:event]; }
@end

@interface DrawnView : NSView
@end
@implementation DrawnView
- (void)drawRect:(NSRect)r { drawn++; }
@end

@interface Bar : NSObject <NSToolbarDelegate>
@property (strong) NSView *view;
@end
@implementation Bar
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)t { return @[ @"item" ]; }
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)t { return @[ @"item" ]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)t itemForItemIdentifier:(NSString *)ident willBeInsertedIntoToolbar:(BOOL)f {
    NSToolbarItem *i = [[NSToolbarItem alloc] initWithItemIdentifier:ident];
    i.label = @"Item";
    i.target = self;
    i.action = @selector(clicked:);
    return i;
}
- (void)clicked:(id)sender {}
- (BOOL)validateToolbarItem:(NSToolbarItem *)i {
    validated++;
    self.view.needsDisplay = YES;
    return YES;
}
@end

static void after(double seconds, void (^block)(void)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), dispatch_get_main_queue(), block);
}
static void post(void) {
    [NSApp postEvent:[NSEvent mouseEventWithType:NSEventTypeMouseMoved location:NSMakePoint(5, 5) modifierFlags:0 timestamp:0
                                    windowNumber:NSApp.windows.firstObject.windowNumber context:nil eventNumber:0
                                      clickCount:0 pressure:0]
             atStart:NO];
}
static void turn(double seconds) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow > 0) [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:end];
}

int main(void) {
    @autoreleasepool {
        [CountingApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 300, 200) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        Bar *bar = [Bar new];
        bar.view = [[DrawnView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)];
        [w.contentView addSubview:bar.view];
        NSToolbar *t = [[NSToolbar alloc] initWithIdentifier:@"bar"];
        t.delegate = bar;
        w.toolbar = t;
        [w makeKeyAndOrderFront:nil];
        turn(0.3);
        CHECK(validated > 0 && drawn > 0);

        /* A modal session nothing happens in: its loop turns, a timer fires
         * and draws, and the windows are left alone. */
        __block int fired = 0;
        NSTimer *timer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *x) { fired++; bar.view.needsDisplay = YES; }];
        [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];
        updates = events = validated = drawn = 0;
        after(0.6, ^{ [NSApp stopModal]; });
        [NSApp runModalForWindow:w];
        [timer invalidate];
        CHECK(fired >= 2 && !events);
        CHECK(!updates && !validated);
        CHECK(drawn >= 2 && drawn <= fired + 2);

        /* Events posted during one, from another thread too, are handled, and
         * each brings an update, whose validation's redraw is drawn. */
        updates = events = validated = drawn = 0;
        __block int before = 0;
        after(0.1, ^{ post(); });
        after(0.3, ^{
            before = updates;
            [NSThread detachNewThreadWithBlock:^{ @autoreleasepool { post(); } }];
        });
        after(0.6, ^{ [NSApp stopModal]; });
        [NSApp runModalForWindow:w];
        CHECK(events == 2 && before == 1 && updates == 2);
        CHECK(validated == 2 && drawn >= 2 && drawn <= 4);

        /* and so does asking for one, without an event */
        updates = events = validated = 0;
        after(0.1, ^{ [NSApp setWindowsNeedUpdate:YES]; });
        after(0.4, ^{ [NSApp stopModal]; });
        [NSApp runModalForWindow:w];
        CHECK(!events && updates == 1 && validated == 1);

        /* a session run in steps */
        updates = events = validated = 0;
        NSModalSession session = [NSApp beginModalSessionForWindow:w];
        for (int i = 0; i < 20; i++) [NSApp runModalSession:session];
        CHECK(!events && !updates && !validated);
        post();
        for (int i = 0; i < 20; i++) [NSApp runModalSession:session];
        CHECK(events == 1 && updates == 1 && validated == 1);
        [NSApp endModalSession:session];

        /* the run loop */
        updates = events = validated = 0;
        turn(0.2);
        CHECK(!events && !updates && !validated);
        post();
        turn(0.2);
        CHECK(events == 1 && updates == 1 && validated == 1);

        /* A loop that asks for its events itself takes them without one. */
        updates = events = 0;
        post();
        CHECK([NSApp nextEventMatchingMask:NSEventMaskMouseMoved untilDate:[NSDate dateWithTimeIntervalSinceNow:1]
                                    inMode:NSEventTrackingRunLoopMode dequeue:YES]);
        turn(0.1);
        CHECK(!events && !updates);
    }
    printf("window updates ok\n");
    return 0;
}
