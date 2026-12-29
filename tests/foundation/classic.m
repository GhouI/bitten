// Older Foundation calls, type identifiers (UTType.m)
// and IOSurface.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef CFSTR
#define CFSTR(s) ((__bridge CFStringRef)@s)
#endif

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSString (Classic)
+ (instancetype)stringWithCString:(const char *)c;
+ (instancetype)stringWithCString:(const char *)c length:(NSUInteger)n;
- (const char *)cString;
- (const char *)lossyCString;
- (NSUInteger)cStringLength;
- (void)getCString:(char *)buffer maxLength:(NSUInteger)max;
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)set options:(NSStringCompareOptions)options;
- (NSString *)stringByReplacingOccurrencesOfString:(NSString *)t withString:(NSString *)r options:(NSStringCompareOptions)o range:(NSRange)range;
- (NSComparisonResult)compare:(NSString *)s options:(NSStringCompareOptions)o range:(NSRange)r;
@property (readonly) NSString *decomposedStringWithCanonicalMapping, *precomposedStringWithCanonicalMapping;
@end
@interface NSMutableArray (Classic)
- (void)sortUsingSelector:(SEL)s;
- (void)removeObjectsInRange:(NSRange)r;
@end
@interface NSIndexSet (Classic)
- (NSUInteger)getIndexes:(NSUInteger *)b maxCount:(NSUInteger)n inIndexRange:(NSRange *)r;
@end
@interface NSUUID (Classic)
- (instancetype)initWithUUIDBytes:(const unsigned char *)b;
- (void)getUUIDBytes:(unsigned char *)b;
@end
@interface UTType : NSObject
@property (readonly) NSString *identifier, *preferredFilenameExtension, *preferredMIMEType;
@property (readonly, getter=isDynamic) BOOL dynamic;
+ (UTType *)typeWithIdentifier:(NSString *)i;
+ (UTType *)typeWithFilenameExtension:(NSString *)e;
+ (UTType *)typeWithMIMEType:(NSString *)m;
- (BOOL)conformsToType:(UTType *)t;
@end
extern UTType *UTTypePNG, *UTTypeImage, *UTTypeMP3, *UTTypeData;
extern const CFStringRef kUTTagClassFilenameExtension, kUTTypeJPEG, kUTTypeImage, kUTTypeText;
CFStringRef UTTypeCreatePreferredIdentifierForTag(CFStringRef c, CFStringRef t, CFStringRef to);
CFStringRef UTTypeCopyPreferredTagWithClass(CFStringRef type, CFStringRef c);
Boolean UTTypeConformsTo(CFStringRef a, CFStringRef b);

typedef void *Surface;
extern const CFStringRef kIOSurfaceWidth, kIOSurfaceHeight, kIOSurfaceBytesPerElement, kIOSurfacePixelFormat, kIOSurfaceBytesPerRow;
Surface IOSurfaceCreate(CFDictionaryRef p), IOSurfaceLookup(uint32_t i);
uint32_t IOSurfaceGetID(Surface s), IOSurfaceGetSeed(Surface s);
size_t IOSurfaceGetBytesPerRow(Surface s), IOSurfaceGetWidth(Surface s), IOSurfaceAlignProperty(CFStringRef k, size_t v);
void *IOSurfaceGetBaseAddress(Surface s);
int IOSurfaceLock(Surface s, uint32_t o, uint32_t *seed), IOSurfaceUnlock(Surface s, uint32_t o, uint32_t *seed);
void IOSurfaceIncrementUseCount(Surface s), IOSurfaceDecrementUseCount(Surface s);
Boolean IOSurfaceIsInUse(Surface s);
void IOSurfaceSetValue(Surface s, CFStringRef k, CFTypeRef v);
CFTypeRef IOSurfaceCopyValue(Surface s, CFStringRef k);

