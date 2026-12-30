/* Attributed strings in archives, as macOS writes them: the characters, then
 * for each run its length and which of the attribute dictionaries it has. A
 * keyed archive packs the runs into bytes and leaves them out when there is
 * one; a stream has each dictionary after the first run that uses it. */
#import <Foundation/Foundation.h>
#import "FoundationInternal.h"
#import <objc/runtime.h>

static void put_number(NSMutableData *to, NSUInteger n) {
    do {
        uint8_t byte = (n & 0x7f) | (n > 0x7f ? 0x80 : 0);
        [to appendBytes:&byte length:1];
    } while (n >>= 7);
}
static BOOL take_number(const uint8_t **p, const uint8_t *end, NSUInteger *n) {
    *n = 0;
    for (unsigned shift = 0; *p < end && shift < 63; shift += 7) {
        uint8_t byte = *(*p)++;
        *n |= (NSUInteger)(byte & 0x7f) << shift;
        if (!(byte & 0x80)) return YES;
    }
    return NO;
}
static void give(NSMutableAttributedString *s, NSUInteger at, NSUInteger length, id attributes) {
    if ([attributes isKindOfClass:[NSDictionary class]]) [s setAttributes:attributes range:NSMakeRange(at, length)];
}
static void read_keyed(NSMutableAttributedString *s, NSCoder *coder) {
    NSArray *names = @[ @"NSDictionary", @"NSArray", @"NSAttributedString", @"NSColor", @"NSCursor", @"NSFont", @"NSGlyphInfo", @"NSNull",
                        @"NSOrthography", @"NSParagraphStyle", @"NSPresentationIntent", @"NSShadow", @"NSTextAttachment", @"NSURL", @"NSValue" ];
    id attributes = [coder decodeObjectOfClasses:BNClassesToDecode(coder, names) forKey:@"NSAttributes"];
    if (![attributes isKindOfClass:[NSArray class]]) {
        give(s, 0, s.length, attributes);
        return;
    }
    id info = [coder decodeObjectForKey:@"NSAttributeInfo"];
    if (![info isKindOfClass:[NSData class]]) {
        NSUInteger size = 0;
        const uint8_t *bytes = [coder decodeBytesForKey:@"NSAttributeInfo" returnedLength:&size];
        info = [NSData dataWithBytes:bytes length:size];
    }
    const uint8_t *p = [info bytes], *end = p + [info length];
    for (NSUInteger at = 0, length, which; at < s.length && take_number(&p, end, &length) && take_number(&p, end, &which); at += length) {
        length = MIN(length, s.length - at);
        if (!length) break;
        if (which < [attributes count]) give(s, at, length, attributes[which]);
    }
}
static void read_stream(NSMutableAttributedString *s, NSCoder *coder) {
    NSMutableArray *attributes = [NSMutableArray array];
    for (NSUInteger at = 0; at < s.length;) {
        int which = 0;
        unsigned length = 0;
        [coder decodeValuesOfObjCTypes:"iI", &which, &length];
        if (which == (int)attributes.count + 1) [attributes addObject:[coder decodeObject] ?: @{}];
        if (which < 1 || which > (int)attributes.count || !length || length > s.length - at)
            [NSException raise:NSInconsistentArchiveException format:@"*** -[NSAttributedString initWithCoder:]: a run is out of bounds"];
        give(s, at, length, attributes[(NSUInteger)which - 1]);
        at += length;
    }
}

@implementation NSAttributedString (Coding)
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder {
    Class c = object_getClass(self);
    if (c != objc_getClass("__NSCFAttributedString")) return [self class];
    return [self copy] == self ? [NSAttributedString class] : [NSMutableAttributedString class]; /* what cannot change is its own copy */
}
- (void)encodeWithCoder:(NSCoder *)coder {
    BOOL keyed = coder.allowsKeyedCoding;
    NSString *string = self.string;
    if (keyed) [coder encodeObject:string forKey:@"NSString"];
    else [coder encodeObject:string];
    NSMutableArray<NSDictionary *> *attributes = [NSMutableArray array];
    NSMutableData *runs = [NSMutableData data];
    for (NSUInteger at = 0; at < string.length;) {
        NSRange range;
        NSDictionary *these = [self attributesAtIndex:at longestEffectiveRange:&range inRange:NSMakeRange(0, string.length)];
        NSUInteger which = [attributes indexOfObject:these], length = NSMaxRange(range) - at;
        BOOL new = which == NSNotFound;
        if (new) {
            which = attributes.count;
            [attributes addObject:these];
        }
        if (keyed) {
            put_number(runs, length);
            put_number(runs, which);
        } else {
            int number = (int)which + 1;
            unsigned size = (unsigned)length;
            [coder encodeValuesOfObjCTypes:"iI", &number, &size];
            if (new) [coder encodeObject:these];
        }
        at += length;
    }
    if (!keyed) return;
    if (attributes.count > 1) {
        [coder encodeObject:attributes forKey:@"NSAttributes"];
        [coder encodeObject:runs forKey:@"NSAttributeInfo"];
    } else if (attributes.count) [coder encodeObject:attributes[0] forKey:@"NSAttributes"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    BOOL keyed = coder.allowsKeyedCoding;
    id string = keyed ? [coder decodeObjectForKey:@"NSString"] : [coder decodeObject];
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:[string isKindOfClass:[NSString class]] ? string : @""];
    keyed ? read_keyed(s, coder) : read_stream(s, coder);
    return [self initWithAttributedString:s];
}
@end
