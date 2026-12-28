/* CFCharacterSet by another name: making and changing NSCharacterSets from
 * C. As in Foundation here, sets cover the Basic Multilingual Plane. */
#import <Foundation/Foundation.h>

@interface NSCharacterSet (BittenAll)
+ (NSCharacterSet *)nonBaseCharacterSet;
+ (NSCharacterSet *)decomposableCharacterSet;
+ (NSCharacterSet *)illegalCharacterSet;
+ (NSCharacterSet *)capitalizedLetterCharacterSet;
+ (NSCharacterSet *)symbolCharacterSet;
@end
@interface NSMutableCharacterSet (BittenAll)
- (void)formIntersectionWithCharacterSet:(NSCharacterSet *)other;
@end

#define SET(s) ((__bridge NSCharacterSet *)(s))
#define MUTABLE(s) ((__bridge NSMutableCharacterSet *)(s))
typedef const void *Set;

Set CFCharacterSetGetPredefined(CFIndex which) {
    NSCharacterSet *s = nil;
    switch (which) {
    case 1: s = [NSCharacterSet controlCharacterSet]; break;
    case 2: s = [NSCharacterSet whitespaceCharacterSet]; break;
    case 3: s = [NSCharacterSet whitespaceAndNewlineCharacterSet]; break;
    case 4: s = [NSCharacterSet decimalDigitCharacterSet]; break;
    case 5: s = [NSCharacterSet letterCharacterSet]; break;
    case 6: s = [NSCharacterSet lowercaseLetterCharacterSet]; break;
    case 7: s = [NSCharacterSet uppercaseLetterCharacterSet]; break;
    case 8: s = [NSCharacterSet nonBaseCharacterSet]; break;
    case 9: s = [NSCharacterSet decomposableCharacterSet]; break;
    case 10: s = [NSCharacterSet alphanumericCharacterSet]; break;
    case 11: s = [NSCharacterSet punctuationCharacterSet]; break;
    case 12: s = [NSCharacterSet illegalCharacterSet]; break;
    case 13: s = [NSCharacterSet capitalizedLetterCharacterSet]; break;
    case 14: s = [NSCharacterSet symbolCharacterSet]; break;
    case 15: s = [NSCharacterSet newlineCharacterSet]; break;
    }
    return (__bridge Set)s;
}
CFTypeID CFCharacterSetGetTypeID(void) { return CFGetTypeID(CFCharacterSetGetPredefined(2)); }
static NSRange ns(CFRange r) { return NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length); }
Set CFCharacterSetCreateMutable(CFAllocatorRef a) { return (__bridge_retained Set)[NSMutableCharacterSet new]; }
Set CFCharacterSetCreateMutableCopy(CFAllocatorRef a, Set s) { return (__bridge_retained Set)[SET(s) mutableCopy]; }
Set CFCharacterSetCreateCopy(CFAllocatorRef a, Set s) { return (__bridge_retained Set)[SET(s) copy]; }
Set CFCharacterSetCreateInvertedSet(CFAllocatorRef a, Set s) { return (__bridge_retained Set)[SET(s) invertedSet]; }
Set CFCharacterSetCreateWithCharactersInString(CFAllocatorRef a, CFStringRef s) {
    return (__bridge_retained Set)[NSCharacterSet characterSetWithCharactersInString:(__bridge NSString *)s];
}
Set CFCharacterSetCreateWithCharactersInRange(CFAllocatorRef a, CFRange r) {
    return (__bridge_retained Set)[NSCharacterSet characterSetWithRange:ns(r)];
}
Set CFCharacterSetCreateWithBitmapRepresentation(CFAllocatorRef a, CFDataRef d) {
    NSMutableCharacterSet *s = [NSMutableCharacterSet new];
    NSData *data = (__bridge NSData *)d;
    const uint8_t *bits = data.bytes;
    for (NSUInteger c = 0; c < 65536 && c / 8 < data.length; c++)
        if (bits[c >> 3] >> (c & 7) & 1) [s addCharactersInRange:NSMakeRange(c, 1)];
    return (__bridge_retained Set)s;
}
CFDataRef CFCharacterSetCreateBitmapRepresentation(CFAllocatorRef a, Set s) {
    NSMutableData *d = [NSMutableData dataWithLength:8192];
    uint8_t *bits = d.mutableBytes;
    for (unsigned c = 0; c < 65536; c++)
        if ([SET(s) characterIsMember:(unichar)c]) bits[c >> 3] |= (uint8_t)(1 << (c & 7));
    return (__bridge_retained CFDataRef)d;
}
void CFCharacterSetAddCharactersInRange(Set s, CFRange r) { [MUTABLE(s) addCharactersInRange:ns(r)]; }
void CFCharacterSetRemoveCharactersInRange(Set s, CFRange r) { [MUTABLE(s) removeCharactersInRange:ns(r)]; }
void CFCharacterSetAddCharactersInString(Set s, CFStringRef c) { [MUTABLE(s) addCharactersInString:(__bridge NSString *)c]; }
void CFCharacterSetRemoveCharactersInString(Set s, CFStringRef c) { [MUTABLE(s) removeCharactersInString:(__bridge NSString *)c]; }
void CFCharacterSetUnion(Set s, Set other) { [MUTABLE(s) formUnionWithCharacterSet:SET(other)]; }
void CFCharacterSetIntersect(Set s, Set other) { [MUTABLE(s) formIntersectionWithCharacterSet:SET(other)]; }
void CFCharacterSetInvert(Set s) { [MUTABLE(s) invert]; }
