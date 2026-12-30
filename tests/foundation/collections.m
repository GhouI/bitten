// What arrays, dictionaries, sets and pointer tables do beyond the everyday:
// how they print, counted sets, differences, and tables with functions of
// their own.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, b) do { id a_ = (a), b_ = (b); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

static NSInteger by_length(id a, id b, void *context) { return (NSInteger)[a length] - (NSInteger)[b length]; }

static void printed(void) {
    SAME(([@[ @1, @[ @"a b", @2 ] ] description]), @"(\n    1,\n        (\n        \"a b\",\n        2\n    )\n)");
    SAME(([@{@"k" : @{@"n" : @"x"}, @"a-b" : @"q\"\n"} description]), @"{\n    \"a-b\" = \"q\\\"\\n\";\n    k =     {\n        n = x;\n    };\n}");
    SAME([@[] description], @"(\n)");
    SAME([@[ @"" ] description], @"(\n    \"\"\n)");
    SAME([@[ @"caf\u00e9" ] description], @"(\n    \"caf\\U00e9\"\n)");
    SAME([[NSSet setWithObject:@"one two"] description], @"{(\n    \"one two\"\n)}");
    SAME([@[ @1 ] descriptionWithLocale:nil indent:1], @"    (\n        1\n    )");
    SAME([(@{@"b" : @"2", @"a" : @"say \"hi\""}) descriptionInStringsFileFormat], @"\"a\" = \"say \\\"hi\\\"\";\n\"b\" = \"2\";\n");
}

static void arrays(void) {
    NSArray *a = @[ @"a", @"b", @"c", @"b" ];
    __unsafe_unretained id two[2];
    [a getObjects:two range:NSMakeRange(1, 2)];
    CHECK(two[0] == a[1] && two[1] == a[2]);
    RAISES(NSRangeException, [a getObjects:two range:NSMakeRange(3, 2)]);
    SAME(([a firstObjectCommonWithArray:@[ @"c", @"b" ]]), @"b");
    CHECK(![a firstObjectCommonWithArray:@[ @"z" ]]);
    id object = [NSObject new];
    NSArray *twice = @[ object, @1, object ];
    CHECK([twice indexOfObjectIdenticalTo:object inRange:NSMakeRange(1, 2)] == 2);
    CHECK([twice indexOfObjectIdenticalTo:object inRange:NSMakeRange(1, 1)] == NSNotFound);
    SAME([(@[ @"/x/a.txt", @"b.png", @"c" ]) pathsMatchingExtensions:(@[ @"txt", @"png" ])], (@[ @"/x/a.txt", @"b.png" ]));
    NSArray *words = @[ @"ccc", @"a", @"bb" ], *sorted = @[ @"a", @"bb", @"ccc" ];
    SAME([words sortedArrayUsingFunction:by_length context:NULL hint:words.sortedArrayHint], sorted);
    CHECK([sorted indexOfObject:@"b" inSortedRange:NSMakeRange(0, 3) options:NSBinarySearchingInsertionIndex
                 usingComparator:^NSComparisonResult(id x, id y) { return [x compare:y]; }] == 1);
    NSMutableArray *m = [a mutableCopy];
    [m replaceObjectsInRange:NSMakeRange(1, 2) withObjectsFromArray:@[ @"X", @"Y", @"Z" ]];
    SAME(m, (@[ @"a", @"X", @"Y", @"Z", @"b" ]));
    [m replaceObjectsInRange:NSMakeRange(0, 4) withObjectsFromArray:m range:NSMakeRange(2, 1)];
    SAME(m, (@[ @"Y", @"b" ]));
    RAISES(NSRangeException, [m replaceObjectsInRange:NSMakeRange(1, 2) withObjectsFromArray:@[]]);
    SAME(m, (@[ @"Y", @"b" ]));
}

