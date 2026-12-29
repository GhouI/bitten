// CoreFoundation's string tokenizer, file security, file descriptors, type
// names and collection calls; tags on files; run-time properties.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

typedef void *Tokenizer, *Descriptor, *Security;
Tokenizer CFStringTokenizerCreate(CFAllocatorRef, CFStringRef, CFRange, CFOptionFlags, CFLocaleRef);
CFOptionFlags CFStringTokenizerAdvanceToNextToken(Tokenizer), CFStringTokenizerGoToTokenAtIndex(Tokenizer, CFIndex);
CFRange CFStringTokenizerGetCurrentTokenRange(Tokenizer);
CFStringRef CFStringTokenizerCopyBestStringLanguage(CFStringRef, CFRange) CF_RETURNS_RETAINED;
CFStringRef CFCopyTypeIDDescription(CFTypeID) CF_RETURNS_RETAINED;
Boolean CFFileSecurityGetMode(Security, mode_t *), CFFileSecuritySetMode(Security, mode_t), CFFileSecurityGetOwner(Security, uid_t *);
Boolean CFFileSecuritySetGroup(Security, gid_t);
Security CFFileSecurityCreate(CFAllocatorRef);
Descriptor CFFileDescriptorCreate(CFAllocatorRef, int, Boolean, void (*)(Descriptor, CFOptionFlags, void *), const void *);
void CFFileDescriptorEnableCallBacks(Descriptor, CFOptionFlags), CFFileDescriptorInvalidate(Descriptor);
int CFFileDescriptorGetNativeDescriptor(Descriptor);
Boolean CFFileDescriptorIsValid(Descriptor);
CFRunLoopSourceRef CFFileDescriptorCreateRunLoopSource(CFAllocatorRef, Descriptor, CFIndex);
void CFArrayExchangeValuesAtIndices(CFMutableArrayRef, CFIndex, CFIndex);
void CFSetApplyFunction(CFSetRef, void (*)(const void *, void *), void *);
CFArrayRef CFBundleGetAllBundles(void);
typedef struct { const char *name, *value; } Attribute;
Attribute *property_copyAttributeList(objc_property_t, unsigned *);
char *property_copyAttributeValue(objc_property_t, const char *);
BOOL class_addProperty(Class, const char *, const Attribute *, unsigned);

static NSString *tokens(NSString *text, CFOptionFlags unit) {
    Tokenizer t = CFStringTokenizerCreate(NULL, (__bridge CFStringRef)text, CFRangeMake(0, (CFIndex)text.length), unit, NULL);
    NSMutableArray *all = [NSMutableArray array];
    while (CFStringTokenizerAdvanceToNextToken(t)) {
        CFRange r = CFStringTokenizerGetCurrentTokenRange(t);
        [all addObject:[text substringWithRange:NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length)]];
    }
    CHECK(CFStringTokenizerGetCurrentTokenRange(t).location == -1);
    CFRelease(t);
    return [all componentsJoinedByString:@"|"];
}
static NSString *language(NSString *text) {
    return (__bridge_transfer NSString *)(CFStringTokenizerCopyBestStringLanguage((__bridge CFStringRef)text, CFRangeMake(0, (CFIndex)text.length)));
}
static void tokenizer(void) {
    CHECK([tokens(@"Hello, wide world 42!", 0) isEqualToString:@"Hello|wide|world|42"]);
    CHECK([tokens(@"a, b", 4) isEqualToString:@"a|,| |b"]);
    CHECK([tokens(@"One. Two two? Three", 1) isEqualToString:@"One. |Two two? |Three"]);
    CHECK([tokens(@"first\nsecond\r\nthird", 2) isEqualToString:@"first\n|second\r\n|third"]);
    Tokenizer t = CFStringTokenizerCreate(NULL, (__bridge CFStringRef)@"xx one two 3", CFRangeMake(3, 9), 0, NULL);
    CHECK(CFStringTokenizerAdvanceToNextToken(t) == 1 && CFStringTokenizerGetCurrentTokenRange(t).location == 3);
    CHECK(CFStringTokenizerGoToTokenAtIndex(t, 8) && CFStringTokenizerGetCurrentTokenRange(t).location == 7);
    CHECK(CFStringTokenizerAdvanceToNextToken(t) == (1 | 8 | 16) && CFStringTokenizerGetCurrentTokenRange(t).location == 11);
    CHECK(!CFStringTokenizerGoToTokenAtIndex(t, 6)); /* a space */
    CFRelease(t);
    CHECK([language(@"The cat sat on the mat and that was it") isEqualToString:@"en"]);
    CHECK([language(@"Le chat est sur la table et dans la maison") isEqualToString:@"fr"]);
    CHECK([language(@"Кошка сидит на столе") isEqualToString:@"ru"]);
    CHECK([language(@"猫がテーブルの上にいる") isEqualToString:@"ja"]);
    CHECK(language(@"xyzzy 123") == nil);
}

