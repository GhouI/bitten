#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

extern CFRunLoopSourceRef IOPSCreateLimitedPowerNotification(void (*callback)(void *), void *context);
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)

static BOOL write_state(NSString *path, const char *state) {
    FILE *f = fopen(path.UTF8String, "w");
    if (!f) return NO;
    fputs(state, f);
    return fclose(f) == 0;
}
static void increment(void *p) { ++*(int *)p; }
static void tick(void) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.8]];
}
int main(void) {
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
        NSString *mains = [root stringByAppendingPathComponent:@"AC"];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:mains withIntermediateDirectories:YES attributes:nil error:NULL]);
        CHECK(setenv("BITTEN_POWER_SUPPLY_PATH", root.UTF8String, 1) == 0);
        NSString *online = [mains stringByAppendingPathComponent:@"online"];
        CHECK(write_state([mains stringByAppendingPathComponent:@"type"], "Mains\n"));
        CHECK(write_state(online, "1\n"));
        int changes = 0;
        CHECK(!IOPSCreateLimitedPowerNotification(NULL, NULL));
        CFRunLoopSourceRef s = IOPSCreateLimitedPowerNotification(increment, &changes);
        CHECK(s);
        CFRunLoopAddSource(CFRunLoopGetMain(), s, kCFRunLoopDefaultMode);
        tick(); CHECK(changes == 0);
        CHECK(write_state(online, "0\n"));
        tick(); CHECK(changes == 1);
        tick(); CHECK(changes == 1);
        CFRunLoopSourceInvalidate(s);
        CHECK(write_state(online, "1\n"));
        tick(); CHECK(changes == 1);
        CFRelease(s);
        [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    }
    return 0;
}
