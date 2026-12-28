/* -performSelector:target:argument:order:modes: sends in order, and what is
 * cancelled is not sent. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSRunLoop (Messages)
- (void)performSelector:(SEL)selector target:(id)target argument:(id)argument order:(NSUInteger)order modes:(NSArray *)modes;
- (void)cancelPerformSelector:(SEL)selector target:(id)target argument:(id)argument;
- (void)cancelPerformSelectorsWithTarget:(id)target;
@end

int main(void) {
    @autoreleasepool {
        NSRunLoop *loop = [NSRunLoop currentRunLoop];
        NSArray *modes = @[NSDefaultRunLoopMode];
        NSMutableArray *got = [NSMutableArray array], *other = [NSMutableArray array];
        [loop performSelector:@selector(addObject:) target:got argument:@"late" order:9 modes:modes];
        [loop performSelector:@selector(addObject:) target:got argument:@"never" order:1 modes:modes];
        [loop performSelector:@selector(addObject:) target:got argument:@"first" order:1 modes:modes];
        [loop performSelector:@selector(addObject:) target:got argument:@"second" order:1 modes:modes];
        [loop performSelector:@selector(addObject:) target:other argument:@"x" order:0 modes:modes];
        [loop performSelector:@selector(addObject:) target:other argument:@"y" order:0 modes:modes];
        [loop cancelPerformSelector:@selector(addObject:) target:got argument:@"never"];
        [loop cancelPerformSelector:@selector(removeObject:) target:got argument:@"first"]; /* another message */
        [loop cancelPerformSelectorsWithTarget:other];
        CHECK(!got.count);
        [loop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK([got isEqual:(@[@"first", @"second", @"late"])] && !other.count);
    }
    puts("runloop_messages ok");
    return 0;
}
