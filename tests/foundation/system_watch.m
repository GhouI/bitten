// What tells a program that the system changed: FSEvents streams, the
// dynamic store's keys and Network's path monitor. Also package types and
// language names, which Qt asks for alongside.
#import <Foundation/Foundation.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

typedef struct __FSEventStream *FSEventStreamRef;
typedef struct { CFIndex version; void *info; const void *(*retain)(const void *); void (*release)(const void *); void *describe; } Context;
FSEventStreamRef FSEventStreamCreate(CFAllocatorRef, void (*)(FSEventStreamRef, void *, size_t, void *, const uint32_t *, const uint64_t *),
                                     Context *, CFArrayRef, uint64_t, double, uint32_t);
void FSEventStreamSetDispatchQueue(FSEventStreamRef, dispatch_queue_t);
Boolean FSEventStreamStart(FSEventStreamRef);
void FSEventStreamFlushSync(FSEventStreamRef);
void FSEventStreamStop(FSEventStreamRef);
void FSEventStreamInvalidate(FSEventStreamRef);
void FSEventStreamRelease(FSEventStreamRef);
uint64_t FSEventsGetCurrentEventId(void);

CFTypeRef SCDynamicStoreCreate(CFAllocatorRef, CFStringRef, void (*)(CFTypeRef, CFArrayRef, void *), Context *) CF_RETURNS_RETAINED;
Boolean SCDynamicStoreSetNotificationKeys(CFTypeRef, CFArrayRef, CFArrayRef);
CFRunLoopSourceRef SCDynamicStoreCreateRunLoopSource(CFAllocatorRef, CFTypeRef, CFIndex) CF_RETURNS_RETAINED;
Boolean SCDynamicStoreSetDispatchQueue(CFTypeRef, dispatch_queue_t);
CFStringRef SCDynamicStoreKeyCreateNetworkInterfaceEntity(CFAllocatorRef, CFStringRef, CFStringRef, CFStringRef) CF_RETURNS_RETAINED;
extern const CFStringRef kSCDynamicStoreDomainState, kSCCompAnyRegex, kSCEntNetIPv4;

void *nw_path_monitor_create(void);
void nw_path_monitor_set_queue(void *, dispatch_queue_t);
void nw_path_monitor_set_update_handler(void *, void (^)(void *));
void nw_path_monitor_set_cancel_handler(void *, void (^)(void));
void nw_path_monitor_start(void *);
void nw_path_monitor_cancel(void *);
int nw_path_get_status(void *);
bool nw_path_uses_interface_type(void *, int);
void nw_path_enumerate_interfaces(void *, bool (^)(void *));
int nw_interface_get_type(void *);
void nw_release(void *);

