#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        NSToolbarItem *item = [[NSToolbarItem alloc] initWithItemIdentifier:@"queue"];
        CHECK(item.possibleLabels.count == 0);
        NSMutableSet *input = [NSMutableSet set];
        [input addObject:@"Queue"];
        [input addObject:@"Show the entire queue"];
        item.possibleLabels = input;
        [input removeAllObjects];
        CHECK(item.possibleLabels.count == 2);
        NSToolbarItem *copy = [item copy];
        CHECK([copy.possibleLabels containsObject:@"Show the entire queue"]);
    }
    return 0;
}
