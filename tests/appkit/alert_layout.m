/* Alerts: the program's icon at the left, the text beside it, and a panel as
 * wide as its buttons and accessory take. Application types have an
 * application's icon. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSWorkspace (FileTypes)
- (NSImage *)iconForFileType:(NSString *)type;
@end

static id first(NSView *v, Class kind) {
    for (NSView *s in v.subviews)
        if ([s isKindOfClass:kind]) return s;
    return nil;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CHECK(NSApp.applicationIconImage);
        CHECK([NSImage imageNamed:NSImageNameApplicationIcon] == NSApp.applicationIconImage);
        NSAlert *alert = [NSAlert new];
        CHECK(alert.icon == NSApp.applicationIconImage);
        alert.messageText = @"An update is available";
        [alert addButtonWithTitle:@"Download"];
        [alert layout];
        NSView *content = alert.window.contentView;
        NSImageView *icon = first(content, [NSImageView class]);
        NSTextField *text = first(content, [NSTextField class]);
        CHECK(icon.image == alert.icon && NSMinX(text.frame) > NSMaxX(icon.frame));
        CGFloat narrow = content.frame.size.width;

        for (NSString *title in @[ @"Skip this version", @"Read the full changelog", @"Remind me tomorrow", @"Cancel" ])
            [alert addButtonWithTitle:title];
        alert.accessoryView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 300, 20)];
        content = alert.window.contentView;
        CHECK(content.frame.size.width > narrow);
        for (NSView *v in content.subviews) CHECK(NSContainsRect(content.bounds, v.frame));
        alert.accessoryView = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 900, 20)];
        content = alert.window.contentView;
        for (NSView *v in content.subviews) CHECK(NSContainsRect(content.bounds, v.frame));

        NSImage *own = [[NSImage alloc] initWithSize:NSMakeSize(8, 8)];
        NSApp.applicationIconImage = own;
        CHECK([NSAlert new].icon == own && [NSImage imageNamed:NSImageNameApplicationIcon] == own);

        NSWorkspace *ws = NSWorkspace.sharedWorkspace;
        NSData *(^look)(NSString *) = ^(NSString *type) {
            NSMutableData *px = [NSMutableData dataWithLength:32 * 32 * 4];
            CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
            CGContextRef c = CGBitmapContextCreate(px.mutableBytes, 32, 32, 8, 128, rgb, kCGImageAlphaPremultipliedLast);
            [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
            [[ws iconForFileType:type] drawInRect:NSMakeRect(0, 0, 32, 32)];
            [NSGraphicsContext setCurrentContext:nil];
            CGContextRelease(c);
            CGColorSpaceRelease(rgb);
            return px;
        };
        CHECK([look(@"com.apple.application") isEqual:look(@"'APPL'")]);
        CHECK(![look(@"com.apple.application") isEqual:look(@"public.data")]);
    }
    puts("alert layout ok");
    return 0;
}
