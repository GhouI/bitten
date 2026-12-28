// Unicode collation, entitlements, colour space profiles, CFSocket, property lists read and written as data, and a run loop source
// that keeps signalling itself, all as Qt uses them.
#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

#define CFSTR(s) ((__bridge CFStringRef)@s)
CFDataRef CFPropertyListCreateData(CFAllocatorRef a, CFTypeRef p, CFIndex format, CFOptionFlags o, CFErrorRef *e);
CFTypeRef CFPropertyListCreateWithData(CFAllocatorRef a, CFDataRef d, CFOptionFlags o, CFIndex *format, CFErrorRef *e);

int UCCreateCollator(void *l, unsigned v, unsigned options, void **c), UCDisposeCollator(void **c);
int UCCompareText(void *c, const UniChar *a, unsigned long na, const UniChar *b, unsigned long nb, Boolean *same, int *order);
int UCGetCollationKey(void *c, const UniChar *t, unsigned long n, unsigned long room, unsigned long *used, unsigned *key);
CFTypeRef SecTaskCreateFromSelf(CFAllocatorRef a), SecTaskCopyValueForEntitlement(CFTypeRef t, CFStringRef n, CFErrorRef *e);
CFTypeRef CGColorSpaceCreateWithName(CFStringRef n), CGColorSpaceCreateWithICCData(CFDataRef d), CGColorSpaceCopyPropertyList(CFTypeRef s);
CFDataRef CGColorSpaceCopyICCData(CFTypeRef s);
extern const CFStringRef kCGColorSpaceDisplayP3;

static int order_of(unsigned options, NSString *a, NSString *b) {
    void *c = NULL;
    UniChar ua[64], ub[64];
    [a getCharacters:ua range:NSMakeRange(0, a.length)];
    [b getCharacters:ub range:NSMakeRange(0, b.length)];
    Boolean same = 9;
    int order = 9;
    CHECK(UCCreateCollator(NULL, 0, options, &c) == 0 && UCCompareText(c, ua, a.length, ub, b.length, &same, &order) == 0);
    CHECK(same == (order == 0) && UCDisposeCollator(&c) == 0 && !c);
    return order;
}

typedef void *Socket;
typedef struct { CFIndex version; void *info; const void *(*retain)(const void *); void (*release)(const void *); CFStringRef (*describe)(const void *); } SocketContext;
Socket CFSocketCreateWithNative(CFAllocatorRef a, int fd, CFOptionFlags types,
                                void (*cb)(Socket, CFOptionFlags, CFDataRef, const void *, void *), const SocketContext *c);
CFRunLoopSourceRef CFSocketCreateRunLoopSource(CFAllocatorRef a, Socket s, CFIndex order);
int CFSocketGetNative(Socket s);
Boolean CFSocketIsValid(Socket s);
void CFSocketInvalidate(Socket s), CFSocketEnableCallBacks(Socket s, CFOptionFlags t), CFSocketDisableCallBacks(Socket s, CFOptionFlags t);
CFOptionFlags CFSocketGetSocketFlags(Socket s);
void CFSocketSetSocketFlags(Socket s, CFOptionFlags f);

static int reads, writes;
static void ready(Socket s, CFOptionFlags type, CFDataRef a, const void *data, void *info) {
    CHECK(info == &reads);
    if (type == 1) {
        char c;
        CHECK(read(CFSocketGetNative(s), &c, 1) == 1 && c == 'x');
        reads++;
    } else if (type == 8) writes++;
    CFRunLoopStop(CFRunLoopGetCurrent());
}

static CFRunLoopSourceRef again;
static int turns;
static void signal_again(void *info) {
    turns++;
    CFRunLoopSourceSignal(again);
}

