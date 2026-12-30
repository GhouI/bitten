/* What a screen's and a window's description says, by its documented keys. */
#import <AppKit/AppKit.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); return 1; } } while (0)

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSScreen *screen = NSScreen.mainScreen;
        NSDictionary *d = screen.deviceDescription;
        CHECK(d[NSDeviceIsScreen] && !d[NSDeviceIsPrinter] && [d[NSDeviceBitsPerSample] integerValue] == 8);
        CHECK(NSEqualSizes([d[NSDeviceSize] sizeValue], screen.frame.size) && [d[NSDeviceResolution] sizeValue].width == 72);
        CHECK([d[NSDeviceColorSpaceName] isKindOfClass:[NSString class]] && [d[@"NSScreenNumber"] integerValue] == 1);
    }
    puts("screen description ok");
    return 0;
}
