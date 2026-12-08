#import <Foundation/Foundation.h>
#include <stdio.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        NSString *equal = [NSMutableString stringWithString:@"drop"];
        NSMutableArray *a = [@[ @"one", @"drop", @"two", equal, @"drop" ] mutableCopy];
        [a removeObjectsInArray:@[ @"missing", equal, @"drop" ]];
        CHECK(a.count == 2 && [a[0] isEqual:@"one"] && [a[1] isEqual:@"two"]);
        [a removeObjectsInArray:@[]];
        CHECK(a.count == 2);
        [a removeObjectsInArray:a];
        CHECK(a.count == 0);
    }
    return 0;
}
