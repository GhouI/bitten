#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        NSView *left = [[NSView alloc] initWithFrame:NSMakeRect(0,0,30,20)];
        NSView *right = [[NSView alloc] initWithFrame:NSMakeRect(0,0,30,20)];
        NSDictionary *bindings = NSDictionaryOfVariableBindings(left,   right);
        CHECK(bindings.count == 2 && bindings[@"left"] == left && bindings[@"right"] == right);
        CHECK([_NSDictionaryOfVariableBindings(@" \t", nil) count] == 0);
    }
    return 0;
}
