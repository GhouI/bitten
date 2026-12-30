/* Controllers are in the responder chain: a view's comes after the view,
 * a window's after the window. What neither the key window nor its delegate
 * handles, the main window may. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static int downs, controlled;
@interface Controller : NSViewController
@end
@implementation Controller
- (void)loadView { self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 100)]; }
- (void)mouseDown:(NSEvent *)event { downs++; }
- (void)copyIt:(id)sender { controlled++; }
@end
@interface WindowController : NSWindowController
@end
@implementation WindowController
- (void)printIt:(id)sender {}
@end
@interface Panel : NSPanel
@end
@implementation Panel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
@end
@interface Focus : NSView
@end
@implementation Focus
- (BOOL)acceptsFirstResponder { return YES; }
@end

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(50, 50, 200, 100) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        Controller *controller = [Controller new];
        NSView *view = controller.view;
        [w.contentView addSubview:view];
        CHECK(view.nextResponder == controller && controller.nextResponder == w.contentView);
        CHECK(w.contentView.nextResponder == w && !w.nextResponder);
        WindowController *owner = [[WindowController alloc] initWithWindow:w];
        CHECK(w.nextResponder == owner && !owner.nextResponder);

        /* A press on a view that does nothing with it reaches the controller of the view it is in. */
        Focus *cover = [[Focus alloc] initWithFrame:view.bounds];
        [view addSubview:cover];
        [w makeKeyAndOrderFront:nil];
        [NSApp sendEvent:[NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:NSMakePoint(20, 20) modifierFlags:0 timestamp:0
                                        windowNumber:w.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1]];
        CHECK(downs == 1 && w.firstResponder == cover);
        CHECK([NSApp sendAction:@selector(copyIt:) to:nil from:nil] && controlled == 1);
        CHECK([NSApp targetForAction:@selector(printIt:)] == owner);

        /* From a panel that is key, the main window is asked next. */
        Panel *panel = [[Panel alloc] initWithContentRect:NSMakeRect(60, 60, 80, 40) styleMask:NSWindowStyleMaskTitled
                                                  backing:NSBackingStoreBuffered defer:NO];
        [panel makeKeyAndOrderFront:nil];
        CHECK(NSApp.keyWindow == panel && NSApp.mainWindow == w);
        CHECK([NSApp targetForAction:@selector(copyIt:)] == controller);

        [view removeFromSuperview];
        CHECK(view.nextResponder == controller && !controller.nextResponder && !w.contentView.subviews.count);
        @autoreleasepool {
            Controller *gone = [Controller new];
            view = gone.view;
            [w.contentView addSubview:view];
            CHECK(view.nextResponder == gone);
        }
        CHECK(view.nextResponder == w.contentView);
    }
    puts("controllers_respond ok");
    return 0;
}
