#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        for (NSString *name in @[NSImageNameTouchBarEnterFullScreenTemplate,
                                NSImageNameTouchBarExitFullScreenTemplate,
                                NSImageNameTouchBarRecordStopTemplate, @"NSTouchBarPlayTemplate"]) {
            NSImage *image = [NSImage imageNamed:name];
            CHECK(image && image.isTemplate && image.size.width > 0);
            CHECK(image == [NSImage imageNamed:name]);
        }
    }
    return 0;
}
