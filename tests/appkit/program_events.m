// What clicking through Qt 5 and Sparkle programs needs: a modal session that
// starts while the program waits for an event still gets its own, a tracking
// area whose owner is no responder leaves cursor updates to the view under the
// mouse, and a framework's window controller finds its nib in the framework.
// Also the middle button, which is not the left one.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef struct _NSModalSession *NSModalSession;
@interface NSApplication (Test)
- (NSModalSession)beginModalSessionForWindow:(NSWindow *)window;
- (NSModalResponse)runModalSession:(NSModalSession)session;
- (void)endModalSession:(NSModalSession)session;
@end

@interface ClickView : NSView
@property int clicks, cursorUpdates;
@property NSInteger middle;       /* a digit for each middle button event: down 1, dragged 2, up 3 */
@end
@implementation ClickView
- (void)otherMouseDown:(NSEvent *)event { self.middle = self.middle * 10 + (event.buttonNumber == 2 ? 1 : 9); }
- (void)otherMouseDragged:(NSEvent *)event { self.middle = self.middle * 10 + 2; }
- (void)otherMouseUp:(NSEvent *)event { self.middle = self.middle * 10 + 3; }
- (void)mouseDown:(NSEvent *)event { self.clicks++; }
- (void)cursorUpdate:(NSEvent *)event { self.cursorUpdates++; }
@end

@interface AreaOwner : NSObject
@property int cursorUpdates, entered;
@end
@implementation AreaOwner
- (void)mouseEntered:(NSEvent *)event { self.entered++; }
- (void)cursorUpdate:(NSEvent *)event { self.cursorUpdates++; }
@end

/* Prepares itself in the designated initialiser, as MacVim's settings do. */
@interface PreparedController : NSWindowController
@property NSMutableArray *items;
@property int loaded;
@end
@implementation PreparedController
- (NSString *)windowNibPath { return self.windowNibName; }
- (void)loadWindow {}
- (void)windowDidLoad {
    self.loaded++;
    self.window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:YES];
}
- (instancetype)initWithWindow:(NSWindow *)w {
    if ((self = [super initWithWindow:nil])) _items = [NSMutableArray array];
    return self;
}
@end
@interface FrameworkController : NSWindowController
@end
@implementation FrameworkController
@end

static NSBundle *framework;
static NSBundle *(*original_bundle)(id, SEL, Class);
static NSBundle *bundle_for_class(id self, SEL cmd, Class cls) {
    return cls == [FrameworkController class] ? framework : original_bundle(self, cmd, cls);
}

static NSEvent *mouse(NSEventType type, NSWindow *w) {
    return [NSEvent mouseEventWithType:type location:NSMakePoint(50, 50) modifierFlags:0 timestamp:1
                          windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        ClickView *view = [[ClickView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)];
        w.contentView = view;
        [w makeKeyAndOrderFront:nil];
        [w sendEvent:mouse(NSEventTypeOtherMouseDown, w)];
        [w sendEvent:mouse(NSEventTypeOtherMouseDragged, w)];
        [w sendEvent:mouse(NSEventTypeOtherMouseUp, w)];
        CHECK(view.middle == 123 && view.clicks == 0);

        __block int inModal = -1;
        [NSTimer scheduledTimerWithTimeInterval:0.02 repeats:NO block:^(NSTimer *t) {
            [NSApp postEvent:mouse(NSEventTypeLeftMouseDown, w) atStart:NO];
            NSModalSession session = [NSApp beginModalSessionForWindow:w];
            for (int i = 0; i < 5; i++) [NSApp runModalSession:session];
            inModal = view.clicks;
            [NSApp endModalSession:session];
        }];
        NSEvent *key = [NSApp nextEventMatchingMask:NSEventMaskKeyDown untilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]
                                             inMode:NSDefaultRunLoopMode dequeue:YES];
        CHECK(!key && inModal == 1);

        AreaOwner *owner = [AreaOwner new];
        [view addTrackingArea:[[NSTrackingArea alloc] initWithRect:view.bounds
                                                           options:NSTrackingMouseEnteredAndExited | NSTrackingCursorUpdate |
                                                                   NSTrackingActiveAlways
                                                             owner:owner userInfo:nil]];
        [w sendEvent:mouse(NSEventTypeMouseMoved, w)];
        CHECK(owner.entered == 1 && owner.cursorUpdates == 0 && view.cursorUpdates == 1);

        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                             [NSString stringWithFormat:@"Kit%d.framework", getpid()]];
        NSString *resources = [root stringByAppendingPathComponent:@"Resources"];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:resources withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *nib = [resources stringByAppendingPathComponent:@"KitAlert.nib"];
        CHECK([[NSData data] writeToFile:nib atomically:YES]);
        framework = [NSBundle bundleWithPath:root];
        CHECK(framework);
        Method m = class_getClassMethod([NSBundle class], @selector(bundleForClass:));
        original_bundle = (NSBundle *(*)(id, SEL, Class))method_setImplementation(m, (IMP)bundle_for_class);
        NSWindow *mine = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 10, 10) styleMask:NSWindowStyleMaskTitled
                                                       backing:NSBackingStoreBuffered defer:YES];
        NSWindowController *keeper = [[NSWindowController alloc] initWithWindow:mine];
        CHECK(mine.windowController == keeper);
        keeper.window = nil;
        CHECK(!mine.windowController);
        PreparedController *prepared = [[PreparedController alloc] initWithWindowNibName:@"None"];
        CHECK(prepared.items && [PreparedController new].items);
        /* it makes its window itself once its nib, which has none, is loaded */
        CHECK(!prepared.isWindowLoaded && prepared.window && prepared.window == prepared.window && prepared.loaded == 1);
        /* a view taken out of its superview lasts until the pool goes, for programs without ARC */
        __weak NSView *removed;
        @autoreleasepool {
            NSView *above = [NSView new];
            @autoreleasepool {
                NSView *below = [NSView new];
                [above addSubview:below];
                removed = below;
            }
            [above.subviews[0] removeFromSuperview];
            CHECK(removed && !removed.superview && !above.subviews.count);
        }
        CHECK(!removed);
        NSWindowController *alert = [[FrameworkController alloc] initWithWindowNibName:@"KitAlert"];
        CHECK([alert.windowNibName isEqualToString:@"KitAlert"]);
        CHECK([alert.windowNibPath.lastPathComponent isEqualToString:@"KitAlert.nib"] &&
              [alert.windowNibPath containsString:root.lastPathComponent]);
        CHECK(![[NSWindowController alloc] initWithWindowNibName:@"KitAlert"].windowNibPath);
        NSWindowController *byPath = [[NSWindowController alloc] initWithWindowNibPath:nib owner:owner];
        CHECK([byPath.windowNibPath isEqualToString:nib] && byPath.owner == owner);
        [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    }
    printf("program events ok\n");
    return 0;
}
