/* CoreFoundation's calls that need no app: matches, character sets,
 * clusters, entities, bytes of a URL, attributes over a range, file
 * security, property lists to streams, and type numbers. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (!(a_ == b_ || [a_ isEqual:b_])) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); exit(1); } } while (0)
#define S(x) ((__bridge CFStringRef)(x))
#define OWN(x) ((__bridge_transfer id)(x))

typedef void *Security, *Descriptor, *acl_t, *acl_entry_t;
enum { ACL_FIRST_ENTRY = 0 };
acl_t acl_init(int);
int acl_free(void *), acl_create_entry(acl_t *, acl_entry_t *), acl_get_entry(acl_t, int, acl_entry_t *);
Security CFFileSecurityCreate(CFAllocatorRef), CFFileSecurityCreateCopy(CFAllocatorRef, Security);
Boolean CFFileSecurityCopyAccessControlList(Security, acl_t *), CFFileSecuritySetAccessControlList(Security, acl_t);
Boolean CFFileSecurityCopyOwnerUUID(Security, CFUUIDRef *), CFFileSecuritySetOwnerUUID(Security, CFUUIDRef);
Boolean CFFileSecurityClearProperties(Security, CFOptionFlags), CFFileSecuritySetMode(Security, mode_t), CFFileSecurityGetMode(Security, mode_t *);
Descriptor CFFileDescriptorCreate(CFAllocatorRef, int, Boolean, void *, void *);
CFHashCode CFHashBytes(const uint8_t *, CFIndex), CFStringHashNSString(CFStringRef), CFStringHashCString(const uint8_t *, CFIndex);
CFTypeRef _CFURLCopyPropertyListRepresentation(CFURLRef);
CFURLRef _CFURLCreateFromPropertyListRepresentation(CFAllocatorRef, CFTypeRef);

static BOOL at(CFRange r, CFIndex location, CFIndex length) {
    if (r.location != location || r.length != length) printf("got {%ld, %ld}\n", r.location, r.length);
    return r.location == location && r.length == length;
}
static BOOL part(NSString *url, CFURLComponentType which, CFIndex a, CFIndex n, CFIndex wide, CFIndex wide_n) {
    CFRange with;
    CFRange r = CFURLGetByteRangeForComponent((__bridge CFURLRef)[NSURL URLWithString:url], which, &with);
    BOOL first = at(r, a, n);
    return at(with, wide, wide_n) && first;
}

static void strings(void) {
    NSArray *found = OWN(CFStringCreateArrayWithFindResults(NULL, S(@"aXaXaa"), S(@"a"), CFRangeMake(0, 6), 0));
    CFArrayRef ranges = (__bridge CFArrayRef)found;
    CHECK(CFArrayGetCount(ranges) == 4 && at(*(const CFRange *)CFArrayGetValueAtIndex(ranges, 1), 2, 1));
    CFArrayRef copy = CFArrayCreateCopy(NULL, ranges);
    found = nil;
    CHECK(at(*(const CFRange *)CFArrayGetValueAtIndex(copy, 3), 5, 1));
    CFRelease(copy);
    copy = CFStringCreateArrayWithFindResults(NULL, S(@"aaa"), S(@"aa"), CFRangeMake(0, 3), kCFCompareBackwards);
    CHECK(CFArrayGetCount(copy) == 1 && at(*(const CFRange *)CFArrayGetValueAtIndex(copy, 0), 1, 2));
    CFRelease(copy);
    CHECK(!CFStringCreateArrayWithFindResults(NULL, S(@"abc"), S(@"z"), CFRangeMake(0, 3), 0));

    CFCharacterSetRef digits = (__bridge CFCharacterSetRef)NSCharacterSet.decimalDigitCharacterSet;
    CFRange r;
    CHECK(CFStringFindCharacterFromSet(S(@"ab1c2"), digits, CFRangeMake(0, 5), 0, &r) && at(r, 2, 1));
    CHECK(CFStringFindCharacterFromSet(S(@"ab1c2x"), digits, CFRangeMake(0, 6), kCFCompareBackwards, &r) && at(r, 4, 1));
    CHECK(!CFStringFindCharacterFromSet(S(@"ab1"), digits, CFRangeMake(0, 3), kCFCompareAnchored, &r));
    CHECK(!CFStringFindCharacterFromSet(S(@"ab1"), digits, CFRangeMake(0, 2), 0, NULL));
    NSString *face = @"x\U0001F600y";
    CFCharacterSetRef faces = (__bridge CFCharacterSetRef)[NSCharacterSet characterSetWithCharactersInString:@"\U0001F600"];
    CHECK(CFStringFindCharacterFromSet(S(face), faces, CFRangeMake(0, 4), 0, &r) && at(r, 1, 2));
    CHECK(CFStringFindCharacterFromSet(S(face), faces, CFRangeMake(0, 4), kCFCompareBackwards, &r) && at(r, 1, 2));

    NSString *family = @"a\U0001F468\u200D\U0001F469e\u0301";
    CHECK(at(CFStringGetRangeOfCharacterClusterAtIndex(S(family), 3, kCFStringGraphemeCluster), 1, 5));
    CHECK(at(CFStringGetRangeOfCharacterClusterAtIndex(S(family), 6, kCFStringGraphemeCluster), 6, 2));
    CHECK(at(CFStringGetRangeOfCharacterClusterAtIndex(S(family), 7, kCFStringComposedCharacterCluster), 6, 2));
    CHECK(at(CFStringGetRangeOfCharacterClusterAtIndex(S(family), 0, kCFStringCursorMovementCluster), 0, 1));
    CHECK(CFStringGetRangeOfCharacterClusterAtIndex(S(family), 8, kCFStringGraphemeCluster).location == kCFNotFound);

    SAME(OWN(CFXMLCreateStringByEscapingEntities(NULL, S(@"<a b=\"c\">'&"), NULL)), @"&lt;a b=&quot;c&quot;&gt;&apos;&amp;");
    CFDictionaryRef para = (__bridge CFDictionaryRef) @{@"para" : @"¶"};
    SAME(OWN(CFXMLCreateStringByUnescapingEntities(NULL, S(@"&lt;&#65;&#x1F600;&amp;lt; &para; & &nope; &#xZZ;"), para)),
         @"<A\U0001F600&lt; ¶ & &nope; &#xZZ;");
    SAME(OWN(CFXMLCreateStringByUnescapingEntities(NULL, S(@"&para; 5"), NULL)), @"&para; 5");
    SAME(OWN(CFXMLCreateStringByEscapingEntities(NULL, S(@"¶ 5"), para)), @"&para; 5");

    CHECK(CFStringHashNSString(S(@"name")) == CFHash(S(@"name")) && CFStringHashCString((const uint8_t *)"name", 4) == @"name".hash);
    CHECK(CFHashBytes((const uint8_t *)"ab", 2) == CFHashBytes((const uint8_t *)"abc", 2) && CFHashBytes((const uint8_t *)"ab", 2) != CFHashBytes((const uint8_t *)"ac", 2));
}

static void urls(void) {
    NSString *plain = @"http://www.apple.com/hotnews/", *full = @"http://me:pw@host:80/a?q#f", *file = @"./relPath/file.html#fragment";
    CHECK(part(plain, kCFURLComponentScheme, 0, 4, 0, 7) && part(plain, kCFURLComponentNetLocation, 7, 13, 4, 16));
    CHECK(part(plain, kCFURLComponentPath, 20, 9, 20, 9) && part(plain, kCFURLComponentUser, -1, 0, 7, 0));
    CHECK(part(plain, kCFURLComponentPort, -1, 0, 20, 0) && part(plain, kCFURLComponentQuery, -1, 0, 29, 0));
    CHECK(part(plain, kCFURLComponentPassword, -1, 0, 7, 0) && part(plain, kCFURLComponentResourceSpecifier, -1, 0, 29, 0));
    CHECK(part(file, kCFURLComponentScheme, -1, 0, 0, 0) && part(file, kCFURLComponentPath, 0, 19, 0, 20));
    CHECK(part(file, kCFURLComponentFragment, 20, 8, 19, 9) && part(file, kCFURLComponentHost, -1, 0, 0, 0));
    CHECK(part(full, kCFURLComponentUserInfo, 7, 5, 4, 9) && part(full, kCFURLComponentHost, 13, 4, 12, 6));
    CHECK(part(full, kCFURLComponentPort, 18, 2, 17, 3) && part(full, kCFURLComponentQuery, 23, 1, 22, 3));
    CHECK(part(@"mailto:a@b", kCFURLComponentResourceSpecifier, 7, 3, 6, 4) && part(@"mailto:a@b", kCFURLComponentHost, -1, 0, 10, 0));

    NSURL *url = [NSURL URLWithString:@"b?c" relativeToURL:[NSURL URLWithString:@"http://x.org/a/"]];
    NSDictionary *plist = OWN(_CFURLCopyPropertyListRepresentation((__bridge CFURLRef)url));
    CHECK([NSPropertyListSerialization propertyList:plist isValidForFormat:NSPropertyListBinaryFormat_v1_0]);
    NSURL *back = OWN(_CFURLCreateFromPropertyListRepresentation(NULL, (__bridge CFTypeRef)plist));
    SAME(back, url);
    SAME(back.absoluteString, @"http://x.org/a/b?c");
    NSDictionary *dock = @{@"_CFURLString" : @"/Applications/A B.app/", @"_CFURLStringType" : @0};
    SAME([OWN(_CFURLCreateFromPropertyListRepresentation(NULL, (__bridge CFTypeRef)dock)) absoluteString], @"file:///Applications/A%20B.app/");
    CHECK(!_CFURLCreateFromPropertyListRepresentation(NULL, (__bridge CFTypeRef) @{@"_CFURLString" : @5}));

    NSURL *home = OWN(CFCopyHomeDirectoryURL());
    SAME(home.path, NSHomeDirectory());
    CHECK(home.hasDirectoryPath);
    CFURLSetTemporaryResourcePropertyForKey((__bridge CFURLRef)home, S(@"mine"), S(@"kept"));
    id value = nil;
    CHECK([home getResourceValue:&value forKey:@"mine" error:NULL]);
    SAME(value, @"kept");
    CFURLClearResourcePropertyCacheForKey((__bridge CFURLRef)home, S(@"mine"));
    value = nil;
    [home getResourceValue:&value forKey:@"mine" error:NULL];
    CHECK(!value);
}

static void others(void) {
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:@"abcdef"];
    [text addAttribute:@"kind" value:[@"one" mutableCopy] range:NSMakeRange(0, 2)];
    [text addAttribute:@"kind" value:[@"one" mutableCopy] range:NSMakeRange(2, 2)];
    CFMutableAttributedStringRef cf = CFAttributedStringCreateMutable(NULL, 0);
    CFAttributedStringReplaceString(cf, CFRangeMake(0, 0), S(@"abcdef"));
    CFAttributedStringSetAttribute(cf, CFRangeMake(0, 4), S(@"kind"), S(@"one"));
    CFAttributedStringSetAttribute(cf, CFRangeMake(1, 1), S(@"other"), S(@"x"));
    CFRange r;
    SAME((__bridge id)CFAttributedStringGetAttributeAndLongestEffectiveRange(cf, 2, S(@"kind"), CFRangeMake(0, 6), &r), @"one");
    CHECK(at(r, 0, 4));
    CFAttributedStringGetAttributeAndLongestEffectiveRange(cf, 2, S(@"kind"), CFRangeMake(1, 2), &r);
    CHECK(at(r, 1, 2));
    CHECK(!CFAttributedStringGetAttributeAndLongestEffectiveRange(cf, 5, S(@"kind"), CFRangeMake(0, 6), &r) && at(r, 4, 2));
    CFAttributedStringGetAttributesAndLongestEffectiveRange(cf, 2, CFRangeMake(0, 6), &r);
    CHECK(at(r, 2, 2));
    CFRelease(cf);

    Security s = CFFileSecurityCreate(NULL);
    acl_t list = acl_init(1), out = NULL;
    acl_entry_t entry;
    CHECK(!CFFileSecurityCopyAccessControlList(s, &out) && acl_create_entry(&list, &entry) == 0);
    CHECK(CFFileSecuritySetAccessControlList(s, list) && CFFileSecuritySetMode(s, 0600));
    acl_free(list);
    CFUUIDRef uuid = CFUUIDCreate(NULL), got = NULL;
    CHECK(CFFileSecuritySetOwnerUUID(s, uuid));
    Security same = CFFileSecurityCreateCopy(NULL, s);
    mode_t mode;
    CHECK(CFFileSecurityClearProperties(s, 4 | 32) && !CFFileSecurityGetMode(s, &mode) && !CFFileSecurityCopyAccessControlList(s, &out));
    CHECK(CFFileSecurityCopyOwnerUUID(s, &got) && CFEqual(got, uuid));
    CHECK(CFFileSecurityCopyAccessControlList(same, &out) && acl_get_entry(out, ACL_FIRST_ENTRY, &entry) == 0);
    acl_free(out);
    CFRelease(got);
    CFRelease(uuid);
    CFRelease(s);
    CFRelease(same);

    NSDictionary *plist = @{@"a" : @[ @1, @"two" ]};
    NSOutputStream *stream = [NSOutputStream outputStreamToMemory];
    [stream open];
    CFErrorRef error = NULL;
    CFIndex n = CFPropertyListWrite((__bridge CFTypeRef)plist, (__bridge void *)stream, NSPropertyListBinaryFormat_v1_0, 0, &error);
    NSData *data = [stream propertyForKey:NSStreamDataWrittenToMemoryStreamKey];
    CHECK(n > 0 && (NSUInteger)n == data.length && !error);
    NSInputStream *in = [NSInputStream inputStreamWithData:data];
    [in open];
    SAME([NSPropertyListSerialization propertyListWithStream:in options:0 format:NULL error:NULL], plist);
    CHECK(!CFPropertyListWrite((__bridge CFTypeRef) @{@"a" : [NSObject new]}, (__bridge void *)stream, NSPropertyListXMLFormat_v1_0, 0, &error));
    CHECK(error && ((__bridge NSError *)error).code == 3852);
    CFRelease(error);

    Descriptor d = CFFileDescriptorCreate(NULL, 0, false, NULL, NULL);
    CHECK(CFGetTypeID(d) == CFFileDescriptorGetTypeID() && CFFileDescriptorGetTypeID() != CFSocketGetTypeID());
    CFRelease(d);
    CFLog(4, S(@"%@ %d"), @"logged", 7);
}

int main(void) {
    @autoreleasepool {
        strings();
        urls();
        others();
    }
    puts("corefoundation calls ok");
    return 0;
}
