/* NSIndexPath creation, accessors, comparison, hashing, copying, and secure coding. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSIndexPath *root = [[NSIndexPath alloc] init];
        NSIndexPath *empty = [NSIndexPath indexPathWithIndexes:NULL length:0];
        CHECK(root.length == 0 && empty.length == 0);
        CHECK([root isEqual:empty] && root.hash == empty.hash);
        CHECK([root indexAtPosition:0] == NSNotFound);
        CHECK([root indexPathByRemovingLastIndex].length == 0);
        NSUInteger *nullBuf = NULL;
        [root getIndexes:nullBuf];
        [root getIndexes:nullBuf range:NSMakeRange(0, 0)];

        NSUInteger big = (NSUInteger)(UINT64_C(1) << 36);
        NSIndexPath *single = [NSIndexPath indexPathWithIndex:8];
        NSIndexPath *first = [root indexPathByAddingIndex:8];
        NSIndexPath *child = [first indexPathByAddingIndex:big];
        NSIndexPath *sibling = [first indexPathByAddingIndex:1];
        NSIndexPath *deeper = [child indexPathByAddingIndex:3];

        CHECK(first.length == 1 && [first isEqual:single] && first.hash == single.hash);
        CHECK(child.length == 2 && deeper.length == 3);
        CHECK([child indexAtPosition:0] == 8 && [child indexAtPosition:1] == big);
        CHECK([child indexAtPosition:2] == NSNotFound);
        CHECK([[child indexPathByRemovingLastIndex] isEqual:first]);
        CHECK([[first indexPathByRemovingLastIndex] isEqual:root]);

        /* Ordering: lexicographical, prefix comes before extension. */
        CHECK([root compare:first] == NSOrderedAscending);
        CHECK([first compare:root] == NSOrderedDescending);
        CHECK([first compare:child] == NSOrderedAscending);
        CHECK([child compare:sibling] == NSOrderedDescending);
        CHECK([sibling compare:child] == NSOrderedAscending);
        CHECK([child compare:child] == NSOrderedSame);
        NSIndexPath *nilPath = nil;
        CHECK([root compare:nilPath] == NSOrderedDescending);
        CHECK([child compare:nilPath] == NSOrderedDescending);

        /* Defensive copy of input buffer and copyWithZone:. */
        NSUInteger values[] = {8, big};
        NSIndexPath *copy = [NSIndexPath indexPathWithIndexes:values length:2];
        values[0] = 0;
        CHECK([copy isEqual:child] && copy.hash == child.hash);
        CHECK([[copy copy] isEqual:child]);
        CHECK(![copy isEqual:@"8"]);
        CHECK(![copy isEqual:nilPath]);

        /* Full and range extraction. */
        NSUInteger full[3] = {0, 0, 0};
        [deeper getIndexes:full];
        CHECK(full[0] == 8 && full[1] == big && full[2] == 3);
        NSUInteger sub[2] = {0, 0};
        [deeper getIndexes:sub range:NSMakeRange(1, 2)];
        CHECK(sub[0] == big && sub[1] == 3);
        [deeper getIndexes:nullBuf range:NSMakeRange(3, 0)];

        /* Dictionary / set keying. */
        NSDictionary *map = @{root : @"root", first : @"first", child : @"child"};
        CHECK([map[empty] isEqualToString:@"root"]);
        CHECK([map[single] isEqualToString:@"first"]);
        CHECK([map[copy] isEqualToString:@"child"]);

        /* NSSecureCoding round-trip for empty, single, and multi-element paths. */
        CHECK([NSIndexPath supportsSecureCoding]);
        for (NSIndexPath *p in @[ root, single, [NSIndexPath indexPathWithIndex:big], deeper ]) {
            NSError *err = nil;
            NSData *data = [NSKeyedArchiver archivedDataWithRootObject:p requiringSecureCoding:YES error:&err];
            CHECK(data != nil && err == nil);
            NSIndexPath *decoded = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSIndexPath class] fromData:data error:&err];
            CHECK(decoded != nil && err == nil && [decoded isEqual:p] && decoded.length == p.length);
        }
    }
    puts("indexpath ok");
    return 0;
}