static void dictionaries(void) {
    NSDictionary *d = @{@"a" : @1, @"b" : @2, @"c" : @3};
    SAME([d keysOfEntriesPassingTest:^BOOL(id k, id o, BOOL *stop) { return [o intValue] > 1; }], ([NSSet setWithObjects:@"b", @"c", nil]));
    __block int calls = 0;
    CHECK([d keysOfEntriesPassingTest:^BOOL(id k, id o, BOOL *stop) { calls++; *stop = YES; return YES; }].count == 1 && calls == 1);
    SAME([d objectsForKeys:(@[ @"c", @"z" ]) notFoundMarker:@0], (@[ @3, @0 ]));
    NSMutableString *held = [NSMutableString stringWithString:@"x"];
    NSDictionary *deep = [[NSDictionary alloc] initWithDictionary:@{@"k" : held} copyItems:YES],
                 *shallow = [[NSDictionary alloc] initWithDictionary:@{@"k" : held} copyItems:NO];
    [held appendString:@"y"];
    SAME(deep[@"k"], @"x");
    SAME(shallow[@"k"], @"xy");
    NSMutableDictionary *m = [NSMutableDictionary dictionaryWithSharedKeySet:[NSDictionary sharedKeySetForKeys:@[ @"a" ]]];
    m[@"a"] = @1;
    m[@"other"] = @2;
    CHECK(m.count == 2);
    [m setDictionary:m];
    CHECK(m.count == 2);
    [m setDictionary:d];
    SAME(m, d);
    RAISES(NSInvalidArgumentException, [NSMutableDictionary dictionaryWithSharedKeySet:@"no"]);
}

static void sets(void) {
    NSSet *s = [[NSSet alloc] initWithObjects:@1, @2, @3, nil];
    CHECK(s.count == 3);
    SAME([s objectsPassingTest:^BOOL(id o, BOOL *stop) { return [o intValue] != 2; }], ([NSSet setWithObjects:@1, @3, nil]));
    SAME([NSSet setWithSet:s], s);
    NSMutableSet *m = [NSMutableSet setWithObject:@9];
    [m setSet:s];
    SAME(m, s);
    [m setSet:m];
    SAME(m, s);
    CHECK(s.objectEnumerator.allObjects.count == 3);

    NSCountedSet *c = [[NSCountedSet alloc] initWithArray:@[ @"a", @"b", @"a", @"a" ]];
    CHECK(c.count == 2 && [c countForObject:@"a"] == 3 && [c countForObject:@"b"] == 1 && [c countForObject:@"z"] == 0);
    [c removeObject:@"a"];
    CHECK([c countForObject:@"a"] == 2 && [c containsObject:@"a"]);
    [c removeObject:@"b"];
    CHECK(![c containsObject:@"b"] && c.count == 1);
    [c removeObject:@"b"];
    NSMutableString *key = [NSMutableString stringWithString:@"kept"];
    [c addObject:key];
    [c addObject:@"kept"];
    CHECK([c member:@"kept"] == key);
    NSUInteger seen = 0;
    for (id o in c) seen += [c countForObject:o];
    CHECK(seen == 4);
    NSCountedSet *copy = [c copy], *more = [[NSCountedSet alloc] initWithSet:c];
    CHECK([copy countForObject:@"a"] == 2 && copy.count == 2);
    [more unionSet:c];
    CHECK([more countForObject:@"a"] == 4 && [c countForObject:@"a"] == 2);
    [more minusSet:c];
    CHECK([more countForObject:@"a"] == 2);
    [more intersectSet:[NSSet setWithObject:@"a"]];
    CHECK(more.count == 1 && [more countForObject:@"a"] == 2);
    RAISES(NSInvalidArgumentException, [c addObject:(id _Nonnull)nil]);
    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:c requiringSecureCoding:NO error:NULL];
    NSCountedSet *back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSCountedSet class] fromData:archive error:NULL];
    CHECK([back isKindOfClass:[NSCountedSet class]] && [back countForObject:@"a"] == 2 && [back countForObject:@"kept"] == 2);

    NSMutableOrderedSet *o = [NSMutableOrderedSet orderedSetWithArray:@[ @5, @4, @3, @2, @1 ]];
    [o sortRange:NSMakeRange(1, 3) options:0 usingComparator:^NSComparisonResult(id x, id y) { return [x compare:y]; }];
    SAME(o.array, (@[ @5, @2, @3, @4, @1 ]));
    CHECK([o indexOfObjectWithOptions:NSEnumerationReverse passingTest:^BOOL(id x, NSUInteger i, BOOL *stop) { return [x intValue] > 2; }] == 3);
    id new[] = {@7, @5};
    [o replaceObjectsInRange:NSMakeRange(1, 2) withObjects:new count:2];
    SAME(o.array, (@[ @5, @7, @4, @1 ]));
    SAME([NSOrderedSet orderedSetWithOrderedSet:o range:NSMakeRange(1, 2) copyItems:NO].array, (@[ @7, @4 ]));

    NSIndexSet *i = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 10)];
    BOOL (^odd)(NSUInteger, BOOL *) = ^BOOL(NSUInteger n, BOOL *stop) { return n % 2; };
    CHECK([i indexWithOptions:NSEnumerationReverse passingTest:odd] == 9 && [i indexInRange:NSMakeRange(4, 3) options:0 passingTest:odd] == 5);
    CHECK([i indexesInRange:NSMakeRange(0, 5) options:0 passingTest:odd].count == 2);
}

