#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Calculator : NSObject
- (double)calculate:(double)value factor:(long)factor;
@end
@implementation Calculator
- (double)calculate:(double)value factor:(long)factor { return value * factor; }
@end

@interface ChangingProxy : NSProxy
@property (strong) Calculator *destination;
- (id)initWithDestination:(Calculator *)destination;
@end
@implementation ChangingProxy
- (id)initWithDestination:(Calculator *)destination {
    _destination = destination;
    return self;
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    return [self.destination methodSignatureForSelector:selector];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    long factor = 0;
    [inv getArgument:&factor atIndex:3];
    factor += 2;
    [inv setArgument:&factor atIndex:3];
    [inv invokeWithTarget:self.destination];
}
@end

int main(void) {
    @autoreleasepool {
        ChangingProxy *p = [[ChangingProxy alloc] initWithDestination:[Calculator new]];
        CHECK(class_getSuperclass([NSProxy class]) == Nil);
        CHECK([p isProxy] && [p class] == [ChangingProxy class]);
        CHECK([(Calculator *)(id)p calculate:1.5 factor:2] == 6.0);
        puts("NSProxy root and invocation forwarding ok");
    }
    return 0;
}
