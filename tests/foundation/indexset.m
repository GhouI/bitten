// NSIndexSet: ranges that merge and split, very large ones, and random
// changes checked against a plain array of flags.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
enum { N = 80 };

int main(void) {
    @autoreleasepool {
        NSMutableIndexSet *s = [NSMutableIndexSet indexSet];
        CHECK(s.count == 0 && s.firstIndex == NSNotFound && s.lastIndex == NSNotFound && [s indexGreaterThanIndex:0] == NSNotFound);
        [s addIndexesInRange:NSMakeRange(5, NSNotFound - 5)];
        CHECK(s.count == NSNotFound - 5 && [s containsIndex:1ull << 40] && s.lastIndex == NSNotFound - 1);
        [s removeIndexesInRange:NSMakeRange(8, NSNotFound - 8)];
        CHECK(s.count == 3 && s.lastIndex == 7 && [s isEqual:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(5, 3)]]);
        BOOL raised = NO;
        @try { [s addIndexesInRange:NSMakeRange(NSNotFound, 1)]; } @catch (NSException *e) { raised = YES; }
        CHECK(raised);

        BOOL flags[N + 20] = {0};
        [s removeAllIndexes];
        srand(7);
        for (int round = 0; round < 4000; round++) {
            NSRange r = NSMakeRange((NSUInteger)rand() % N, (NSUInteger)rand() % 12);
            BOOL add = rand() & 1;
            for (NSUInteger i = r.location; i < NSMaxRange(r); i++) flags[i] = add;
            if (add) [s addIndexesInRange:r];
            else [s removeIndexesInRange:r];
            NSUInteger count = 0, first = NSNotFound, last = NSNotFound, q = (NSUInteger)rand() % N, above = NSNotFound, below = NSNotFound, within = 0;
            for (NSUInteger i = 0; i < N + 20; i++) {
                CHECK([s containsIndex:i] == flags[i]);
                if (!flags[i]) continue;
                count++;
                if (first == NSNotFound) first = i;
                last = i;
                if (i > q && above == NSNotFound) above = i;
                if (i < q) below = i;
                if (NSLocationInRange(i, r)) within++;
            }
            CHECK(s.count == count && s.firstIndex == first && s.lastIndex == last);
            CHECK([s indexGreaterThanIndex:q] == above && [s indexLessThanIndex:q] == below && [s countOfIndexesInRange:r] == within);
        }
        const BOOL *set = flags;
        __block NSUInteger seen = 0, previous = NSNotFound;
        [s enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger i, BOOL *stop) {
            CHECK(set[i] && i < previous);
            previous = i;
            seen++;
        }];
        CHECK(seen == s.count);
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:s requiringSecureCoding:YES error:NULL];
        CHECK([[NSKeyedUnarchiver unarchivedObjectOfClass:[NSIndexSet class] fromData:data error:NULL] isEqual:s]);

        NSMutableIndexSet *m = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(2, 4)]; /* 2 3 4 5 */
        [m shiftIndexesStartingAtIndex:4 by:3];
        CHECK(m.count == 4 && [m containsIndexesInRange:NSMakeRange(2, 2)] && [m containsIndexesInRange:NSMakeRange(7, 2)]);
        [m shiftIndexesStartingAtIndex:7 by:-4];
        CHECK(m.count == 3 && [m containsIndexesInRange:NSMakeRange(2, 3)]);
        NSUInteger got[2];
        NSRange in = NSMakeRange(0, 10);
        CHECK([m getIndexes:got maxCount:2 inIndexRange:&in] == 2 && got[1] == 3 && in.location == 4 && NSMaxRange(in) == 10);
        CHECK([m indexesPassingTest:^BOOL(NSUInteger i, BOOL *stop) { return i & 1; }].count == 1);
    }
    printf("index sets ok\n");
    return 0;
}
