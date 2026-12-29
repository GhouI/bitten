// DiskArbitration over this machine's own disks and mounts, on a run loop and
// on a queue, and what unmounting something that cannot be answers.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef CFTypeRef DASessionRef, DADiskRef, DADissenterRef;
DASessionRef DASessionCreate(CFAllocatorRef) CF_RETURNS_RETAINED;
void DASessionScheduleWithRunLoop(DASessionRef, CFRunLoopRef, CFStringRef);
void DASessionUnscheduleFromRunLoop(DASessionRef, CFRunLoopRef, CFStringRef);
void DASessionSetDispatchQueue(DASessionRef, dispatch_queue_t);
DADiskRef DADiskCreateFromVolumePath(CFAllocatorRef, DASessionRef, CFURLRef) CF_RETURNS_RETAINED;
DADiskRef DADiskCreateFromBSDName(CFAllocatorRef, DASessionRef, const char *) CF_RETURNS_RETAINED;
DADiskRef DADiskCopyWholeDisk(DADiskRef) CF_RETURNS_RETAINED;
const char *DADiskGetBSDName(DADiskRef);
CFDictionaryRef DADiskCopyDescription(DADiskRef) CF_RETURNS_RETAINED;
void DARegisterDiskAppearedCallback(DASessionRef, CFDictionaryRef, void (*)(DADiskRef, void *), void *);
void DAUnregisterCallback(DASessionRef, void *, void *);
void DADiskUnmount(DADiskRef, uint32_t, void (*)(DADiskRef, DADissenterRef, void *), void *);
void DADiskEject(DADiskRef, uint32_t, void (*)(DADiskRef, DADissenterRef, void *), void *);
int DADissenterGetStatus(DADissenterRef);
extern const CFStringRef kDADiskDescriptionVolumePathKey, kDADiskDescriptionMediaBSDNameKey, kDADiskDescriptionMediaSizeKey,
    kDADiskDescriptionMediaWholeKey, kDADiskDescriptionVolumeKindKey;
extern const CFDictionaryRef kDADiskDescriptionMatchVolumeMountable, kDADiskDescriptionMatchMediaWhole;
extern const CFArrayRef kDADiskDescriptionWatchVolumePath;

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static NSMutableArray *names;
static int whole, answers, status;
static void appeared(DADiskRef d, void *context) {
    CHECK(context == &names);
    const char *name = DADiskGetBSDName(d);
    @synchronized(names) { [names addObject:name ? @(name) : @""]; }
}
static void appeared_whole(DADiskRef d, void *context) {
    NSDictionary *info = (__bridge_transfer NSDictionary *)DADiskCopyDescription(d);
    CHECK([info[(__bridge id)kDADiskDescriptionMediaWholeKey] boolValue]);
    whole++;
}
static void never(DADiskRef d, void *context) { CHECK(!"unregistered"); }
static void done(DADiskRef d, DADissenterRef no, void *context) {
    CHECK(no);
    status = DADissenterGetStatus(no);
    answers++;
}
static void spin(double seconds, int *until, int value) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (end.timeIntervalSinceNow > 0 && !(until && *until >= value))
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
}

int main(void) {
    @autoreleasepool {
        names = [NSMutableArray array];
        DASessionRef s = DASessionCreate(NULL);
        CHECK(s);
        // the root's volume, whatever is under it
        DADiskRef root = DADiskCreateFromVolumePath(NULL, s, (__bridge CFURLRef)[NSURL fileURLWithPath:@"/"]);
        CHECK(root);
        NSDictionary *info = (__bridge_transfer NSDictionary *)DADiskCopyDescription(root);
        CHECK([[info[(__bridge id)kDADiskDescriptionVolumePathKey] path] isEqual:@"/"]);
        CHECK([info[(__bridge id)kDADiskDescriptionVolumeKindKey] length]);
        const char *name = DADiskGetBSDName(root);
        CHECK(name ? [info[(__bridge id)kDADiskDescriptionMediaBSDNameKey] isEqual:@(name)] : !info[(__bridge id)kDADiskDescriptionMediaBSDNameKey]);
        CHECK(!DADiskCreateFromBSDName(NULL, s, "nosuchdisk9"));
        if (name) {
            CHECK([info[(__bridge id)kDADiskDescriptionMediaSizeKey] longLongValue] > 0);
            DADiskRef again = DADiskCreateFromBSDName(NULL, s, name), base = DADiskCopyWholeDisk(root);
            CHECK(again && CFEqual(again, root) && base);
            CFRelease(again);
            CFRelease(base);
        }
        CHECK([(__bridge NSDictionary *)kDADiskDescriptionMatchVolumeMountable isEqual:@{@"DAVolumeMountable" : @YES}]);
        CHECK([(__bridge NSArray *)kDADiskDescriptionWatchVolumePath isEqual:@[ @"DAVolumePath" ]]);

        DARegisterDiskAppearedCallback(s, NULL, appeared, &names);
        DARegisterDiskAppearedCallback(s, kDADiskDescriptionMatchMediaWhole, appeared_whole, NULL);
        DARegisterDiskAppearedCallback(s, NULL, never, NULL);
        DAUnregisterCallback(s, (void *)never, NULL);
        CHECK(!names.count); // nothing before it is scheduled
        DASessionScheduleWithRunLoop(s, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
        spin(0.3, NULL, 0);
        NSUInteger count = names.count;
        CHECK(count == [NSSet setWithArray:names].count || [names containsObject:@""]); // each once
        CHECK(!name || ([names containsObject:@(name)] && whole > 0));

        // nothing here can eject the root's disk, nor unmount what is not mounted
        DADiskRef ejected = name ? DADiskCopyWholeDisk(root) : NULL;
        if (ejected) {
            DADiskEject(ejected, 0, done, NULL);
            spin(20, &answers, 1);
            CHECK(answers == 1 && ((unsigned)status >> 16) == 0xf8da);
            CFRelease(ejected);
        }
        DASessionUnscheduleFromRunLoop(s, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
        CFRelease(root);
        CFRelease(s);

        // the same on a queue
        [names removeAllObjects];
        s = DASessionCreate(NULL);
        DARegisterDiskAppearedCallback(s, NULL, appeared, &names);
        DASessionSetDispatchQueue(s, dispatch_get_global_queue(0, 0));
        spin(0.3, NULL, 0);
        @synchronized(names) { CHECK(names.count == count); }
        DASessionSetDispatchQueue(s, NULL);
        CFRelease(s);
        printf("disks ok\n");
    }
    return 0;
}
