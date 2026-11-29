// Foundation: NSHashTable and NSMapTable with each kind of key and value
// (strong, weak, copied; by -isEqual:, by identity, as raw pointers), how
// weak entries go when their object does, and many entries at once.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        // strong keys compared by -isEqual:
        NSMapTable *m = [NSMapTable strongToStrongObjectsMapTable];
        [m setObject:@"one" forKey:@"a"];
        [m setObject:@"two" forKey:[NSString stringWithFormat:@"%s", "b"]];
        CHECK([[m objectForKey:@"b"] isEqual:@"two"]);
        [m setObject:@"uno" forKey:@"a"];
        CHECK(m.count == 2 && [[m objectForKey:@"a"] isEqual:@"uno"]);
        [m removeObjectForKey:@"a"];
        CHECK(m.count == 1 && ![m objectForKey:@"a"]);
        CHECK([m.dictionaryRepresentation isEqual:@{@"b" : @"two"}]);

        // identity: equal but different objects are different keys
        NSMapTable *ids = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality
                                                valueOptions:NSPointerFunctionsStrongMemory];
        NSMutableString *k1 = [NSMutableString stringWithString:@"same"], *k2 = [NSMutableString stringWithString:@"same"];
        [ids setObject:@1 forKey:k1];
        [ids setObject:@2 forKey:k2];
        CHECK(ids.count == 2 && [[ids objectForKey:k1] isEqual:@1] && [[ids objectForKey:k2] isEqual:@2]);

        // raw pointers: never messaged (these are not objects)
        NSMapTable *raw = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality
                                                valueOptions:NSPointerFunctionsStrongMemory];
        void *p1 = (void *)0x1000, *p2 = (void *)0x2000;
        [raw setObject:@"p1" forKey:(__bridge id)p1];
        [raw setObject:@"p2" forKey:(__bridge id)p2];
        CHECK([[raw objectForKey:(__bridge id)p2] isEqual:@"p2"]);
        [raw removeObjectForKey:(__bridge id)p1];
        CHECK(raw.count == 1 && ![raw objectForKey:(__bridge id)p1]);

        // weak keys and values go with their objects
        NSMapTable *weakKeys = [NSMapTable weakToStrongObjectsMapTable];
        NSMapTable *weakValues = [NSMapTable strongToWeakObjectsMapTable];
        NSHashTable *weakSet = [NSHashTable weakObjectsHashTable];
        id keep = [NSObject new];
        @autoreleasepool {
            id gone = [NSObject new];
            [weakKeys setObject:@"gone" forKey:gone];
            [weakKeys setObject:@"kept" forKey:keep];
            [weakValues setObject:gone forKey:@"gone"];
            [weakValues setObject:keep forKey:@"kept"];
            [weakSet addObject:gone];
            [weakSet addObject:keep];
            CHECK(weakKeys.count == 2 && weakValues.count == 2 && weakSet.count == 2);
        }
        CHECK(weakKeys.count == 1 && [[weakKeys objectForKey:keep] isEqual:@"kept"]);
        CHECK(weakValues.count == 1 && ![weakValues objectForKey:@"gone"] && [weakValues objectForKey:@"kept"] == keep);
        CHECK(weakSet.count == 1 && [weakSet containsObject:keep]);

        // copied keys
        NSMapTable *copies = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsCopyIn valueOptions:NSPointerFunctionsStrongMemory];
        NSMutableString *mk = [NSMutableString stringWithString:@"key"];
        [copies setObject:@1 forKey:mk];
        [mk appendString:@"!"];
        CHECK([[copies objectForKey:@"key"] isEqual:@1] && ![copies objectForKey:@"key!"]);

        // a hash table by -isEqual:, members kept once
        NSHashTable *set = [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory];
        [set addObject:@"x"];
        [set addObject:[NSString stringWithFormat:@"%s", "x"]];
        [set addObject:@"y"];
        CHECK(set.count == 2 && [set member:@"y"] && ![set member:@"z"]);
        [set removeObject:@"x"];
        CHECK(set.count == 1 && [set.allObjects isEqual:@[ @"y" ]]);

        // many entries: lookups find each, enumeration sees each once
        NSMapTable *big = [NSMapTable strongToStrongObjectsMapTable];
        for (int i = 0; i < 5000; i++) [big setObject:@(i * 2) forKey:@(i)];
        CHECK(big.count == 5000);
        for (int i = 0; i < 5000; i += 7) CHECK([[big objectForKey:@(i)] intValue] == i * 2);
        for (int i = 0; i < 5000; i += 2) [big removeObjectForKey:@(i)];
        CHECK(big.count == 2500 && ![big objectForKey:@(10)] && [[big objectForKey:@(11)] intValue] == 22);
        NSUInteger seen = 0;
        for (id key in big) { CHECK([key intValue] % 2 == 1); seen++; }
        CHECK(seen == 2500);
        NSMapTable *dup = [big copy];
        CHECK(dup.count == 2500 && [[dup objectForKey:@(4999)] intValue] == 9998);
    }
    puts("foundation tables ok");
    return 0;
}
