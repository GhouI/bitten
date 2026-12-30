/* NSOrderedSet and NSMutableOrderedSet. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        NSOrderedSet *s = [NSOrderedSet orderedSetWithArray:@[ @"c", @"a", @"c", @"b" ]];
        CHECK(s.count == 3 && [s.array isEqual:@[ @"c", @"a", @"b" ]] && [s indexOfObject:@"b"] == 2 && [s indexOfObject:@"x"] == NSNotFound);
        CHECK([s.firstObject isEqual:@"c"] && [s.lastObject isEqual:@"b"] && [s[1] isEqual:@"a"]);
        CHECK([s isEqual:[NSOrderedSet orderedSetWithObjects:@"c", @"a", @"b", nil]] && ![s isEqual:[NSOrderedSet orderedSetWithArray:@[ @"a", @"b", @"c" ]]]);
        CHECK([[NSOrderedSet orderedSetWithArray:@[ @"c", @"b" ]] isSubsetOfOrderedSet:s] && ![[NSOrderedSet orderedSetWithArray:@[ @"b", @"c" ]] isSubsetOfOrderedSet:s]);
        NSMutableOrderedSet *m = [s mutableCopy];
        [m insertObject:@"d" atIndex:0];
        [m insertObject:@"a" atIndex:0];
        CHECK([m.array isEqual:@[ @"d", @"c", @"a", @"b" ]] && s.count == 3);
        [m moveObjectsAtIndexes:[NSIndexSet indexSetWithIndex:0] toIndex:3];
        CHECK([m.array isEqual:@[ @"c", @"a", @"b", @"d" ]]);
        [m removeObject:@"a"];
        m[0] = @"e";
        CHECK([m.array isEqual:@[ @"e", @"b", @"d" ]] && ![m containsObject:@"c"]);
        [m minusSet:[NSSet setWithObject:@"b"]];
        [m unionOrderedSet:s];
        CHECK([m.array isEqual:@[ @"e", @"d", @"c", @"a", @"b" ]]);
        [m sortUsingComparator:^NSComparisonResult(id a, id b) { return [a compare:b]; }];
        NSMutableString *joined = [NSMutableString string];
        for (NSString *o in m) [joined appendString:o];
        CHECK([joined isEqual:@"abcde"]);
        NSSet *plain = [NSSet setWithObject:@"x"];
        CHECK([[plain setByAddingObjectsFromArray:@[@"y", @"x"]] isEqual:([NSSet setWithObjects:@"x", @"y", nil])]);
        CHECK([[plain setByAddingObjectsFromSet:[NSSet setWithObject:@"z"]] isEqual:([NSSet setWithObjects:@"x", @"z", nil])] && plain.count == 1);
        puts("ordered sets: ok");
    }
    return 0;
}
