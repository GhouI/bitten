#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
@interface KeyField : NSTextField
@end
@implementation KeyField
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)becomeFirstResponder { return YES; }
@end
int main(void) {
    @autoreleasepool {
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,320,200) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        KeyField *a = [[KeyField alloc] initWithFrame:NSMakeRect(10,150,80,25)];
        KeyField *b = [[KeyField alloc] initWithFrame:NSMakeRect(10,30,80,25)];
        a.editable = b.editable = YES;
        [w.contentView addSubview:a];
        [w.contentView addSubview:b];
        CHECK([w makeFirstResponder:a]);
        [w recalculateKeyViewLoop];
        CHECK(w.firstResponder == a);
        a.hidden = YES;
        [w recalculateKeyViewLoop];
        CHECK(w.firstResponder == b);
    }
    return 0;
}
