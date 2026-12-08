#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSMenu *context = [[NSMenu alloc] initWithTitle:@"Context"];
        NSResponder *responder = [NSResponder new];
        CHECK(responder.menu == nil);
        responder.menu = context;
        CHECK(responder.menu == context);
        NSApplication *app = [NSApplication sharedApplication];
        app.menu = context;
        CHECK(app.mainMenu == context);
        NSMenu *main = [[NSMenu alloc] initWithTitle:@"Main"];
        app.mainMenu = main;
        CHECK(app.menu == main && responder.menu == context);
        app.menu = nil;
        CHECK(app.mainMenu == nil);
    }
    puts("AppKit responder menus ok");
    return 0;
}
