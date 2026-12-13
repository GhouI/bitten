// Full Objective-C message forwarding pipeline and SysV x86-64 ABI coverage:
// resolveInstanceMethod -> forwardingTargetForSelector -> methodSignatureForSelector
// + NSInvocation + forwardInvocation -> doesNotRecognizeSelector, plus stack args,
// SSE/mixed/nested/stret/fpret types, super sends, _objc_msgForward, and ARC.
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

typedef struct { long i; double d; } MixedID;
typedef struct { double d; long i; } MixedDI;
typedef struct { float x, y; } Float2;
typedef struct { float a, b, c, d; } Float4;
typedef struct { NSPoint pt; } WrappedPoint;
typedef struct { float a; struct { float b; int c; } inner; } NestedMixed;
typedef struct { double a, b, c, d; } Big;

@interface Destination : NSObject
- (long)sum:(long)a :(long)b :(long)c :(long)d :(long)e :(long)f;
- (double)scale:(float)n by:(double)x;
- (double)fp:(double)a :(double)b :(double)c :(double)d :(double)e :(double)f :(double)g :(double)h :(float)i;
- (MixedID)mixedID:(MixedID)m;
- (MixedDI)mixedDI:(MixedDI)m;
- (Float2)float2:(Float2)v;
- (Float4)float4:(Float4)v;
- (WrappedPoint)wrappedPoint:(WrappedPoint)w;
- (NestedMixed)nestedMixed:(NestedMixed)n;
- (Big)big:(Big)b plus:(double)d;
- (long double)longDouble:(long double)x plus:(long double)y;
- (int)negate:(int)x;
- (NSString *)text:(NSString *)value;
- (NSString *)formatValue:(int)n;
+ (long)classDouble:(long)x;
@end

@implementation Destination
- (long)sum:(long)a :(long)b :(long)c :(long)d :(long)e :(long)f { return a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f; }
- (double)scale:(float)n by:(double)x { return n * x; }
- (double)fp:(double)a :(double)b :(double)c :(double)d :(double)e :(double)f :(double)g :(double)h :(float)i {
    return a + b + c + d + e + f + g + h + 2 * i;
}
- (MixedID)mixedID:(MixedID)m { return (MixedID){m.i + 1, m.d * 2.0}; }
- (MixedDI)mixedDI:(MixedDI)m { return (MixedDI){m.d + 3.0, m.i - 4}; }
- (Float2)float2:(Float2)v { return (Float2){v.x + 1.0f, v.y + 2.0f}; }
- (Float4)float4:(Float4)v { return (Float4){v.a * 2.0f, v.b * 2.0f, v.c * 2.0f, v.d * 2.0f}; }
- (WrappedPoint)wrappedPoint:(WrappedPoint)w { return (WrappedPoint){NSMakePoint(w.pt.x + 10.0, w.pt.y + 20.0)}; }
- (NestedMixed)nestedMixed:(NestedMixed)n { return (NestedMixed){n.a + 1.0f, {n.inner.b + 2.0f, n.inner.c + 3}}; }
- (Big)big:(Big)b plus:(double)d { return (Big){b.a + d, b.b + d, b.c + d, b.d + d}; }
- (long double)longDouble:(long double)x plus:(long double)y { return x * 2.0L + y; }
- (int)negate:(int)x { return -x; }
- (NSString *)text:(NSString *)value { return value; }
- (NSString *)formatValue:(int)n { return [NSString stringWithFormat:@"val=%d", n]; }
+ (long)classDouble:(long)x { return x * 2; }
@end

@interface Relay : NSObject
@property (strong) Destination *destination;
@property (nonatomic) SEL lastUnrecognized;
@property (nonatomic) BOOL retainReturnInForward;
@end

@implementation Relay
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    if (sel == @selector(fallbackToSuperForward))
        return [NSMethodSignature signatureWithObjCTypes:"v16@0:8"];
    return [super methodSignatureForSelector:sel] ?: [self.destination methodSignatureForSelector:sel];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    CHECK(inv.target == self);
    if (inv.selector == @selector(fallbackToSuperForward)) {
        [super forwardInvocation:inv];
        return;
    }
    if (inv.selector == @selector(sum::::::)) {
        long extra = 10;
        [inv setArgument:&extra atIndex:7];
    }
    if (self.retainReturnInForward && inv.selector == @selector(formatValue:)) {
        int n = 0;
        [inv getArgument:&n atIndex:2];
        NSString *fresh = [[NSString alloc] initWithFormat:@"retained=%d", n];
        [inv retainArguments];
        [inv setReturnValue:&fresh];
        return;
    }
    [inv invokeWithTarget:self.destination];
}
- (void)doesNotRecognizeSelector:(SEL)sel {
    self.lastUnrecognized = sel;
}
+ (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: [Destination methodSignatureForSelector:sel];
}
+ (void)forwardInvocation:(NSInvocation *)inv {
    [inv invokeWithTarget:[Destination class]];
}
@end

