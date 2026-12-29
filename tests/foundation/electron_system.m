// What Chromium asks of the system below AppKit: the epoch constant its clock
// is built on, notification centers and character sets from
// C, keychain items, fonts from memory, and a surface another process shares.
#import <Foundation/Foundation.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

@interface NSCharacterSet (Test)
- (BOOL)longCharacterIsMember:(unsigned)c;
- (void)formIntersectionWithCharacterSet:(NSCharacterSet *)other;
@end
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define STR(s) ((__bridge CFStringRef)@s)
extern char **environ;

/* ---- surfaces --------------------------------------------------------------- */

typedef const void *Ref;
extern unsigned mach_task_self_, bootstrap_port;
int bootstrap_check_in(unsigned, const char *, unsigned *), bootstrap_look_up(unsigned, const char *, unsigned *);
int mach_port_deallocate(unsigned, unsigned);
struct message {
    unsigned bits, size, remote, local, voucher;
    int id;
    unsigned count, name, pad1, pad2 : 16, disposition : 8, type : 8;
    unsigned trailer[16];
};
int mach_msg(void *, int, unsigned, unsigned, unsigned, unsigned, unsigned);
void *IOSurfaceCreate(CFDictionaryRef), *IOSurfaceLookupFromMachPort(unsigned), *IOSurfaceGetBaseAddress(void *), *IOSurfaceLookup(unsigned);
unsigned IOSurfaceCreateMachPort(void *), IOSurfaceGetID(void *), IOSurfaceGetPixelFormat(void *), IOSurfaceGetSeed(void *);
size_t IOSurfaceGetPlaneCount(void *), IOSurfaceGetWidthOfPlane(void *, size_t), IOSurfaceGetBytesPerRowOfPlane(void *, size_t);
void *IOSurfaceGetBaseAddressOfPlane(void *, size_t);
size_t IOSurfaceGetWidth(void *), IOSurfaceGetHeight(void *), IOSurfaceGetBytesPerRow(void *);
int IOSurfaceLock(void *, unsigned, unsigned *), IOSurfaceUnlock(void *, unsigned, unsigned *);
void IOSurfaceIncrementUseCount(void *), IOSurfaceDecrementUseCount(void *);
Boolean IOSurfaceIsInUse(void *);

static int child(const char *service) {
    unsigned to = 0;
    CHECK(bootstrap_look_up(bootstrap_port, service, &to) == 0);
    void *s = IOSurfaceCreate((__bridge CFDictionaryRef)@{
        @"IOSurfaceWidth" : @33, @"IOSurfaceHeight" : @7, @"IOSurfaceBytesPerElement" : @4, @"IOSurfacePixelFormat" : @((unsigned)'BGRA')});
    CHECK(s);
    IOSurfaceLock(s, 0, NULL);
    uint32_t *pixels = IOSurfaceGetBaseAddress(s);
    pixels[0] = 0x11223344;
    pixels[6 * IOSurfaceGetBytesPerRow(s) / 4 + 32] = IOSurfaceGetID(s);
    IOSurfaceUnlock(s, 0, NULL);
    IOSurfaceIncrementUseCount(s);
    struct message m = {.bits = 0x80000000u | 19, .size = 40, .remote = to, .count = 1, .name = IOSurfaceCreateMachPort(s), .disposition = 17};
    CHECK(m.name && mach_msg(&m, 1, 40, 0, 0, 0, 0) == 0);
    for (int i = 0; i < 500 && pixels[1] != 0x55667788; i++) usleep(10000);
    CHECK(pixels[1] == 0x55667788);
    IOSurfaceDecrementUseCount(s);
    return 0;
}
static void surfaces(const char *program) {
    char service[64];
    snprintf(service, sizeof service, "test.surface.%d", getpid());
    unsigned port = 0;
    CHECK(bootstrap_check_in(bootstrap_port, service, &port) == 0);
    char *args[] = {(char *)program, "child", service, NULL};
    pid_t pid;
    CHECK(posix_spawn(&pid, program, NULL, NULL, args, environ) == 0);
    struct message m = {0};
    CHECK(mach_msg(&m, 2 | 0x100, 0, sizeof m, port, 5000, 0) == 0);
    void *s = IOSurfaceLookupFromMachPort(m.name);
    CHECK(s && IOSurfaceGetWidth(s) == 33 && IOSurfaceGetHeight(s) == 7 && IOSurfaceGetPixelFormat(s) == 'BGRA');
    uint32_t *pixels = IOSurfaceGetBaseAddress(s);
    CHECK(IOSurfaceGetPlaneCount(s) == 0 && IOSurfaceGetBaseAddressOfPlane(s, 0) == pixels && !IOSurfaceGetBaseAddressOfPlane(s, 1));
    CHECK(IOSurfaceGetWidthOfPlane(s, 0) == 33 && IOSurfaceGetBytesPerRowOfPlane(s, 0) == IOSurfaceGetBytesPerRow(s));
    CHECK(IOSurfaceGetBytesPerRowOfPlane(s, 1) == 0);
    CHECK(pixels[0] == 0x11223344 && pixels[6 * IOSurfaceGetBytesPerRow(s) / 4 + 32] == IOSurfaceGetID(s));
    CHECK(IOSurfaceIsInUse(s) && IOSurfaceGetSeed(s) > 1);
    void *again = IOSurfaceLookupFromMachPort(m.name), *by_id = IOSurfaceLookup(IOSurfaceGetID(s));
    CHECK(again == s && by_id == s);
    CFRelease(again);
    CFRelease(by_id);
    mach_port_deallocate(mach_task_self_, m.name); /* the surface keeps a right of its own */
    pixels[1] = 0x55667788;
    int status = -1;
    CHECK(waitpid(pid, &status, 0) == pid && status == 0);
    CHECK(!IOSurfaceIsInUse(s) && pixels[0] == 0x11223344);
    CFRelease(s);
    CHECK(!IOSurfaceLookupFromMachPort(0) && !IOSurfaceLookupFromMachPort(port));
    /* sizes that overflow are refused */
    CHECK(!IOSurfaceCreate((__bridge CFDictionaryRef)@{@"IOSurfaceWidth" : @(1ull << 62), @"IOSurfaceHeight" : @8, @"IOSurfaceBytesPerElement" : @4}));
}