static NSArray *letters(const char *s) {
    NSMutableArray *a = [NSMutableArray array];
    for (; *s; s++) [a addObject:[NSString stringWithFormat:@"%c", *s]];
    return a;
}
static void differences(void) {
    NSArray *from = letters("abcabba"), *to = letters("cbabac");
    NSOrderedCollectionDifference<NSString *> *d = [to differenceFromArray:from];
    CHECK(d.removals.count + d.insertions.count == 5); /* the shortest there is */
    SAME([from arrayByApplyingDifference:d], to);
    SAME([to arrayByApplyingDifference:d.inverseDifference], from);
    const char *pairs[][2] = {{"", ""}, {"", "abc"}, {"abc", ""}, {"abc", "abc"}, {"abc", "xabc"}, {"abc", "abcx"}, {"abcdef", "fedcba"}, {"aaaa", "aa"}, {"xay", "bab"}};
    for (size_t i = 0; i < sizeof pairs / sizeof *pairs; i++) {
        NSArray *a = letters(pairs[i][0]), *b = letters(pairs[i][1]);
        SAME([a arrayByApplyingDifference:[b differenceFromArray:a]], b);
    }
    CHECK(![from differenceFromArray:from].hasChanges);

    NSOrderedCollectionDifference<NSString *> *moved = [letters("bca") differenceFromArray:letters("abc") withOptions:NSOrderedCollectionDifferenceCalculationInferMoves];
    CHECK(moved.removals.count == 1 && moved.removals.firstObject.index == 0 && moved.removals.firstObject.associatedIndex == 2);
    CHECK(moved.insertions.count == 1 && moved.insertions.firstObject.index == 2 && moved.insertions.firstObject.associatedIndex == 0);
    NSOrderedCollectionDifference<NSString *> *bare = [letters("ax") differenceFromArray:letters("ab") withOptions:NSOrderedCollectionDifferenceCalculationOmitInsertedObjects];
    CHECK(!bare.insertions.firstObject.object && [bare.removals.firstObject.object isEqual:@"b"]);
    CHECK(![letters("ab") arrayByApplyingDifference:bare]);
    /* The order of changes is the one they can be made in. */
    NSMutableArray *order = [NSMutableArray array];
    for (NSOrderedCollectionChange *c in [letters("xy") differenceFromArray:letters("ab")])
        [order addObject:[NSString stringWithFormat:@"%s%lu", c.changeType == NSCollectionChangeRemove ? "-" : "+", (unsigned long)c.index]];
    SAME(order, (@[ @"-1", @"-0", @"+0", @"+1" ]));
    CHECK(![@[] arrayByApplyingDifference:d]);
    NSMutableArray *m = [from mutableCopy];
    [m applyDifference:d];
    SAME(m, to);
    RAISES(NSInvalidArgumentException, [m applyDifference:[letters("abcdefghij") differenceFromArray:letters("abcdefghijklmnop")]]);
    NSOrderedCollectionChange *one = [NSOrderedCollectionChange changeWithObject:@1 type:NSCollectionChangeInsert index:0];
    RAISES(NSInvalidArgumentException, [[NSOrderedCollectionDifference alloc] initWithChanges:@[ one, one ]]);
    NSOrderedSet *s = [NSOrderedSet orderedSetWithArray:letters("abc")], *t = [NSOrderedSet orderedSetWithArray:letters("cxa")];
    SAME([s orderedSetByApplyingDifference:[t differenceFromOrderedSet:s]], t);
}

static int freed;
static void count_free(const void *p, NSUInteger (*size)(const void *)) { freed++; free((void *)p); }
static NSUInteger first_letter(const void *p, NSUInteger (*size)(const void *)) { return *(const unsigned char *)p; }
static BOOL same_letter(const void *a, const void *b, NSUInteger (*size)(const void *)) { return *(const char *)a == *(const char *)b; }