@interface Relay (DynamicSelectors)
- (void)fallbackToSuperForward;
- (void)trulyMissingSelector;
- (int)replacedWithMsgForward:(int)x;
+ (long)classDouble:(long)x;
@end

/* Pipeline ordering verification: step 1 > step 2 > step 3 > step 4. */
static char g_order[32];
static int g_orderLen;
static void traceStep(char c) { if (g_orderLen < 31) g_order[g_orderLen++] = c; g_order[g_orderLen] = 0; }
static int resolvedImpl(id self, SEL _cmd) { (void)self; (void)_cmd; traceStep('R'); return 11; }

@interface PipelineTarget : NSObject
- (int)viaFastTarget;
@end
@implementation PipelineTarget
- (int)viaFastTarget { traceStep('T'); return 22; }
@end

@interface Pipeline : NSObject
@property (strong) PipelineTarget *fastTarget;
@property (nonatomic) SEL unrecognizedSel;
@end
@implementation Pipeline
+ (BOOL)resolveInstanceMethod:(SEL)sel {
    traceStep('1');
    if (sel == @selector(viaResolve)) {
        class_addMethod(self, sel, (IMP)resolvedImpl, "i16@0:8");
        return YES;
    }
    return NO;
}
- (id)forwardingTargetForSelector:(SEL)sel {
    traceStep('2');
    if (sel == @selector(viaFastTarget)) return self.fastTarget;
    return nil;
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    traceStep('3');
    if (sel == @selector(viaInvocation)) return [NSMethodSignature signatureWithObjCTypes:"i16@0:8"];
    return nil;
}
- (void)forwardInvocation:(NSInvocation *)inv {
    traceStep('F');
    int r = 33;
    [inv setReturnValue:&r];
}
- (void)doesNotRecognizeSelector:(SEL)sel {
    traceStep('4');
    self.unrecognizedSel = sel;
}
@end

@interface Pipeline (Dynamic)
- (int)viaResolve;
- (int)viaFastTarget;
- (int)viaInvocation;
- (void)viaUnrecognized;
@end

/* Super send forwarding: [super superForwarded:] misses Base and forwards on Sub. */
@interface SuperBase : NSObject
@end
@implementation SuperBase
@end

@interface SuperSub : SuperBase
@property (strong) Destination *destination;
- (int)callSuperNegate:(int)x;
@end
@implementation SuperSub
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: [self.destination methodSignatureForSelector:sel];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    [inv invokeWithTarget:self.destination];
}
- (int)callSuperNegate:(int)x {
    return ((int (*)(struct objc_super *, SEL, int))objc_msgSendSuper)(
        &(struct objc_super){self, [SuperBase class]}, @selector(negate:), x);
}
@end

/* _objc_msgForward installed directly via class_replaceMethod. */
@interface ForcedForward : NSObject
@property (nonatomic) int lastInput;
- (int)intercepted:(int)x;
@end
@implementation ForcedForward
- (int)intercepted:(int)x { return x; }
- (void)forwardInvocation:(NSInvocation *)inv {
    int x = 0;
    [inv getArgument:&x atIndex:2];
    self.lastInput = x;
    int out = x * 10;
    [inv setReturnValue:&out];
}
@end