/* ---- clocks ------------------------------------------------ */

#undef kCFAbsoluteTimeIntervalSince1970
extern const double kCFAbsoluteTimeIntervalSince1970;
static void clocks(void) {
    CHECK(kCFAbsoluteTimeIntervalSince1970 == 978307200.0);
    double wall = CFAbsoluteTimeGetCurrent() + kCFAbsoluteTimeIntervalSince1970, now = (double)time(NULL);
    CHECK(wall >= now - 1 && wall < now + 2);
    int value = -1;
    size_t size = sizeof value;
    CHECK(sysctlbyname("kern.hv_vmm_present", &value, &size, NULL, 0) == 0 && (value == 0 || value == 1));
}

/* ---- notification centers and character sets ---------------------------------------- */

void *CFNotificationCenterGetLocalCenter(void), *CFNotificationCenterGetDarwinNotifyCenter(void);
typedef void (*Heard)(void *, void *, CFStringRef, const void *, CFDictionaryRef);
void CFNotificationCenterAddObserver(void *, const void *, Heard, CFStringRef, const void *, CFIndex);
void CFNotificationCenterRemoveObserver(void *, const void *, CFStringRef, const void *);
void CFNotificationCenterPostNotification(void *, CFStringRef, const void *, CFDictionaryRef, Boolean);
static int heard, with_info;
static void hear(void *center, void *observer, CFStringRef name, const void *object, CFDictionaryRef info) {
    CHECK(observer == &heard && [(__bridge NSString *)name isEqualToString:@"test.name"]);
    heard++;
    with_info += info != NULL;
}
Ref CFCharacterSetGetPredefined(CFIndex), CFCharacterSetCreateMutable(CFAllocatorRef), CFCharacterSetCreateInvertedSet(CFAllocatorRef, Ref);
Ref CFCharacterSetCreateWithBitmapRepresentation(CFAllocatorRef, CFDataRef);
CFDataRef CFCharacterSetCreateBitmapRepresentation(CFAllocatorRef, Ref);
void CFCharacterSetAddCharactersInRange(Ref, CFRange), CFCharacterSetRemoveCharactersInString(Ref, CFStringRef);
Boolean CFCharacterSetIsCharacterMember(Ref, UniChar);
static void centers_and_sets(void) {
    void *local = CFNotificationCenterGetLocalCenter(), *darwin = CFNotificationCenterGetDarwinNotifyCenter();
    CFDictionaryRef info = (__bridge CFDictionaryRef)@{@"a" : @1};
    CFNotificationCenterAddObserver(local, &heard, hear, STR("test.name"), NULL, 0);
    CFNotificationCenterAddObserver(darwin, &heard, hear, STR("test.name"), NULL, 0);
    [[NSNotificationCenter defaultCenter] postNotificationName:@"test.name" object:nil userInfo:@{@"b" : @2}];
    CFNotificationCenterPostNotification(local, STR("test.other"), NULL, info, true);
    CHECK(heard == 1 && with_info == 1);
    CFNotificationCenterPostNotification(darwin, STR("test.name"), NULL, info, true);
    CHECK(heard == 2 && with_info == 1); /* a Darwin notification is its name alone */
    CFNotificationCenterRemoveObserver(local, &heard, STR("test.name"), NULL);
    CFNotificationCenterPostNotification(local, STR("test.name"), NULL, info, true);
    CHECK(heard == 2);
    CFNotificationCenterRemoveObserver(darwin, &heard, NULL, NULL);
    CFNotificationCenterPostNotification(darwin, STR("test.name"), NULL, NULL, true);
    CHECK(heard == 2);

    Ref set = CFCharacterSetCreateMutable(NULL);
    CFCharacterSetAddCharactersInRange(set, CFRangeMake('a', 5));
    CFCharacterSetRemoveCharactersInString(set, STR("c"));
    CFDataRef bits = CFCharacterSetCreateBitmapRepresentation(NULL, set);
    Ref copy = CFCharacterSetCreateWithBitmapRepresentation(NULL, bits), inverse = CFCharacterSetCreateInvertedSet(NULL, copy);
    CHECK(CFDataGetLength(bits) == 8192);
    for (UniChar c = 'a'; c <= 'f'; c++) {
        BOOL in = c != 'c' && c != 'f';
        CHECK(CFCharacterSetIsCharacterMember(copy, c) == in && CFCharacterSetIsCharacterMember(inverse, c) == !in);
    }
    CHECK(CFCharacterSetIsCharacterMember(CFCharacterSetGetPredefined(4), '7'));
    CFRelease(set);
    CFRelease(bits);
    CFRelease(copy);
    CFRelease(inverse);
}

