// Colours in archives without keys: IINA keeps its subtitle colours this way.
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static BOOL looks(NSColor *c, double r, double g, double b, double a) {
    c = [c colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    return c && fabs(c.redComponent - r) < 0.01 && fabs(c.greenComponent - g) < 0.01 && fabs(c.blueComponent - b) < 0.01 &&
           fabs(c.alphaComponent - a) < 0.01;
}
static NSData *archive(const char *rest, size_t length) {
    static const char head[] = "\x04\x0bstreamtyped\x81\xe8\x03\x84\x01@\x84\x84\x84\x07NSColor\x00\x84\x84\x08NSObject\x00\x85\x84\x01" "c";
    NSMutableData *d = [NSMutableData dataWithBytes:head length:sizeof head - 1];
    [d appendBytes:rest length:length];
    return d;
}

int main(void) {
    @autoreleasepool {
        NSColor *c = [NSUnarchiver unarchiveObjectWithData:
            [NSArchiver archivedDataWithRootObject:[NSColor colorWithSRGBRed:0.25 green:0.5 blue:1 alpha:0.75]]];
        CHECK(looks(c, 0.25, 0.5, 1, 0.75));
        c = [NSUnarchiver unarchiveObjectWithData:[NSArchiver archivedDataWithRootObject:NSColor.labelColor]];
        CHECK([c isEqual:NSColor.labelColor]);
        /* white, and CMYK red, as a Mac writes them */
        c = [NSUnarchiver unarchiveObjectWithData:archive("\x03\x84\x02" "ff\x01\x01\x86", 8)];
        CHECK(looks(c, 1, 1, 1, 1));
        c = [NSUnarchiver unarchiveObjectWithData:archive("\x05\x84\x05" "fffff\x00\x01\x01\x00\x01\x86", 14)];
        CHECK(looks(c, 1, 0, 0, 1));
        puts("color archive ok");
    }
    return 0;
}