static void tables(void) {
    /* integers, zero among them, are kept as they are */
    NSMapTable *t = NSCreateMapTable(NSIntegerMapKeyCallBacks, NSObjectMapValueCallBacks, 0);
    NSMapInsert(t, (void *)0, (__bridge void *)@"zero");
    NSMapInsert(t, (void *)7, (__bridge void *)@"seven");
    CHECK(NSCountMapTable(t) == 2 && [(__bridge id)NSMapGet(t, (void *)0) isEqual:@"zero"] && !NSMapGet(t, (void *)8));
    CHECK(!NSMapInsertIfAbsent(t, (void *)8, (__bridge void *)@"eight") && NSMapInsertIfAbsent(t, (void *)8, NULL) == (void *)8);
    RAISES(NSInvalidArgumentException, NSMapInsertKnownAbsent(t, (void *)7, NULL));
    RAISES(NSInvalidArgumentException, NSMapInsert(t, NSNotAnIntegerMapKey, NULL));
    NSUInteger sum = 0, pairs = 0;
    void *key, *value;
    NSMapEnumerator e = NSEnumerateMapTable(t);
    while (NSNextMapEnumeratorPair(&e, &key, &value)) sum += (NSUInteger)key, pairs++;
    CHECK(sum == 15 && pairs == 3);
    NSMapRemove(t, (void *)7);
    CHECK(!NSMapMember(t, (void *)7, NULL, NULL) && NSMapMember(t, (void *)8, &key, &value) && key == (void *)8);
    NSMapTable *copy = NSCopyMapTableWithZone(t, NULL);
    CHECK(NSCompareMapTables(t, copy));
    NSMapInsert(copy, (void *)8, (__bridge void *)@"other");
    CHECK(!NSCompareMapTables(t, copy));
    NSFreeMapTable(copy);
    SAME([NSSet setWithArray:NSAllMapTableValues(t)], ([NSSet setWithObjects:@"zero", @"eight", nil]));
    NSResetMapTable(t);
    CHECK(NSCountMapTable(t) == 0);
    NSFreeMapTable(t);

    /* a table that frees what it is given */
    NSHashTable *h = NSCreateHashTable(NSOwnedPointerHashCallBacks, 0);
    NSHashInsert(h, strdup("x"));
    CHECK(NSCountHashTable(h) == 1);
    NSFreeHashTable(h);

    /* C strings by what they say, copied in */
    NSPointerFunctionsOptions text = NSPointerFunctionsMallocMemory | NSPointerFunctionsCStringPersonality | NSPointerFunctionsCopyIn;
    char name[] = "name";
    NSMapTable *names = [NSMapTable mapTableWithKeyOptions:text valueOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsIntegerPersonality];
    NSMapInsert(names, name, (void *)5);
    strcpy(name, "gone");
    CHECK(NSMapGet(names, "name") == (void *)5 && !NSMapGet(names, "gone"));

    NSPointerFunctions *f = [NSPointerFunctions pointerFunctionsWithOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality];
    f.hashFunction = first_letter, f.isEqualFunction = same_letter, f.relinquishFunction = count_free;
    @autoreleasepool {
        NSHashTable *own = [[NSHashTable alloc] initWithPointerFunctions:f capacity:0];
        NSHashInsertIfAbsent(own, strdup("apple"));
        CHECK(!strcmp(NSHashGet(own, "avocado"), "apple") && !NSHashGet(own, "banana"));
        NSHashInsertIfAbsent(own, strdup("banana"));
        NSHashRemove(own, "berry");
        CHECK(freed == 1 && own.count == 1);
    }
    CHECK(freed == 2);

    NSHashTable *raw = [NSHashTable hashTableWithOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsIntegerPersonality];
    NSHashInsert(raw, (void *)3);
    CHECK(raw.count == 1 && NSHashGet(raw, (void *)3) == (void *)3);

    NSMapTable *weak = [NSMapTable strongToWeakObjectsMapTable];
    @autoreleasepool {
        id o = [NSObject new];
        [weak setObject:o forKey:@"k"];
        CHECK([weak objectForKey:@"k"] == o);
    }
    CHECK(![weak objectForKey:@"k"] && weak.count == 0);

    NSPointerArray *p = [NSPointerArray strongObjectsPointerArray];
    [p addPointer:NULL];
    [p addPointer:(__bridge void *)@"x"];
    CHECK(p.count == 2 && p.allObjects.count == 1);
    [p compact];
    CHECK(p.count == 1);
}

int main(void) {
    @autoreleasepool {
        printed();
        arrays();
        dictionaries();
        sets();
        differences();
        tables();
    }
    if (!failures) puts("collections ok");
    return failures != 0;
}
