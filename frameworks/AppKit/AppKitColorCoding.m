/* Archived colours, with the keys a nib uses: a system colour by its name, any
 * other as its sRGB components. */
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
- (void)encodeWithCoder:(NSCoder *)coder {
    NSString *name = self.type == NSColorTypeCatalog ? self.colorNameComponent : nil;
    if (name && [[NSColor _bn_systemColor:name] isEqual:self]) {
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
    if ([coder decodeIntForKey:@"NSColorSpace"] == 6) {
        NSColor *c = [NSColor _bn_systemColor:[coder decodeObjectForKey:@"NSColorName"]] ?: [coder decodeObjectForKey:@"NSColor"];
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
