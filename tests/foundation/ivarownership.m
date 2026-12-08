#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)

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
}
@end
@implementation IvarChild
@end

int main(void) {
    @autoreleasepool {
        IvarChild *child = [IvarChild new];
        Ivar strong = class_getInstanceVariable([IvarChild class], "_held");
        Ivar weak = class_getInstanceVariable([IvarChild class], "_observed");
        Ivar unowned = class_getInstanceVariable([IvarChild class], "_unowned");
        CHECK(strong && weak && unowned);
        __weak NSObject *seen = nil;
        @autoreleasepool {
            NSObject *live = [NSObject new];
            seen = live;
            object_setIvar(child, strong, live);
            object_setIvar(child, weak, live);
            object_setIvar(child, unowned, live);
            CHECK(object_getIvar(child, strong) == live);
            CHECK(object_getIvar(child, weak) == live);
        }
        CHECK(seen != nil);
        object_setIvar(child, strong, nil);
        CHECK(seen == nil && object_getIvar(child, weak) == nil);
        object_setIvar(child, unowned, nil);
    }
    return 0;
}
