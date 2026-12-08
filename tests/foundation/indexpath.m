#import <Foundation/Foundation.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d\n", __LINE__); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        NSIndexPath *root = [[NSIndexPath alloc] init];
        NSIndexPath *first = [root indexPathByAddingIndex:8];
        NSIndexPath *child = [first indexPathByAddingIndex:UINT64_C(1) << 36];
        NSIndexPath *sibling = [first indexPathByAddingIndex:1];
        CHECK(root.length == 0 && first.length == 1 && child.length == 2);
        CHECK([child indexAtPosition:0] == 8 && [child indexAtPosition:1] == (UINT64_C(1) << 36));
        CHECK([child indexAtPosition:2] == NSNotFound);
        CHECK([root indexPathByRemovingLastIndex].length == 0);
        CHECK([[child indexPathByRemovingLastIndex] isEqual:first]);
        CHECK([first compare:child] == NSOrderedAscending && [child compare:sibling] == NSOrderedDescending);
        NSUInteger values[] = {8, UINT64_C(1) << 36};
        NSIndexPath *copy = [NSIndexPath indexPathWithIndexes:values length:2];
        values[0] = 0;
        CHECK([copy isEqual:child] && copy.hash == child.hash && [[copy copy] isEqual:child]);
        CHECK(![copy isEqual:@"8"]);
        NSUInteger out = 0;
        [child getIndexes:&out range:NSMakeRange(1, 1)];
        CHECK(out == (UINT64_C(1) << 36));
    }
    return 0;
}