int main(void) {
    @autoreleasepool {
        NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
        CHECK([@"ab1c2d" rangeOfCharacterFromSet:digits options:0].location == 2);
        CHECK([@"ab1c2d" rangeOfCharacterFromSet:digits options:NSBackwardsSearch].location == 4);
        CHECK([@"ab1" rangeOfCharacterFromSet:digits options:NSAnchoredSearch].location == NSNotFound);
        CHECK([[@"aXbxc" stringByReplacingOccurrencesOfString:@"x" withString:@"-" options:NSCaseInsensitiveSearch
                                                        range:NSMakeRange(0, 5)] isEqual:@"a-b-c"]);
        CHECK([@"zzabc" compare:@"ABC" options:NSCaseInsensitiveSearch range:NSMakeRange(2, 3)] == NSOrderedSame);
        CHECK(@"\u00e9".decomposedStringWithCanonicalMapping.length == 2);
        CHECK([@"e\u0301".precomposedStringWithCanonicalMapping isEqual:@"\u00e9"]);

        NSMutableArray *a = [@[ @"c", @"a", @"d", @"b" ] mutableCopy];
        [a sortUsingSelector:@selector(compare:)];
        CHECK([a isEqual:(@[ @"a", @"b", @"c", @"d" ])]);
        [a removeObjectsInRange:NSMakeRange(1, 2)];
        CHECK([a isEqual:(@[ @"a", @"d" ])]);

        NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
        for (NSUInteger i = 2; i < 12; i += 3) [set addIndex:i]; // 2 5 8 11
        NSUInteger got[4];
        NSRange range = NSMakeRange(2, 20);
        CHECK([set getIndexes:got maxCount:3 inIndexRange:&range] == 3 && got[0] == 2 && got[2] == 8);
        CHECK(range.location == 9 && range.length == 13);
        CHECK([set getIndexes:got maxCount:4 inIndexRange:&range] == 1 && got[0] == 11 && range.length == 0);

        unsigned char bytes[16], back[16];
        for (int i = 0; i < 16; i++) bytes[i] = (unsigned char)(i * 17);
        NSUUID *u = [[NSUUID alloc] initWithUUIDBytes:bytes];
        CHECK([u.UUIDString isEqual:@"00112233-4455-6677-8899-AABBCCDDEEFF"]);
        [u getUUIDBytes:back];
        CHECK(!memcmp(bytes, back, 16));

        CHECK([UTTypePNG.identifier isEqual:@"public.png"] && [UTTypePNG conformsToType:UTTypeImage]);
        CHECK([[UTType typeWithFilenameExtension:@"JPG"].identifier isEqual:@"public.jpeg"]);
        CHECK([[UTType typeWithFilenameExtension:@"aif"].identifier isEqual:@"public.aiff-audio"] && [[UTType typeWithFilenameExtension:@"caf"].identifier isEqual:@"com.apple.coreaudio-format"]);
        CHECK([[UTType typeWithMIMEType:@"audio/mpeg"] isEqual:UTTypeMP3] && [UTTypeMP3.preferredFilenameExtension isEqual:@"mp3"]);
        UTType *made = [UTType typeWithFilenameExtension:@"zzq"];
        CHECK(made.isDynamic && [made conformsToType:UTTypeData] && [made.preferredFilenameExtension isEqual:@"zzq"]);
        CHECK(![UTType typeWithIdentifier:@"org.example.nothing"]);
        CFStringRef t = UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension, CFSTR("jpeg"), NULL);
        CHECK(CFEqual(t, kUTTypeJPEG) && UTTypeConformsTo(t, kUTTypeImage) && !UTTypeConformsTo(t, kUTTypeText));
        CFStringRef tag = UTTypeCopyPreferredTagWithClass(t, kUTTagClassFilenameExtension);
        CHECK(CFEqual(tag, CFSTR("jpeg")));
        CFRelease(tag);
        CFRelease(t);

        NSDictionary *p = @{(__bridge id)kIOSurfaceWidth : @10, (__bridge id)kIOSurfaceHeight : @4,
                            (__bridge id)kIOSurfaceBytesPerElement : @4, (__bridge id)kIOSurfacePixelFormat : @('BGRA')};
        Surface s = IOSurfaceCreate((__bridge CFDictionaryRef)p);
        CHECK(s && IOSurfaceGetWidth(s) == 10 && IOSurfaceGetBytesPerRow(s) == 64);
        CHECK(IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, 65) == 128);
        CHECK(!IOSurfaceCreate((__bridge CFDictionaryRef)@{(__bridge id)kIOSurfaceWidth : @64, (__bridge id)kIOSurfaceBytesPerElement : @1,
                                                           (__bridge id)kIOSurfaceHeight : @((1ul << 58) + 1)}));
        uint32_t seed = IOSurfaceGetSeed(s);
        CHECK(IOSurfaceLock(s, 0, NULL) == 0);
        ((unsigned char *)IOSurfaceGetBaseAddress(s))[64 * 4 - 1] = 7;
        CHECK(IOSurfaceUnlock(s, 0, NULL) == 0 && IOSurfaceGetSeed(s) != seed);
        Surface same = IOSurfaceLookup(IOSurfaceGetID(s));
        CHECK(same == s);
        CFRelease(same);
        CHECK(!IOSurfaceIsInUse(s));
        IOSurfaceIncrementUseCount(s);
        CHECK(IOSurfaceIsInUse(s));
        IOSurfaceDecrementUseCount(s);
        IOSurfaceSetValue(s, CFSTR("note"), CFSTR("hello"));
        CFTypeRef note = IOSurfaceCopyValue(s, CFSTR("note"));
        CHECK(note && CFEqual(note, CFSTR("hello")));
        CFRelease(note);
        CFRelease(s);
        /* C strings without an encoding are Mac Roman. */
        CHECK([[NSString stringWithCString:"caf\x8e"] isEqualToString:@"caf\u00e9"]);
        CHECK([[NSString stringWithCString:"window" length:3] isEqualToString:@"win"]);
        char old[8];
        [@"caf\u00e9" getCString:old maxLength:7];
        CHECK(!strcmp(old, "caf\x8e") && !strcmp([@"caf\u00e9" cString], old) && [@"caf\u00e9" cStringLength] == 4);
        CHECK(!strcmp([@"a\u4e2d" lossyCString], "a?"));
        /* The class methods of NSMutableCharacterSet give sets of the caller's own. */
        NSMutableCharacterSet *own = [NSMutableCharacterSet alphanumericCharacterSet];
        [own addCharactersInString:@"-_"];
        CHECK([own characterIsMember:'_'] && [own characterIsMember:'a']);
        CHECK(![[NSCharacterSet alphanumericCharacterSet] characterIsMember:'_']);
        CHECK(![[NSMutableCharacterSet alphanumericCharacterSet] characterIsMember:'_']);
        puts("foundation classic ok");
    }
    return 0;
}