int main(void) {
    @autoreleasepool {
        NSDictionary *p = @{@"a" : @[ @1, @"two" ], @"b" : @YES};
        for (int binary = 0; binary < 2; binary++) {
            CFIndex format = binary ? 200 : 100, got = 0;
            CFDataRef data = CFPropertyListCreateData(NULL, (__bridge CFTypeRef)p, format, 0, NULL);
            CHECK(data);
            CFTypeRef q = CFPropertyListCreateWithData(NULL, data, 0, &got, NULL);
            CHECK(q && got == format && [(__bridge id)q isEqual:p]);
        }
        CFErrorRef e = NULL;
        CHECK(!CFPropertyListCreateWithData(NULL, (__bridge CFDataRef)[@"<plist><dict>" dataUsingEncoding:NSUTF8StringEncoding], 0, NULL, &e) && e);

        unsigned punctuation = 1 << 15, numbers = 1 << 17;
        CHECK(order_of(punctuation, @"apple", @"Banana") == -1 && order_of(punctuation, @"Banana", @"apple") == 1);
        CHECK(order_of(punctuation, @"cote", @"Cote") == -1 && order_of(punctuation, @"Cote", @"cot\u00e9") == -1);
        CHECK(order_of(punctuation, @"cot\u00e9", @"cotes") == -1 && order_of(punctuation, @"cot\u00e9", @"cote\u0301") == 0);
        CHECK(order_of(punctuation | 1 << 3, @"ABC", @"abc") == 0 && order_of(punctuation | 1 << 4, @"\u00e9", @"e") == 0);
        CHECK(order_of(punctuation, @"file10", @"file9") == -1 && order_of(punctuation | numbers, @"file10", @"file9") == 1);
        CHECK(order_of(0, @"a-b", @"ab") == 0 && order_of(punctuation, @"a-b", @"ab") != 0);

        CFTypeRef task = SecTaskCreateFromSelf(NULL);
        CHECK(task && !SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.security.app-sandbox"), NULL));
        CFRelease(task);

        CFTypeRef wide = CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
        NSData *profile = (__bridge_transfer NSData *)CGColorSpaceCopyICCData(wide);
        CHECK(profile.length > 132 && !memcmp((const char *)profile.bytes + 36, "acsp", 4));
        CHECK(ntohl(*(const uint32_t *)profile.bytes) == profile.length);
        CFTypeRef again_wide = CGColorSpaceCreateWithICCData((__bridge CFDataRef)profile);
        CHECK(again_wide && CFEqual(CGColorSpaceCopyPropertyList(again_wide), kCGColorSpaceDisplayP3));
        CHECK(!CGColorSpaceCreateWithICCData((__bridge CFDataRef)[NSData dataWithBytes:"x" length:1]));

        int pair[2];
        CHECK(socketpair(AF_UNIX, SOCK_STREAM, 0, pair) == 0);
        SocketContext context = {0, &reads, NULL, NULL, NULL};
        Socket s = CFSocketCreateWithNative(NULL, pair[0], 1 | 8, ready, &context);
        CHECK(s && CFSocketIsValid(s) && CFSocketGetNative(s) == pair[0]);
        CFSocketSetSocketFlags(s, CFSocketGetSocketFlags(s) & ~(128ul | 3));
        CFSocketDisableCallBacks(s, 8);
        CFRunLoopSourceRef source = CFSocketCreateRunLoopSource(NULL, s, 0);
        CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
        CHECK(reads == 0 && writes == 0);
        CHECK(write(pair[1], "x", 1) == 1);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, false);
        CHECK(reads == 1);
        CHECK(write(pair[1], "x", 1) == 1); /* off until enabled again */
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
        CHECK(reads == 1);
        CFSocketEnableCallBacks(s, 1);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, false);
        CHECK(reads == 2);
        CFSocketEnableCallBacks(s, 8);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 5, false);
        CHECK(writes == 1);
        CFSocketInvalidate(s);
        CHECK(!CFSocketIsValid(s) && fcntl(pair[0], F_GETFD) >= 0); /* kept open, as asked */

        /* a source that signals itself does not keep the loop from ending */
        CFRunLoopSourceContext c = {.perform = signal_again};
        again = CFRunLoopSourceCreate(NULL, 0, &c);
        CFRunLoopAddSource(CFRunLoopGetCurrent(), again, kCFRunLoopCommonModes);
        CFRunLoopSourceSignal(again);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
        CHECK(turns >= 1);
        CFRunLoopSourceInvalidate(again);
        printf("corefoundation for Qt ok\n");
    }
    return 0;
}
