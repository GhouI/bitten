/* Points, sizes and rectangles in a keyed archive, whole and exact; what is
 * not there reads as zero. */
#import <Foundation/Foundation.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        NSKeyedArchiver *out = [[NSKeyedArchiver alloc] initRequiringSecureCoding:YES];
        [out encodePoint:NSMakePoint(-1.5, 2) forKey:@"point"];
        [out encodeSize:NSMakeSize(30, 0.1) forKey:@"size"];
        [out encodeRect:NSMakeRect(1, -2, 3.25, 4e6) forKey:@"rect"];
        [out finishEncoding];
        NSKeyedUnarchiver *in = [[NSKeyedUnarchiver alloc] initForReadingFromData:out.encodedData error:NULL];
        CHECK(NSEqualPoints([in decodePointForKey:@"point"], NSMakePoint(-1.5, 2)));
        CHECK(NSEqualSizes([in decodeSizeForKey:@"size"], NSMakeSize(30, 0.1)));
        CHECK(NSEqualRects([in decodeRectForKey:@"rect"], NSMakeRect(1, -2, 3.25, 4e6)));
        CHECK([[in decodeObjectOfClass:[NSString class] forKey:@"point"] isEqual:NSStringFromPoint(NSMakePoint(-1.5, 2))]);
        CHECK(NSIsEmptyRect([in decodeRectForKey:@"absent"]) && NSEqualPoints([in decodePointForKey:@"absent"], NSZeroPoint));
    }
    puts("coder geometry ok");
    return 0;
}
