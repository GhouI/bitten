/* Archived colours, with the keys a nib uses: a system colour by its name, any
 * other as its sRGB components. An archive without keys has the kind of colour
 * and then its parts. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

@implementation NSColor (BittenCoding)
@dynamic type, colorNameComponent;
+ (BOOL)supportsSecureCoding { return YES; }
- (Class)classForCoder { return [NSColor class]; }
+ (NSColor *)_bn_systemColor:(NSString *)name {
    SEL s = [name hasSuffix:@"Color"] ? NSSelectorFromString(name) : NULL;
    if (!s || ![NSColor respondsToSelector:s] || [NSColor methodSignatureForSelector:s].numberOfArguments != 2) return nil;
    return ((NSColor * (*)(id, SEL))[NSColor methodForSelector:s])([NSColor class], s);
}
- (void)_bn_encodeInTurn:(NSCoder *)coder name:(NSString *)name {
    NSColor *c = [self colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: self;
    char kind = name ? 6 : 1;
    [coder encodeValueOfObjCType:"c" at:&kind];
    if (name) {
        [coder encodeObject:@"System"];
        [coder encodeObject:name];
        [coder encodeObject:[NSColor colorWithSRGBRed:c.redComponent green:c.greenComponent blue:c.blueComponent alpha:c.alphaComponent]];
        return;
    }
    float r = (float)c.redComponent, g = (float)c.greenComponent, b = (float)c.blueComponent, a = (float)c.alphaComponent;
    [coder encodeValuesOfObjCTypes:"ffff", &r, &g, &b, &a];
}
+ (NSColor *)_bn_decodeInTurn:(NSCoder *)coder {
    char kind = 0;
    float v[5] = {0};
    [coder decodeValueOfObjCType:"c" at:&kind];
    switch (kind) {
    case 1: case 2:
        [coder decodeValuesOfObjCTypes:"ffff", &v[0], &v[1], &v[2], &v[3]];
        return [NSColor colorWithSRGBRed:v[0] green:v[1] blue:v[2] alpha:v[3]];
    case 3: case 4:
        [coder decodeValuesOfObjCTypes:"ff", &v[0], &v[1]];
        return [NSColor colorWithWhite:v[0] alpha:v[1]];
    case 5:
        [coder decodeValuesOfObjCTypes:"fffff", &v[0], &v[1], &v[2], &v[3], &v[4]];
        return [NSColor colorWithSRGBRed:(1 - v[0]) * (1 - v[3]) green:(1 - v[1]) * (1 - v[3]) blue:(1 - v[2]) * (1 - v[3]) alpha:v[4]];
    case 6: {
        [coder decodeObject];
        NSString *name = [coder decodeObject];
        NSColor *looks = [coder decodeObject];
        return [NSColor _bn_systemColor:name] ?: looks;
    }
    }
    return nil;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    NSString *name = self.type == NSColorTypeCatalog ? self.colorNameComponent : nil;
    if (name && ![[NSColor _bn_systemColor:name] isEqual:self]) name = nil;
    if (!coder.allowsKeyedCoding) {
        [self _bn_encodeInTurn:coder name:name];
        return;
    }
    if (name) {
        [coder encodeInt:6 forKey:@"NSColorSpace"];
        [coder encodeObject:@"System" forKey:@"NSCatalogName"];
        [coder encodeObject:name forKey:@"NSColorName"];
        return;
    }
    NSColor *c = [self colorUsingColorSpace:[NSColorSpace sRGBColorSpace]] ?: self;
    char text[128];
    int n = snprintf(text, sizeof text, "%.10g %.10g %.10g %.10g", c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent);
    [coder encodeInt:1 forKey:@"NSColorSpace"];
    [coder encodeBytes:(const uint8_t *)text length:(NSUInteger)n + 1 forKey:@"NSRGB"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return (id)[NSColor _bn_decodeInTurn:coder];
    if ([coder decodeIntForKey:@"NSColorSpace"] == 6) {
        NSColor *c = [NSColor _bn_systemColor:[coder decodeObjectForKey:@"NSColorName"]] ?: [coder decodeObjectOfClass:[NSColor class] forKey:@"NSColor"];
        return (id)c;
    }
    NSUInteger length = 0;
    double v[4] = {0, 0, 0, 1};
    const uint8_t *rgb = [coder decodeBytesForKey:@"NSRGB" returnedLength:&length];
    BOOL white = !rgb;
    if (white) rgb = [coder decodeBytesForKey:@"NSWhite" returnedLength:&length];
    if (!rgb) return nil;
    NSString *text = [[NSString alloc] initWithBytes:rgb length:length encoding:NSASCIIStringEncoding];
    const char *p = text.UTF8String;
    if (white) v[1] = 1;
    for (int i = 0; p && i < (white ? 2 : 4); i++) {
        char *end = NULL;
        double d = strtod(p, &end);
        if (end == p) break;
        v[i] = d;
        p = end;
    }
    return (id)(white ? [NSColor colorWithWhite:v[0] alpha:v[1]] : [NSColor colorWithSRGBRed:v[0] green:v[1] blue:v[2] alpha:v[3]]);
}
@end