int main(void) {
    @autoreleasepool {
        // 1. Full SysV ABI forwarding coverage.
        Relay *relay = [Relay new];
        relay.destination = [Destination new];
        Destination *target = (Destination *)(id)relay;

        CHECK([target sum:1 :2 :3 :4 :5 :6] == 115);
        CHECK([target scale:2.5f by:4.4] == 11.0);
        CHECK([target fp:1 :2 :3 :4 :5 :6 :7 :8 :9.5f] == 55.0);

        MixedID mid = [target mixedID:(MixedID){5, 2.25}];
        CHECK(mid.i == 6 && mid.d == 4.5);
        MixedDI mdi = [target mixedDI:(MixedDI){1.5, 10}];
        CHECK(mdi.d == 4.5 && mdi.i == 6);

        Float2 f2 = [target float2:(Float2){3.0f, 4.0f}];
        CHECK(f2.x == 4.0f && f2.y == 6.0f);
        Float4 f4 = [target float4:(Float4){1.0f, 2.0f, 3.0f, 4.0f}];
        CHECK(f4.a == 2.0f && f4.b == 4.0f && f4.c == 6.0f && f4.d == 8.0f);

        WrappedPoint wp = [target wrappedPoint:(WrappedPoint){NSMakePoint(3.0, 4.0)}];
        CHECK(wp.pt.x == 13.0 && wp.pt.y == 24.0);

        NestedMixed nm = [target nestedMixed:(NestedMixed){1.5f, {2.5f, 7}}];
        CHECK(nm.a == 2.5f && nm.inner.b == 4.5f && nm.inner.c == 10);

        Big b = [target big:(Big){1, 2, 3, 4} plus:10];
        CHECK(b.a == 11 && b.b == 12 && b.c == 13 && b.d == 14);

        long double ld = [target longDouble:3.25L plus:1.5L];
        CHECK(ld == 8.0L);

        CHECK([target negate:42] == -42);
        CHECK([[target text:@"forwarded"] isEqualToString:@"forwarded"]);

        // 2. Class method forwarding.
        CHECK([Relay classDouble:21] == 42);

        // 3. ARC lifetime on forwarded object returns (both regular and retainArguments).
        __weak NSString *weakStr = nil;
        @autoreleasepool {
            NSString *s = [target formatValue:7];
            weakStr = s;
            CHECK([s isEqualToString:@"val=7"]);
        }
        CHECK(weakStr == nil);

        relay.retainReturnInForward = YES;
        __weak NSString *weakRetained = nil;
        @autoreleasepool {
            NSString *s = [target formatValue:9];
            weakRetained = s;
            CHECK([s isEqualToString:@"retained=9"]);
        }
        CHECK(weakRetained == nil);
        relay.retainReturnInForward = NO;

        // 4. [super forwardInvocation:] -> doesNotRecognizeSelector: and nil signature -> doesNotRecognizeSelector:.
        relay.lastUnrecognized = NULL;
        [relay fallbackToSuperForward];
        CHECK(relay.lastUnrecognized == @selector(fallbackToSuperForward));

        relay.lastUnrecognized = NULL;
        [relay trulyMissingSelector];
        CHECK(relay.lastUnrecognized == @selector(trulyMissingSelector));

        // 5. Pipeline order: 1 (resolve) -> 2 (forwardingTarget) -> 3 (signature+forwardInvocation) -> 4 (doesNotRecognize).
        Pipeline *pipe = [Pipeline new];
        pipe.fastTarget = [PipelineTarget new];

        g_orderLen = 0;
        CHECK([pipe viaResolve] == 11);
        CHECK(strcmp(g_order, "1R") == 0);

        g_orderLen = 0;
        CHECK([pipe viaFastTarget] == 22);
        CHECK(strcmp(g_order, "12T") == 0);

        g_orderLen = 0;
        CHECK([pipe viaInvocation] == 33);
        CHECK(strcmp(g_order, "123F") == 0);

        g_orderLen = 0;
        [pipe viaUnrecognized];
        CHECK(strcmp(g_order, "1234") == 0 && pipe.unrecognizedSel == @selector(viaUnrecognized));

        // 6. Super send forwarding.
        SuperSub *sub = [SuperSub new];
        sub.destination = [Destination new];
        CHECK([sub callSuperNegate:19] == -19);

        // 7. class_getMethodImplementation returns _objc_msgForward and installing it forces forwarding.
        CHECK(class_getMethodImplementation([NSObject class], @selector(trulyMissingSelector)) == (IMP)_objc_msgForward);
        CHECK(class_getMethodImplementation_stret([NSObject class], @selector(trulyMissingSelector)) == (IMP)_objc_msgForward_stret);
        class_replaceMethod([ForcedForward class], @selector(intercepted:), (IMP)_objc_msgForward, "i20@0:8i16");
        ForcedForward *ff = [ForcedForward new];
        CHECK([ff intercepted:7] == 70 && ff.lastInput == 7);

        puts("objc invocation forwarding ok");
    }
    return 0;
}
