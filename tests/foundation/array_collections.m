/* NSArray & NSMutableArray initializers, removals, indexed mutations, and selector dispatch. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface SelectorTarget : NSObject
@property NSUInteger hits;
@property (nonatomic, strong) id lastArg;
@property (nonatomic, weak) NSMutableArray *owner;
- (void)bump;
- (void)record:(id)arg;
- (void)recordOrder:(NSMutableArray *)log;
- (void)removeSelfFromOwner;
@end

@implementation SelectorTarget
- (void)bump { self.hits++; }
- (void)record:(id)arg { self.lastArg = arg; }
- (void)recordOrder:(NSMutableArray *)log { [log addObject:self]; }
- (void)removeSelfFromOwner { [self.owner removeObjectIdenticalTo:self]; self.hits++; }
@end

int main(void) {
    @autoreleasepool {
        /* 1. Variadic initWithObjects: and arrayWithObjects:. */
        NSArray *eight = [[NSArray alloc] initWithObjects:@"one", @"two", @3, @"four", @"five",
                                                          @"six", @"seven", @"eight", nil];
        CHECK(eight.count == 8 && [eight[0] isEqual:@"one"] &&
              [eight[2] isEqual:@3] && [eight.lastObject isEqual:@"eight"]);
        NSArray *many = [[NSArray alloc] initWithObjects:@1, @2, @3, @4, @5, @6, @7, @8, @9, @10,
                                                         @11, @12, @13, @14, @15, @16, @17, @18, nil];
        CHECK(many.count == 18 && [many[0] isEqual:@1] && [many[17] isEqual:@18]);
        NSArray *emptyInit = [[NSArray alloc] initWithObjects:nil, nil];
        NSArray *emptyFactory = [NSArray arrayWithObjects:nil, nil];
        CHECK(emptyInit.count == 0 && emptyFactory.count == 0);
        NSMutableArray *mutVarargs = [[NSMutableArray alloc] initWithObjects:@"x", nil];
        [mutVarargs addObject:@"y"];
        CHECK([mutVarargs isEqualToArray:(@[ @"x", @"y" ])]);

        /* 2. initWithArray:copyItems:. */
        NSMutableString *name = [NSMutableString stringWithString:@"original"];
        NSArray *source = @[ name ];
        NSArray *shared = [[NSArray alloc] initWithArray:source copyItems:NO];
        NSArray *copied = [[NSArray alloc] initWithArray:source copyItems:YES];
        CHECK(shared.firstObject == name && copied.firstObject != name);
        [name appendString:@" updated"];
        CHECK([shared.firstObject isEqualToString:@"original updated"]);
        CHECK([copied.firstObject isEqualToString:@"original"]);
        NSMutableArray *mutCopied = [[NSMutableArray alloc] initWithArray:source copyItems:YES];
        [mutCopied addObject:@"another"];
        CHECK(mutCopied.count == 2 && mutCopied[0] != name);
        NSArray *nilArr = nil;
        NSArray *fromNilNo = [[NSArray alloc] initWithArray:nilArr copyItems:NO];
        NSArray *fromNilYes = [[NSArray alloc] initWithArray:nilArr copyItems:YES];
        NSMutableArray *mutFromNil = [[NSMutableArray alloc] initWithArray:nilArr copyItems:YES];
        CHECK(fromNilNo.count == 0 && fromNilYes.count == 0 && mutFromNil.count == 0);
        [mutFromNil addObject:@"ok"];
        CHECK(mutFromNil.count == 1);

        /* 3. Object removal: removeObject:, inRange:, IdenticalTo:, inRange:, removeObjectsInArray:. */
        NSMutableString *s1 = [NSMutableString stringWithString:@"drop"];
        NSMutableString *s2 = [NSMutableString stringWithString:@"drop"];
        NSMutableArray *rem = [@[ @"one", s1, @"two", s2, @"drop", @"three" ] mutableCopy];
        [rem removeObjectIdenticalTo:s2 inRange:NSMakeRange(0, 3)];
        CHECK(rem.count == 6); /* s2 is at index 3, outside [0, 3) */
        [rem removeObjectIdenticalTo:s2 inRange:NSMakeRange(2, 3)];
        CHECK(rem.count == 5 && [rem[1] isEqual:@"drop"] && [rem[3] isEqual:@"drop"]);
        [rem removeObject:@"drop" inRange:NSMakeRange(0, 2)];
        CHECK([rem isEqualToArray:(@[ @"one", @"two", @"drop", @"three" ])]);
        [rem removeObject:@"drop" inRange:NSMakeRange(4, 0)]; /* empty range at end */
        CHECK(rem.count == 4);
        id nilObj = nil;
        [rem removeObject:nilObj inRange:NSMakeRange(0, rem.count)];
        [rem removeObjectIdenticalTo:nilObj inRange:NSMakeRange(0, rem.count)];
        CHECK(rem.count == 4);
        [rem removeObject:@"drop"];
        CHECK([rem isEqualToArray:(@[ @"one", @"two", @"three" ])]);

        /* Self-retained removal target: array holds only reference to removed element. */
        NSMutableArray *onlyRef = [NSMutableArray array];
        [onlyRef addObject:[NSMutableString stringWithString:@"ephemeral"]];
        [onlyRef addObject:[NSMutableString stringWithString:@"keep"]];
        [onlyRef addObject:[NSMutableString stringWithString:@"ephemeral"]];
        [onlyRef removeObject:onlyRef[2]];
        CHECK([onlyRef isEqualToArray:(@[ @"keep" ])]);

        /* removeObjectsInArray: (small, empty, nil, self-alias, large >16 set path). */
        NSString *equal = [NSMutableString stringWithString:@"drop"];
        NSMutableArray *a = [@[ @"one", @"drop", @"two", equal, @"drop" ] mutableCopy];
        [a removeObjectsInArray:@[ @"missing", equal, @"drop" ]];
        CHECK([a isEqualToArray:(@[ @"one", @"two" ])]);
        [a removeObjectsInArray:@[]];
        [a removeObjectsInArray:nilArr];
        CHECK(a.count == 2);
        [a removeObjectsInArray:a];
        CHECK(a.count == 0);

        NSMutableArray *bigArr = [NSMutableArray array];
        NSMutableArray *bigDrop = [NSMutableArray array];
        for (NSUInteger i = 0; i < 40; i++) [bigArr addObject:@(i)];
        for (NSUInteger i = 0; i < 40; i += 2) [bigDrop addObject:@(i)];
        [bigArr removeObjectsInArray:bigDrop];
        CHECK(bigArr.count == 20 && [bigArr[0] isEqual:@1] && [bigArr[19] isEqual:@39]);

        /* 4. Indexed mutations: removeObjectsAtIndexes:, insertObjects:atIndexes:, replaceObjectsAtIndexes:withObjects:. */
        NSMutableArray *idxArr = [@[ @"a", @"b", @"c", @"d", @"e", @"f" ] mutableCopy];
        NSMutableIndexSet *indexes = [NSMutableIndexSet indexSet];
        [indexes addIndex:4];
        [indexes addIndex:1];
        [indexes addIndex:2];
        [idxArr removeObjectsAtIndexes:indexes];
        CHECK([idxArr isEqualToArray:(@[ @"a", @"d", @"f" ])]);
        [idxArr removeObjectsAtIndexes:[NSIndexSet indexSet]];
        CHECK(idxArr.count == 3);
        [idxArr removeObjectsAtIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 3)]];
        CHECK(idxArr.count == 0);

        [idxArr addObject:@"keep"];
        NSMutableIndexSet *spots = [NSMutableIndexSet indexSet];
        [spots addIndex:2];
        [spots addIndex:0];
        [idxArr insertObjects:@[ @"first", @"last" ] atIndexes:spots];
        CHECK([idxArr isEqualToArray:(@[ @"first", @"keep", @"last" ])]);
        [idxArr insertObjects:@[] atIndexes:[NSIndexSet indexSet]];
        CHECK(idxArr.count == 3);

        /* Aliasing on insertObjects:atIndexes:. */
        NSMutableArray *alias = [@[ @"same" ] mutableCopy];
        [alias insertObjects:alias atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(1, 1)]];
        CHECK([alias isEqualToArray:(@[ @"same", @"same" ])]);

        /* replaceObjectsAtIndexes:withObjects: + aliasing. */
        NSMutableArray *rep = [@[ @"zero", @"one", @"two", @"three", @"four" ] mutableCopy];
        NSMutableIndexSet *repSpots = [NSMutableIndexSet indexSet];
        [repSpots addIndex:3];
        [repSpots addIndex:1];
        [rep replaceObjectsAtIndexes:repSpots withObjects:@[ @"ONE", @"THREE" ]];
        CHECK([rep isEqualToArray:(@[ @"zero", @"ONE", @"two", @"THREE", @"four" ])]);
        [rep replaceObjectsAtIndexes:[NSIndexSet indexSet] withObjects:@[]];
        CHECK(rep.count == 5);
        NSMutableArray *revAlias = [@[ @"x", @"y" ] mutableCopy];
        [revAlias replaceObjectsAtIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)]
                              withObjects:@[ revAlias[1], revAlias[0] ]];
        CHECK([revAlias isEqualToArray:(@[ @"y", @"x" ])]);

        /* Large (>64) indexed insert / replace / remove exercising heap path. */
        NSMutableArray *bulk = [NSMutableArray array];
        NSMutableArray *bulkVals = [NSMutableArray array];
        NSMutableIndexSet *bulkIdx = [NSMutableIndexSet indexSet];
        for (NSUInteger i = 0; i < 80; i++) {
            [bulkVals addObject:@(i)];
            [bulkIdx addIndex:i];
        }
        [bulk insertObjects:bulkVals atIndexes:bulkIdx];
        CHECK(bulk.count == 80 && [bulk[79] isEqual:@79]);
        [bulk removeObjectsAtIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(10, 65)]];
        CHECK(bulk.count == 15 && [bulk[9] isEqual:@9] && [bulk[10] isEqual:@75]);

        /* 5. makeObjectsPerformSelector: and makeObjectsPerformSelector:withObject:. */
        SelectorTarget *t1 = [SelectorTarget new], *t2 = [SelectorTarget new];
        NSArray *targets = @[ t1, t2, t1 ];
        [targets makeObjectsPerformSelector:@selector(bump)];
        [targets makeObjectsPerformSelector:@selector(record:) withObject:@"payload"];
        CHECK(t1.hits == 2 && t2.hits == 1);
        CHECK([t1.lastArg isEqual:@"payload"] && [t2.lastArg isEqual:@"payload"]);
        [targets makeObjectsPerformSelector:@selector(record:) withObject:nil];
        CHECK(t1.lastArg == nil && t2.lastArg == nil);
        NSMutableArray *orderLog = [NSMutableArray array];
        [targets makeObjectsPerformSelector:@selector(recordOrder:) withObject:orderLog];
        CHECK(orderLog.count == 3 && orderLog[0] == t1 && orderLog[1] == t2 && orderLog[2] == t1);
        [@[] makeObjectsPerformSelector:@selector(bump)];
        [@[] makeObjectsPerformSelector:@selector(record:) withObject:@"unused"];

        /* Mutation during makeObjectsPerformSelector: must safely visit snapshot. */
        NSMutableArray *mutating = [@[ t1, t2 ] mutableCopy];
        t1.owner = mutating;
        t2.owner = mutating;
        t1.hits = 0;
        t2.hits = 0;
        [mutating makeObjectsPerformSelector:@selector(removeSelfFromOwner)];
        CHECK(t1.hits == 1 && t2.hits == 1 && mutating.count == 0);
    }
    puts("array_collections ok");
    return 0;
}
