/* Objective-C exceptions: @throw, @catch by class, @finally, rethrow,
 * @synchronized, and the exceptions Foundation itself raises. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface OtherException : NSException
@end
@implementation OtherException
@end
@interface Lock : NSObject
@end
@implementation Lock
@end

static int finals;
static int classify(id thrown) {
    @try {
        @try {
            @throw thrown;
        } @finally {
            finals++;
        }
    } @catch (OtherException *e) {
        return 1;
    } @catch (NSException *e) {
        return 2;
    } @catch (id e) {
        return 3;
    }
    return 0;
}

int main(void) {
    @autoreleasepool {
        CHECK(classify([OtherException exceptionWithName:@"a" reason:@"b" userInfo:nil]) == 1);
        CHECK(classify([NSException exceptionWithName:@"a" reason:@"b" userInfo:nil]) == 2);
        CHECK(classify(@"string") == 3);
        CHECK(finals == 3);

        NSString *name = nil;
        @try {
            (void)[@[ @1 ] objectAtIndex:5];
        } @catch (NSException *e) {
            name = e.name;
        }
        CHECK([name isEqualToString:NSRangeException]);

        @try {
            [NSException raise:@"Custom" format:@"%d %@", 7, @"x"];
        } @catch (NSException *e) {
            CHECK([e.name isEqualToString:@"Custom"] && [e.reason isEqualToString:@"7 x"]);
        }

        int depth = 0;
        @try {
            @try {
                [NSException raise:@"Inner" format:@"i"];
            } @catch (NSException *e) {
                depth++;
                @throw;
            }
        } @catch (NSException *e) {
            CHECK([e.name isEqualToString:@"Inner"]);
            depth++;
        }
        CHECK(depth == 2);

        /* the lock is released on the way out, so another thread gets it */
        Lock *lock = [Lock new];
        @try {
            @synchronized(lock) {
                [NSException raise:@"Locked" format:@"l"];
            }
        } @catch (NSException *e) {
        }
        __block BOOL entered = NO;
        NSThread *t = [[NSThread alloc] initWithBlock:^{ @synchronized(lock) { entered = YES; } }];
        [t start];
        for (int i = 0; i < 200 && !entered; i++) [NSThread sleepForTimeInterval:0.01];
        CHECK(entered);

        /* through an invocation, and for a message no one understands */
        NSMutableArray *list = [NSMutableArray array];
        NSInvocation *add = [NSInvocation invocationWithMethodSignature:[list methodSignatureForSelector:@selector(performSelector:)]];
        SEL unknown = NSSelectorFromString(@"noSuchMessage");
        add.selector = @selector(performSelector:);
        [add setArgument:&unknown atIndex:2];
        NSString *reason = nil;
        @try {
            [add invokeWithTarget:list];
            CHECK(0);
        } @catch (NSException *e) {
            CHECK([e.name isEqualToString:NSInvalidArgumentException]);
            reason = e.reason;
        }
        CHECK([reason hasPrefix:@"-["] && [reason rangeOfString:@"noSuchMessage]: unrecognized selector sent to instance"].length);

        /* through a block called by library code */
        @try {
            [@[ @1, @2 ] enumerateObjectsUsingBlock:^(id o, NSUInteger i, BOOL *stop) {
                [NSException raise:@"Block" format:@"b"];
            }];
            CHECK(0);
        } @catch (NSException *e) {
            CHECK([e.name isEqualToString:@"Block"]);
        }
    }
    printf("exceptions ok\n");
    return 0;
}