Boolean CFBundleGetPackageInfoInDirectory(CFURLRef, uint32_t *, uint32_t *);
CFStringRef CFLocaleCopyDisplayNameForPropertyValue(CFLocaleRef, CFStringRef, CFStringRef) CF_RETURNS_RETAINED;

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static NSMutableDictionary *seen; /* path: flags */
static int released;
static BOOL strings;
static void retained(const void *info) { released++; }
static void on_events(FSEventStreamRef s, void *info, size_t n, void *paths, const uint32_t *flags, const uint64_t *ids) {
    CHECK(!info || info == &released);
    for (size_t i = 0; i < n; i++) {
        NSString *path = strings ? ((__bridge NSArray *)paths)[i] : @(((char **)paths)[i]);
        @synchronized(seen) { seen[path] = @([seen[path] unsignedIntValue] | flags[i]); }
    }
}
static BOOL wait_for(NSString *path, uint32_t flags) {
    for (int i = 0; i < 300; i++) {
        @synchronized(seen) { if (seen[path] && ([seen[path] unsignedIntValue] & flags) == flags) return YES; }
        usleep(10000);
    }
    @synchronized(seen) { NSLog(@"no %@ in %@", path, seen); }
    return NO;
}
static void events(NSString *dir) {
    dispatch_queue_t queue = dispatch_queue_create("events", NULL);
    NSString *sub = [dir stringByAppendingPathComponent:@"sub"], *deep = [sub stringByAppendingPathComponent:@"deep"];
    NSFileManager *fm = [NSFileManager defaultManager];
    CHECK([fm createDirectoryAtPath:sub withIntermediateDirectories:YES attributes:nil error:NULL]);
    Context context = {.info = &released, .release = retained};

    /* directories, as C strings */
    seen = [NSMutableDictionary dictionary];
    uint64_t before = FSEventsGetCurrentEventId();
    FSEventStreamRef s = FSEventStreamCreate(NULL, on_events, &context, (__bridge CFArrayRef)@[ dir ], before, 0.05, 0);
    FSEventStreamSetDispatchQueue(s, queue);
    CHECK(s && FSEventStreamStart(s));
    CHECK(wait_for([dir stringByAppendingString:@"/"], 0x10));
    usleep(50000);
    CHECK([@"x" writeToFile:[sub stringByAppendingPathComponent:@"a"] atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
    CHECK(wait_for([sub stringByAppendingString:@"/"], 0));
    CHECK(FSEventsGetCurrentEventId() > before);
    FSEventStreamStop(s);
    FSEventStreamInvalidate(s);
    FSEventStreamRelease(s);
    CHECK(released == 1);

    /* a change below the top right after the start, while a wide tree is still being watched */
    NSString *wide = [dir stringByAppendingPathComponent:@"wide"];
    for (int i = 0; i < 300; i++)
        CHECK([fm createDirectoryAtPath:[wide stringByAppendingFormat:@"/%d/in", i] withIntermediateDirectories:YES attributes:nil error:NULL]);
    for (int round = 0; round < 5; round++) {
        seen = [NSMutableDictionary dictionary];
        s = FSEventStreamCreate(NULL, on_events, NULL, (__bridge CFArrayRef)@[ dir ], ~0ull, 0.01, 0);
        FSEventStreamSetDispatchQueue(s, queue);
        CHECK(FSEventStreamStart(s));
        NSString *in = [wide stringByAppendingFormat:@"/%d/in/", round * 70];
        CHECK([@"x" writeToFile:[in stringByAppendingString:@"new"] atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
        CHECK(wait_for(in, 0));
        FSEventStreamInvalidate(s);
        FSEventStreamRelease(s);
        dispatch_sync(queue, ^{});
    }
    CHECK([fm removeItemAtPath:wide error:NULL]);

    /* files, as CF strings, in directories made while watching */
    seen = [NSMutableDictionary dictionary];
    strings = YES;
    s = FSEventStreamCreate(NULL, on_events, &context, (__bridge CFArrayRef)@[ dir ], ~0ull, 0.05, 1 | 0x10);
    FSEventStreamSetDispatchQueue(s, queue);
    CHECK(FSEventStreamStart(s));
    usleep(50000);
    CHECK([fm createDirectoryAtPath:[deep stringByAppendingPathComponent:@"er"] withIntermediateDirectories:YES attributes:nil error:NULL]);
    CHECK(wait_for(deep, 0x100 | 0x20000));
    CHECK(wait_for([deep stringByAppendingPathComponent:@"er"], 0x100 | 0x20000));
    NSString *file = [deep stringByAppendingPathComponent:@"er/file"];
    CHECK([@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
    CHECK(wait_for(file, 0x100 | 0x1000 | 0x10000));
    CHECK([fm removeItemAtPath:file error:NULL]);
    FSEventStreamFlushSync(s);
    CHECK(wait_for(file, 0x200));

    /* a synchronous flush covers what waits for the queue */
    NSString *late = [sub stringByAppendingPathComponent:@"late"];
    dispatch_suspend(queue);
    CHECK([@"x" writeToFile:late atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
    usleep(200000);
    CHECK(!seen[late]);
    FSEventStreamFlushSync(s);
    CHECK([seen[late] unsignedIntValue] & 0x100);
    dispatch_resume(queue);
    FSEventStreamInvalidate(s);
    FSEventStreamRelease(s);
    dispatch_sync(queue, ^{});  /* a batch still on the queue holds the stream */
    CHECK(released == 2);
}

static void on_store(CFTypeRef store, CFArrayRef keys, void *info) {}
static void network(void) {
    CFTypeRef store = SCDynamicStoreCreate(NULL, (__bridge CFStringRef)@"test", on_store, NULL);
    CFStringRef key = SCDynamicStoreKeyCreateNetworkInterfaceEntity(NULL, kSCDynamicStoreDomainState, kSCCompAnyRegex, kSCEntNetIPv4);
    CHECK([(__bridge NSString *)key isEqual:@"State:/Network/Interface/[^/]+/IPv4"]);
    CHECK(store && SCDynamicStoreSetNotificationKeys(store, NULL, (__bridge CFArrayRef)@[ (__bridge id)key ]));
    dispatch_queue_t queue = dispatch_queue_create("network", NULL);
    CHECK(SCDynamicStoreSetDispatchQueue(store, queue) && SCDynamicStoreSetDispatchQueue(store, NULL));
    CFRunLoopSourceRef source = SCDynamicStoreCreateRunLoopSource(NULL, store, 0);
    CHECK(source && SCDynamicStoreSetDispatchQueue(store, NULL));
    CFRelease(source);
    CFRelease(key);
    __strong id object = (__bridge id)store; /* an Objective-C object too */
    CFRelease(store);
    CHECK([object respondsToSelector:@selector(description)]);
    object = nil;

    dispatch_semaphore_t told = dispatch_semaphore_create(0), over = dispatch_semaphore_create(0);
    void *monitor = nw_path_monitor_create();
    nw_path_monitor_set_queue(monitor, queue);
    nw_path_monitor_set_update_handler(monitor, ^(void *path) {
        __block int count = 0, known = 0;
        nw_path_enumerate_interfaces(path, ^bool(void *interface) {
            count++;
            known += nw_path_uses_interface_type(path, nw_interface_get_type(interface));
            return true;
        });
        CHECK(known == count && nw_path_get_status(path) == (count ? 1 : 2));
        dispatch_semaphore_signal(told);
    });
    nw_path_monitor_set_cancel_handler(monitor, ^{ dispatch_semaphore_signal(over); });
    @autoreleasepool {
        NSArray *kept = @[ (__bridge id)monitor ];
        CHECK(kept.firstObject == (__bridge id)monitor);
    }
    nw_path_monitor_start(monitor);
    CHECK(!dispatch_semaphore_wait(told, dispatch_time(DISPATCH_TIME_NOW, 5000000000)));
    nw_path_monitor_cancel(monitor);
    CHECK(!dispatch_semaphore_wait(over, dispatch_time(DISPATCH_TIME_NOW, 5000000000)));
    nw_release(monitor);
}

int main(void) {
    @autoreleasepool {
        char dir[] = "/tmp/system_watch.XXXXXX", real[1024];
        CHECK(mkdtemp(dir) && realpath(dir, real));
        NSString *root = @(real);
        events(root);
        network();

        uint32_t type = 1, creator = 1;
        NSURL *app = [NSURL fileURLWithPath:[root stringByAppendingPathComponent:@"Some.app"]];
        NSURL *contents = [app URLByAppendingPathComponent:@"Contents"];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:contents.path withIntermediateDirectories:YES attributes:nil error:NULL]);
        CHECK(!CFBundleGetPackageInfoInDirectory((__bridge CFURLRef)app, &type, &creator) && !type);
        CHECK([@{@"CFBundlePackageType" : @"APPL"} writeToFile:[contents URLByAppendingPathComponent:@"Info.plist"].path atomically:YES]);
        CHECK(CFBundleGetPackageInfoInDirectory((__bridge CFURLRef)app, &type, &creator) && type == 'APPL' && creator == '\?\?\?\?');
        [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];

        CFLocaleRef english = CFLocaleCreate(NULL, (__bridge CFStringRef)@"en_US");
        NSString *name = (__bridge_transfer id)CFLocaleCopyDisplayNameForPropertyValue(english, kCFLocaleLanguageCode, (__bridge CFStringRef)@"fr");
        CHECK([name isEqual:@"French"]);
        printf("system watch ok\n");
    }
    return 0;
}
