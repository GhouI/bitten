// Objective-C ivar ownership: ARC strong/weak/unretained layouts, inherited
// ivars, unaligned subclass starts, long skip runs, non-object ivars, and
// .cxx_destruct cleanup.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(x) do { if (!(x)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); exit(1); } } while (0)

@interface IvarParent : NSObject {
    NSUInteger _padding;
    __strong id _held;
}
@end
@implementation IvarParent
@end

@interface IvarChild : IvarParent {
    __weak id _observed;
    __unsafe_unretained id _unowned;
    long _count;
}
@end
@implementation IvarChild
@end

/* Unaligned instance_start (parent ends at byte 9, child starts at byte 9). */
@interface CompactParent : NSObject {
    char _tag;
}
@end
@implementation CompactParent
@end

@interface CompactChild : CompactParent {
    char _flag;
    __strong id _strongRef;
    __weak id _weakRef;
}
@end
@implementation CompactChild
@end

/* More than 15 skipped pointer slots (exercises 0xF0 multi-byte layout runs). */
@interface WideSkip : NSObject {
    long _skip[18];
    __strong id _farStrong;
    __weak id _farWeak;
}
@end
@implementation WideSkip
@end

int main(void) {
    @autoreleasepool {
        CHECK(class_getIvarLayout([IvarParent class]) != NULL);
        CHECK(class_getWeakIvarLayout([IvarParent class]) == NULL);
        CHECK(class_getIvarLayout([IvarChild class]) == NULL);
        CHECK(class_getWeakIvarLayout([IvarChild class]) != NULL);
        CHECK(class_getIvarLayout([CompactChild class]) != NULL);
        CHECK(class_getWeakIvarLayout([CompactChild class]) != NULL);
        CHECK(class_getIvarLayout([WideSkip class]) != NULL);
        CHECK(class_getWeakIvarLayout([WideSkip class]) != NULL);

        // Inherited strong ivar + child weak/unowned/non-object ivars.
        Ivar strong = class_getInstanceVariable([IvarChild class], "_held");
        Ivar weak = class_getInstanceVariable([IvarChild class], "_observed");
        Ivar unowned = class_getInstanceVariable([IvarChild class], "_unowned");
        Ivar countIv = class_getInstanceVariable([IvarChild class], "_count");
        CHECK(strong && weak && unowned && countIv);

        __weak NSObject *seen = nil;
        __weak NSObject *seen2 = nil;
        @autoreleasepool {
            IvarChild *child = [IvarChild new];
            @autoreleasepool {
                NSObject *live = [NSObject new];
                seen = live;
                object_setIvar(child, strong, live);
                object_setIvar(child, strong, live); // self-assignment no-op
                object_setIvar(child, weak, live);
                object_setIvar(child, unowned, live);
                object_setIvar(child, countIv, (__bridge id)(void *)(uintptr_t)0x1234);
                CHECK(object_getIvar(child, strong) == live);
                CHECK(object_getIvar(child, weak) == live);
                CHECK((uintptr_t)(__bridge void *)object_getIvar(child, countIv) == 0x1234);

                void *outVal = NULL;
                CHECK(object_getInstanceVariable(child, "_observed", &outVal) == weak);
                CHECK(outVal == (__bridge void *)live);
                CHECK(object_getInstanceVariable(child, "_nonexistent", &outVal) == NULL);
                CHECK(outVal == NULL);
            }
            // live stays alive solely because _held retains it.
            // Use an inner pool so weak loads do not keep live alive across
            // the replacement check below.
            @autoreleasepool {
                CHECK(seen != nil);
                CHECK(object_getIvar(child, weak) == seen);
            }

            // Overwriting _held releases the previous object and retains the new one.
            @autoreleasepool {
                NSObject *second = [NSObject new];
                seen2 = second;
                object_setIvar(child, strong, second);
                CHECK(seen == nil);
                CHECK(object_getIvar(child, weak) == nil);
                CHECK(seen2 != nil);
                // object_setIvarWithStrongDefault still honors ARC __unsafe_unretained.
                object_setIvarWithStrongDefault(child, unowned, nil);
            }
            CHECK(seen2 != nil);
            // Leaving scope deallocates child; .cxx_destruct must release _held.
        }
        CHECK(seen2 == nil);

        // Verify .cxx_destruct unregisters weak ivar set via object_setIvar so
        // referent dying later does not touch freed owner memory.
        @autoreleasepool {
            NSObject *survivor = [NSObject new];
            @autoreleasepool {
                IvarChild *ephemeral = [IvarChild new];
                object_setIvar(ephemeral, weak, survivor);
                CHECK(object_getIvar(ephemeral, weak) == survivor);
            }
            // ephemeral is now freed; releasing survivor must not crash.
            (void)survivor;
        }

        // Unaligned subclass instance_start.
        Ivar cStrong = class_getInstanceVariable([CompactChild class], "_strongRef");
        Ivar cWeak = class_getInstanceVariable([CompactChild class], "_weakRef");
        CHECK(cStrong && cWeak);
        __weak NSObject *compactSeen = nil;
        @autoreleasepool {
            CompactChild *cc = [CompactChild new];
            @autoreleasepool {
                NSObject *obj = [NSObject new];
                compactSeen = obj;
                object_setIvar(cc, cStrong, obj);
                object_setIvar(cc, cWeak, obj);
                CHECK(object_getIvar(cc, cStrong) == obj);
                CHECK(object_getIvar(cc, cWeak) == obj);
            }
            @autoreleasepool {
                CHECK(compactSeen != nil);
            }
            object_setIvar(cc, cStrong, nil);
            CHECK(compactSeen == nil && object_getIvar(cc, cWeak) == nil);
        }

        // Large (>15 word) skip runs in ivar layout.
        Ivar farStrong = class_getInstanceVariable([WideSkip class], "_farStrong");
        Ivar farWeak = class_getInstanceVariable([WideSkip class], "_farWeak");
        CHECK(farStrong && farWeak);
        __weak NSObject *farSeen = nil;
        @autoreleasepool {
            WideSkip *ws = [WideSkip new];
            @autoreleasepool {
                NSObject *obj = [NSObject new];
                farSeen = obj;
                object_setIvar(ws, farStrong, obj);
                object_setIvar(ws, farWeak, obj);
                CHECK(object_getIvar(ws, farStrong) == obj);
                CHECK(object_getIvar(ws, farWeak) == obj);
            }
            CHECK(farSeen != nil);
        }
        CHECK(farSeen == nil);

        puts("objc ivar ownership ok");
    }
    return 0;
}
