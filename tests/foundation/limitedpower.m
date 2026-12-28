/* IOKit power-source run loop notifications and CFRunLoopSource lifecycle. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

extern CFRunLoopSourceRef IOPSCreateLimitedPowerNotification(void (*callback)(void *), void *context);
extern CFRunLoopSourceRef IOPSNotificationCreateRunLoopSource(void (*callback)(void *), void *context);

#define CHECK(x) do { if (!(x)) { printf("FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

static BOOL write_state(NSString *path, const char *state) {
    FILE *f = fopen(path.UTF8String, "w");
    if (!f) return NO;
    fputs(state, f);
    return fclose(f) == 0;
}

static void increment(void *p) { ++*(int *)p; }

static void tick(void) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.45]];
}

struct lifecycle_state {
    int scheduled;
    int canceled;
    int released;
    int performed;
};

static void on_schedule(void *info, CFRunLoopRef rl, CFRunLoopMode mode) {
    (void)rl; (void)mode;
    ((struct lifecycle_state *)info)->scheduled++;
}
static void on_cancel(void *info, CFRunLoopRef rl, CFRunLoopMode mode) {
    (void)rl; (void)mode;
    ((struct lifecycle_state *)info)->canceled++;
}
static void on_release(const void *info) {
    ((struct lifecycle_state *)info)->released++;
}
static void on_perform(void *info) {
    ((struct lifecycle_state *)info)->performed++;
}

int main(void) {
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
        NSString *mains = [root stringByAppendingPathComponent:@"AC"];
        NSString *bat = [root stringByAppendingPathComponent:@"BAT0"];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:mains withIntermediateDirectories:YES attributes:nil error:NULL]);
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:bat withIntermediateDirectories:YES attributes:nil error:NULL]);
        CHECK(setenv("BITTEN_POWER_SUPPLY_PATH", root.UTF8String, 1) == 0);

        NSString *online = [mains stringByAppendingPathComponent:@"online"];
        NSString *capacity = [bat stringByAppendingPathComponent:@"capacity"];
        CHECK(write_state([mains stringByAppendingPathComponent:@"type"], "Mains\n"));
        CHECK(write_state(online, "1\n"));
        CHECK(write_state([bat stringByAppendingPathComponent:@"type"], "Battery\n"));
        CHECK(write_state([bat stringByAppendingPathComponent:@"status"], "Charging\n"));
        CHECK(write_state(capacity, "80\n"));

        /* NULL callback guards */
        CHECK(!IOPSCreateLimitedPowerNotification(NULL, NULL));
        CHECK(!IOPSNotificationCreateRunLoopSource(NULL, NULL));

        /* Limited power notifications track AC availability transitions */
        int limited_changes = 0;
        CFRunLoopSourceRef limited = IOPSCreateLimitedPowerNotification(increment, &limited_changes);
        CHECK(limited && CFRunLoopSourceIsValid(limited));
        CFRunLoopAddSource(CFRunLoopGetMain(), limited, kCFRunLoopDefaultMode);
        tick();
        CHECK(limited_changes == 0);

        /* Power-source notifications also fire on battery telemetry changes */
        int ps_changes = 0;
        CFRunLoopSourceRef ps = IOPSNotificationCreateRunLoopSource(increment, &ps_changes);
        CHECK(ps && CFRunLoopSourceIsValid(ps));
        CFRunLoopAddSource(CFRunLoopGetMain(), ps, kCFRunLoopCommonModes);

        CHECK(write_state(capacity, "79\n"));
        tick();
        CHECK(ps_changes == 1);
        CHECK(limited_changes == 0); /* AC unchanged */

        /* Dropping AC fires both notifications once and not again during steady state */
        CHECK(write_state(online, "0\n"));
        tick();
        CHECK(limited_changes == 1);
        CHECK(ps_changes == 2);
        tick();
        CHECK(limited_changes == 1);
        CHECK(ps_changes == 2);

        /* Removing a source suspends notifications; re-adding resumes them */
        CFRunLoopRemoveSource(CFRunLoopGetMain(), ps, kCFRunLoopCommonModes);
        CHECK(write_state(capacity, "78\n"));
        tick();
        CHECK(ps_changes == 2);
        CFRunLoopAddSource(CFRunLoopGetMain(), ps, kCFRunLoopCommonModes);
        CHECK(write_state(capacity, "77\n"));
        tick();
        CHECK(ps_changes == 3);

        /* Invalidation stops future notifications and is idempotent */
        CFRunLoopSourceInvalidate(limited);
        CFRunLoopSourceInvalidate(limited);
        CHECK(!CFRunLoopSourceIsValid(limited));
        CFRunLoopSourceInvalidate(ps);
        CHECK(!CFRunLoopSourceIsValid(ps));
        CHECK(write_state(online, "1\n"));
        tick();
        CHECK(limited_changes == 1);
        CHECK(ps_changes == 3);

        CFRelease(limited);
        CFRelease(ps);

        /* Custom CFRunLoopSource context lifecycle (schedule/cancel/release) */
        struct lifecycle_state st = {0};
        CFRunLoopSourceContext ctx = {
            .info = &st,
            .release = on_release,
            .schedule = on_schedule,
            .cancel = on_cancel,
            .perform = on_perform,
        };
        CFRunLoopSourceRef custom = CFRunLoopSourceCreate(NULL, 0, &ctx);
        CHECK(custom && CFRunLoopSourceIsValid(custom));
        CFRunLoopAddSource(CFRunLoopGetMain(), custom, kCFRunLoopDefaultMode);
        CFRunLoopAddSource(CFRunLoopGetMain(), custom, kCFRunLoopDefaultMode); /* duplicate add */
        CHECK(st.scheduled == 1);
        CFRunLoopSourceSignal(custom);
        tick();
        CHECK(st.performed == 1);
        CFRunLoopSourceInvalidate(custom);
        CHECK(st.canceled == 1 && st.released == 1);
        CFRelease(custom);
        CHECK(st.released == 1); /* no double release in dealloc */

        [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    }
    puts("limitedpower ok");
    return 0;
}
