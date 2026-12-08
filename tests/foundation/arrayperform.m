#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
@interface ArrayReceiver : NSObject
@property NSUInteger hits;
@property(nonatomic, strong) id argument;
- (void)mark;
- (void)apply:(id)argument;
@end
@implementation ArrayReceiver
- (void)mark { self.hits++; }
- (void)apply:(id)argument { self.argument = argument; }
@end
int main(void) {
    @autoreleasepool {
        ArrayReceiver *a = [ArrayReceiver new], *b = [ArrayReceiver new];
        NSArray *items = @[a,b,a];
        [items makeObjectsPerformSelector:@selector(mark)];
        [items makeObjectsPerformSelector:@selector(apply:) withObject:@"shared"];
        CHECK(a.hits == 2 && b.hits == 1 && [a.argument isEqual:@"shared"] && [b.argument isEqual:@"shared"]);
        [items makeObjectsPerformSelector:@selector(apply:) withObject:nil];
        CHECK(!a.argument && !b.argument);
    }
    return 0;
}
