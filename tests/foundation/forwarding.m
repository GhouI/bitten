#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %d: %s\n", __LINE__, #__VA_ARGS__); exit(1); } } while (0)

typedef struct { long i; double d; } Mixed;
typedef struct { double a,b,c,d; } Big;
@interface Destination : NSObject
- (long)sum:(long)a :(long)b :(long)c :(long)d :(long)e :(long)f;
- (double)scale:(float)n by:(double)x;
- (double)fp:(double)a :(double)b :(double)c :(double)d :(double)e :(double)f :(double)g :(double)h :(float)i;
- (Mixed)mixed:(Mixed)m;
- (Big)big:(Big)b plus:(double)d;
- (NSString *)text:(NSString *)value;
@end

@implementation Destination
- (long)sum:(long)a :(long)b :(long)c :(long)d :(long)e :(long)f { return a+2*b+3*c+4*d+5*e+6*f; }
- (double)scale:(float)n by:(double)x { return n*x; }
- (double)fp:(double)a :(double)b :(double)c :(double)d :(double)e :(double)f :(double)g :(double)h :(float)i { return a+b+c+d+e+f+g+h+2*i; }
- (Mixed)mixed:(Mixed)m { return (Mixed){ m.i + 1, m.d * 2 }; }
- (Big)big:(Big)b plus:(double)d { return (Big){ b.a + d, b.b + d, b.c + d, b.d + d }; }
- (NSString *)text:(NSString *)value { return value; }
@end

@interface Relay : NSObject
@property (strong) Destination *destination;
@end
@implementation Relay
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [super methodSignatureForSelector:sel] ?: [self.destination methodSignatureForSelector:sel];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    CHECK(inv.target == self);
    if (inv.selector == @selector(sum::::::)) {
        long extra = 10;
        [inv setArgument:&extra atIndex:7];
    }
    [inv invokeWithTarget:self.destination];
}
@end

int main(void) {
    @autoreleasepool {
        Relay *relay = [Relay new];
        relay.destination = [Destination new];
        Destination *target = (Destination *)(id)relay;
        CHECK([target sum:1 :2 :3 :4 :5 :6] == 115);
        CHECK([target scale:2.5f by:4.4] == 11.0);
        CHECK([target fp:1 :2 :3 :4 :5 :6 :7 :8 :9.5f] == 55.0);
        Mixed m = [target mixed:(Mixed){5, 2.25}];
        CHECK(m.i == 6 && m.d == 4.5);
        Big b = [target big:(Big){1,2,3,4} plus:10];
        CHECK(b.a == 11 && b.b == 12 && b.c == 13 && b.d == 14);
        CHECK([[target text:@"forwarded"] isEqualToString:@"forwarded"]);
        puts("objc invocation forwarding ok");
    }
    return 0;
}