static void files(void) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"bitten-cf-more"];
    CHECK([@"x" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL] && chmod(path.UTF8String, 0640) == 0);
    NSURL *url = [NSURL fileURLWithPath:path];
    id value = nil;
    CHECK([url getResourceValue:&value forKey:NSURLFileSecurityKey error:NULL] && value);
    mode_t mode = 0;
    uid_t owner = 0;
    CHECK(CFFileSecurityGetMode((__bridge Security)value, &mode) && (mode & 0777) == 0640);
    CHECK(CFFileSecurityGetOwner((__bridge Security)value, &owner) && owner == getuid());
    Security wanted = CFFileSecurityCreate(NULL);
    CHECK(!CFFileSecurityGetMode(wanted, &mode) && CFFileSecuritySetMode(wanted, 0600) && CFFileSecuritySetGroup(wanted, getgid()));
    CHECK([url setResourceValue:(__bridge id)wanted forKey:NSURLFileSecurityKey error:NULL]);
    struct stat st;
    CHECK(stat(path.UTF8String, &st) == 0 && (st.st_mode & 0777) == 0600);
    CFRelease(wanted);
    /* a file system without extended attributes says so */
    if ([url setResourceValue:@[ @"Red\n6", @"Work" ] forKey:NSURLTagNamesKey error:NULL]) {
        CHECK([url getResourceValue:&value forKey:NSURLTagNamesKey error:NULL] && [value isEqual:@[ @"Red", @"Work" ]]);
        CHECK([url setResourceValue:@[] forKey:NSURLTagNamesKey error:NULL]);
    }
    CHECK([url getResourceValue:&value forKey:NSURLTagNamesKey error:NULL] && !value);
    id one = nil, two = nil;
    CHECK([url getResourceValue:&one forKey:NSURLVolumeIdentifierKey error:NULL] && one);
    CHECK([[NSURL fileURLWithPath:NSTemporaryDirectory()] getResourceValue:&two forKey:NSURLVolumeIdentifierKey error:NULL] && [one isEqual:two]);
    CHECK([url getResourceValue:&value forKey:NSURLVolumeIsRemovableKey error:NULL] && [value isKindOfClass:[NSNumber class]]);
    unlink(path.UTF8String);
}

static int calls;
static void readable(Descriptor d, CFOptionFlags types, void *info) {
    char c;
    CHECK(types == 1 && info == &calls && read(CFFileDescriptorGetNativeDescriptor(d), &c, 1) == 1);
    calls++;
}
static void descriptor(void) {
    int ends[2];
    CHECK(pipe(ends) == 0);
    struct { CFIndex version; void *info, *retain, *release, *describe; } context = {.info = &calls};
    Descriptor d = CFFileDescriptorCreate(NULL, ends[0], true, readable, &context);
    CFRunLoopSourceRef source = CFFileDescriptorCreateRunLoopSource(NULL, d, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    CHECK(write(ends[1], "ab", 2) == 2);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.05, false);
    CHECK(calls == 0); /* nothing is enabled at first */
    CFFileDescriptorEnableCallBacks(d, 1);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
    CHECK(calls == 1); /* once for each time it is enabled */
    CFFileDescriptorEnableCallBacks(d, 1);
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.1, false);
    CHECK(calls == 2);
    CFFileDescriptorInvalidate(d);
    CHECK(!CFFileDescriptorIsValid(d) && !CFRunLoopSourceIsValid(source) && read(ends[0], &calls, 1) < 0);
    close(ends[1]);
    CFRelease(source);
    CFRelease(d);
}

static void add(const void *value, void *sum) { *(long *)sum += [(__bridge NSNumber *)value longValue]; }
static void collections(void) {
    CHECK([(__bridge_transfer NSString *)(CFCopyTypeIDDescription(CFStringGetTypeID())) isEqualToString:@"CFString"]);
    CHECK([(__bridge_transfer NSString *)(CFCopyTypeIDDescription(CFArrayGetTypeID())) isEqualToString:@"CFArray"]);
    NSMutableArray *list = [@[ @1, @2, @3 ] mutableCopy];
    CFArrayExchangeValuesAtIndices((__bridge CFMutableArrayRef)list, 0, 2);
    CHECK([list isEqual:(@[ @3, @2, @1 ])]);
    long sum = 0;
    CFSetApplyFunction((__bridge CFSetRef)[NSSet setWithArray:list], add, &sum);
    CHECK(sum == 6);
    CHECK([(__bridge NSArray *)CFBundleGetAllBundles() containsObject:[NSBundle mainBundle]]);
}

@interface Thing : NSObject
@property (nonatomic, copy) NSString *label;
@end
@implementation Thing
@end
static void properties(void) {
    unsigned n = 0;
    objc_property_t p = class_getProperty([Thing class], "label");
    Attribute *list = property_copyAttributeList(p, &n);
    CHECK(n == 4 && !strcmp(list[0].name, "T") && !strcmp(list[0].value, "@\"NSString\"") && !strcmp(list[1].name, "C") && !*list[1].value);
    CHECK(!strcmp(list[3].name, "V") && !strcmp(list[3].value, "_label") && !list[4].name);
    free(list);
    Attribute made[] = {{"T", "i"}, {"long name", "x"}, {"N", ""}};
    CHECK(class_addProperty([Thing class], "extra", made, 3) && !class_addProperty([Thing class], "label", made, 3));
    p = class_getProperty([Thing class], "extra");
    CHECK(p && !strcmp(property_getAttributes(p), "Ti,\"long name\"x,N"));
    char *value = property_copyAttributeValue(p, "long name");
    CHECK(value && !strcmp(value, "x") && !property_copyAttributeValue(p, "R"));
    free(value);
}

int main(void) {
    @autoreleasepool {
        tokenizer();
        files();
        descriptor();
        collections();
        properties();
        printf("CoreFoundation: ok\n");
    }
    return 0;
}
