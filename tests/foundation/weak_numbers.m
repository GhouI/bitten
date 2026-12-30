/* A number that only weak references hold stays, as on a Mac, where it is a
 * value in the pointer; other objects go. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    NSMapTable *table = [NSMapTable weakToWeakObjectsMapTable];
    NSObject *kept = [NSObject new];
    __weak NSNumber *number;
    __weak NSObject *object;
    @autoreleasepool {
        for (long i = 0; i < 20; i++) [table setObject:kept forKey:@(i * 1000)];
        NSNumber *n = [NSNumber numberWithDouble:atof("2.5")];
        NSObject *o = [NSObject new];
        number = n, object = o;
    }
    CHECK(number.doubleValue == 2.5 && !object);
    @autoreleasepool {
        CHECK(table.count == 20);
        for (long i = 0; i < 20; i++) CHECK([table objectForKey:@(i * 1000)] == kept);
        [table removeObjectForKey:@(0)];
        CHECK(table.count == 19);
    }
    puts("weak_numbers ok");
    return 0;
}
