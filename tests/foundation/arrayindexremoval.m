#import <Foundation/Foundation.h>
#include <stdio.h>
@interface NSIndexSet : NSObject
+ (instancetype)indexSet;
+ (instancetype)indexSetWithIndexesInRange:(NSRange)range;
@end
@interface NSMutableIndexSet : NSIndexSet
- (void)addIndex:(NSUInteger)index;
@end
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        NSMutableArray *a = [@[ @"a", @"b", @"c", @"d", @"e", @"f" ] mutableCopy];
        NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
        [indexes addIndex:4];
        [indexes addIndex:1];
        [indexes addIndex:2];
        [a removeObjectsAtIndexes:indexes];
        CHECK(([a isEqualToArray:@[@"a",@"d",@"f"]]));
        [a removeObjectsAtIndexes:[NSIndexSet indexSet]];
        CHECK(a.count == 3);
        [a removeObjectsAtIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0,3)]];
        CHECK(a.count == 0);
        [a addObject:@"keep"];
        NSMutableIndexSet *spots = [NSMutableIndexSet indexSet];
        [spots addIndex:2];
        [spots addIndex:0];
        [a insertObjects:@[@"first", @"last"] atIndexes:spots];
        CHECK(([a isEqualToArray:@[@"first",@"keep",@"last"]]));
        NSMutableArray *alias = [@[@"same"] mutableCopy];
        [alias insertObjects:alias atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1,1)]];
        CHECK(([alias isEqualToArray:@[@"same",@"same"]]));

    }
    return 0;
}