/* ---- the keychain ------------------------------------------------------------------ */

extern const CFStringRef kSecClass, kSecClassGenericPassword, kSecAttrAccount, kSecAttrService, kSecValueData, kSecReturnData,
    kSecMatchLimit, kSecMatchLimitAll, kSecReturnAttributes;
int SecItemAdd(CFDictionaryRef, CFTypeRef *), SecItemCopyMatching(CFDictionaryRef, CFTypeRef *);
int SecItemUpdate(CFDictionaryRef, CFDictionaryRef), SecItemDelete(CFDictionaryRef);
#define K(c) ((__bridge NSString *)c)
#define D(d) ((__bridge CFDictionaryRef)(d))
static void keychain(void) {
    char home[] = "/tmp/keychain-XXXXXX";
    CHECK(mkdtemp(home));
    setenv("HOME", home, 1);
    setenv("CFFIXED_USER_HOME", home, 1);
    NSDictionary *item = @{K(kSecClass) : K(kSecClassGenericPassword), K(kSecAttrService) : @"Test Safe Storage", K(kSecAttrAccount) : @"Test"};
    NSMutableDictionary *add = [item mutableCopy], *get = [item mutableCopy];
    add[K(kSecValueData)] = [@"first" dataUsingEncoding:NSUTF8StringEncoding];
    get[K(kSecReturnData)] = @YES;
    CFTypeRef out = NULL;
    CHECK(SecItemCopyMatching(D(get), &out) == -25300 && !out);
    CHECK(SecItemAdd(D(add), NULL) == 0 && SecItemAdd(D(add), NULL) == -25299);
    CHECK(SecItemCopyMatching(D(get), &out) == 0 && [(__bridge_transfer NSData *)out isEqual:add[K(kSecValueData)]]);
    NSData *second = [@"second" dataUsingEncoding:NSUTF8StringEncoding];
    CHECK(SecItemUpdate(D(item), D(@{K(kSecValueData) : second})) == 0);
    CHECK(SecItemCopyMatching(D(get), &out) == 0 && [(__bridge_transfer NSData *)out isEqual:second]);
    NSDictionary *all = @{K(kSecClass) : K(kSecClassGenericPassword), K(kSecMatchLimit) : K(kSecMatchLimitAll), K(kSecReturnAttributes) : @YES};
    CHECK(SecItemCopyMatching(D(all), &out) == 0);
    NSArray *found = (__bridge_transfer NSArray *)out;
    CHECK(found.count == 1 && [found[0][K(kSecAttrAccount)] isEqual:@"Test"] && !found[0][K(kSecValueData)]);
    NSString *file = [@(home) stringByAppendingPathComponent:@"Library/Keychains/bitten.plist"];
    CHECK([[[NSFileManager defaultManager] attributesOfItemAtPath:file error:NULL][NSFilePosixPermissions] intValue] == 0600);
    CHECK(SecItemDelete(D(item)) == 0 && SecItemDelete(D(item)) == -25300);
    [[NSFileManager defaultManager] removeItemAtPath:@(home) error:NULL];
}

