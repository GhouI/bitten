// NSProxy true root class contract: superclass == Nil, <NSObject> protocol
// conformance, lifetime/ARC, introspection methods, descriptions, and
// message forwarding via both forwardInvocation: and forwardingTargetForSelector:.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

typedef struct { double x, y, w, h; } Box;

@interface Calculator : NSObject
- (double)calculate:(double)value factor:(long)factor;
- (Box)boxOffset:(Box)b by:(double)delta;
- (NSString *)join:(NSString *)a with:(NSString *)b;
- (NSString *)ping;
- (NSString *)echo:(NSString *)s;
@end

@implementation Calculator
- (double)calculate:(double)value factor:(long)factor { return value * factor; }
- (Box)boxOffset:(Box)b by:(double)delta { return (Box){b.x + delta, b.y + delta, b.w, b.h}; }
- (NSString *)join:(NSString *)a with:(NSString *)b { return [NSString stringWithFormat:@"%@+%@", a, b]; }
- (NSString *)ping { return @"pong"; }
- (NSString *)echo:(NSString *)s { return s; }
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
    if (inv.selector == @selector(calculate:factor:)) {
        long factor = 0;
        [inv getArgument:&factor atIndex:3];
        factor += 2;
        [inv setArgument:&factor atIndex:3];
    }
    [inv invokeWithTarget:self.destination];
}
@end

@interface FastProxy : NSProxy {
    id _target;
}
- (id)initWithTarget:(id)target;
@end
@implementation FastProxy
- (id)initWithTarget:(id)target {
    _target = target;
    return self;
}
- (id)forwardingTargetForSelector:(SEL)selector {
    (void)selector;
    return _target;
}
@end

int main(void) {
    @autoreleasepool {
        // True root class hierarchy.
        CHECK(class_getSuperclass([NSProxy class]) == Nil);
        CHECK([NSProxy superclass] == Nil);
        CHECK(class_getSuperclass([ChangingProxy class]) == [NSProxy class]);
        CHECK([ChangingProxy superclass] == [NSProxy class]);
        CHECK([ChangingProxy isSubclassOfClass:[NSProxy class]]);
        CHECK(![ChangingProxy isSubclassOfClass:[NSObject class]]);
        CHECK([NSProxy conformsToProtocol:@protocol(NSObject)]);
        CHECK(![NSProxy isProxy]);
        CHECK([[NSProxy description] isEqualToString:@"NSProxy"]);
        CHECK([[NSProxy debugDescription] isEqualToString:@"NSProxy"]);

        __weak ChangingProxy *weakProxy = nil;
        __weak Calculator *weakCalc = nil;
        @autoreleasepool {
            Calculator *calc = [Calculator new];
            weakCalc = calc;
            ChangingProxy *p = [[ChangingProxy allocWithZone:NULL] initWithDestination:calc];
            weakProxy = p;

            // <NSObject> protocol identity, introspection, and description.
            CHECK([p isProxy]);
            CHECK(![calc isProxy]);
            CHECK([p self] == p);
            CHECK([p class] == [ChangingProxy class]);
            CHECK([p superclass] == [NSProxy class]);
            CHECK([p isKindOfClass:[NSProxy class]]);
            CHECK([p isKindOfClass:[ChangingProxy class]]);
            CHECK(![p isKindOfClass:[NSObject class]]);
            CHECK([p isMemberOfClass:[ChangingProxy class]]);
            CHECK(![p isMemberOfClass:[NSProxy class]]);
            CHECK([p conformsToProtocol:@protocol(NSObject)]);
            CHECK([p respondsToSelector:@selector(isProxy)]);
            CHECK([p respondsToSelector:@selector(forwardInvocation:)]);
            CHECK([ChangingProxy instancesRespondToSelector:@selector(isProxy)]);
            CHECK([p isEqual:p] && ![p isEqual:calc]);
            CHECK([p hash] != 0);

            NSString *desc = [p description];
            CHECK(desc && [desc containsString:@"ChangingProxy"]);
            CHECK([[p debugDescription] isEqualToString:desc]);

            // Forwarding via NSInvocation (double/long, stret, object, performSelector:*).
            Calculator *asCalc = (Calculator *)(id)p;
            CHECK([asCalc calculate:1.5 factor:2] == 6.0);
            Box b = [asCalc boxOffset:(Box){1, 2, 3, 4} by:5.0];
            CHECK(b.x == 6.0 && b.y == 7.0 && b.w == 3.0 && b.h == 4.0);
            CHECK([[p performSelector:@selector(ping)] isEqualToString:@"pong"]);
            CHECK([[p performSelector:@selector(echo:) withObject:@"hi"] isEqualToString:@"hi"]);
            CHECK([[p performSelector:@selector(join:with:) withObject:@"a" withObject:@"b"] isEqualToString:@"a+b"]);

            // Fast-path forwardingTargetForSelector: on an NSProxy subclass.
            FastProxy *fp = [[FastProxy alloc] initWithTarget:calc];
            CHECK([fp isProxy] && [fp isKindOfClass:[NSProxy class]] && ![fp isKindOfClass:[NSObject class]]);
            CHECK([(Calculator *)(id)fp calculate:2.0 factor:3] == 6.0);
            Box fb = [(Calculator *)(id)fp boxOffset:(Box){10, 20, 30, 40} by:1.0];
            CHECK(fb.x == 11.0 && fb.y == 21.0);
        }
        // ARC dealloc + .cxx_destruct released both proxy and its strong destination.
        CHECK(weakProxy == nil && weakCalc == nil);

        puts("NSProxy root and invocation forwarding ok");
    }
    return 0;
}