/* ---- fonts from memory ----------------------------------------------------------------- */

Ref CTFontCreateWithName(CFStringRef, double, const void *), CTFontCopyAttribute(Ref, CFStringRef), CTFontCopyPostScriptName(Ref);
Ref CTFontManagerCreateFontDescriptorFromData(CFDataRef), CTFontCreateWithFontDescriptor(Ref, double, const void *);
Ref CTFontCopyCharacterSet(Ref), CTFontCopyAvailableTables(Ref, uint32_t), CTFontCopyTable(Ref, uint32_t, uint32_t);
Ref CGDataProviderCreateWithCFData(CFDataRef), CGFontCreateWithDataProvider(Ref), CGFontCopyPostScriptName(Ref), CGFontCopyTableForTag(Ref, uint32_t);
size_t CTFontGetGlyphCount(Ref), CGFontGetNumberOfGlyphs(Ref);
double CTFontGetSize(Ref);
extern const CFStringRef kCTFontURLAttribute;
static void fonts(void) {
    Ref font = CTFontCreateWithName(STR("Helvetica"), 14, NULL);
    NSURL *url = (__bridge_transfer NSURL *)CTFontCopyAttribute(font, kCTFontURLAttribute);
    NSData *data = [NSData dataWithContentsOfURL:url];
    CHECK(font && data.length > 1000);
    Ref made = CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)data);
    CHECK(made);
    Ref loaded = CTFontCreateWithFontDescriptor(made, 21, NULL);
    CHECK(loaded && CTFontGetSize(loaded) == 21 && CTFontGetGlyphCount(loaded) == CTFontGetGlyphCount(font));
    NSString *name = (__bridge_transfer NSString *)CTFontCopyPostScriptName(loaded);
    CHECK(name.length); /* its own, whatever name found the file */
    Ref set = CTFontCopyCharacterSet(loaded);
    CHECK(set && CFCharacterSetIsCharacterMember(set, 'A') && !CFCharacterSetIsCharacterMember(set, 0xffff));
    CFArrayRef tables = CTFontCopyAvailableTables(loaded, 0);
    BOOL head = NO;
    for (CFIndex i = 0; i < CFArrayGetCount(tables); i++) head |= (uintptr_t)CFArrayGetValueAtIndex(tables, i) == 'head';
    CHECK(head);
    Ref provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data), cg = CGFontCreateWithDataProvider(provider);
    CHECK(cg && CGFontGetNumberOfGlyphs(cg) == CTFontGetGlyphCount(font));
    CHECK([name isEqual:(__bridge_transfer NSString *)CGFontCopyPostScriptName(cg)]);
    NSData *a = (__bridge_transfer NSData *)CGFontCopyTableForTag(cg, 'head'), *b = (__bridge_transfer NSData *)CTFontCopyTable(font, 'head', 0);
    CHECK(a.length >= 54 && [a isEqual:b]);
    CHECK(!CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)[@"not a font at all" dataUsingEncoding:NSUTF8StringEncoding]));
    CFRelease(font);
    CFRelease(made);
    CFRelease(loaded);
    CFRelease(set);
    CFRelease(tables);
    CFRelease(provider);
    CFRelease(cg);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc == 3 && !strcmp(argv[1], "child")) return child(argv[2]);
        clocks();
        centers_and_sets();
        keychain();
        fonts();
        surfaces(argv[0]);
        NSCharacterSet *notA = [NSCharacterSet characterSetWithCharactersInString:@"a"].invertedSet;
        CHECK(![notA longCharacterIsMember:'a'] && [notA longCharacterIsMember:'b'] && [notA longCharacterIsMember:0x1F600]);
        CHECK(![notA.invertedSet longCharacterIsMember:0x1F600] && ![notA longCharacterIsMember:0x110000]);
        NSMutableCharacterSet *both = [notA mutableCopy];
        [both formIntersectionWithCharacterSet:[NSCharacterSet letterCharacterSet]];
        CHECK([both characterIsMember:'b'] && ![both characterIsMember:'a'] && ![both characterIsMember:'1'] && ![both longCharacterIsMember:0x1F600]);
        printf("ok\n");
    }
    return 0;
}
