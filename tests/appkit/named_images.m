// The images AppKit has names for: each exists, draws something of its own,
// is a template when its name says so, and has the name it was asked by.
// With SHEET=file.png all of them are drawn there to be looked at.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
enum { S = 32 };

/* The coverage of the image drawn S pixels a side, top row first; how much
 * of it there is; and whether anything in it is coloured. */
static int coverage(NSImage *image, unsigned char *out, BOOL *colored) {
    static unsigned char px[S * S * 4];
    memset(px, 0, sizeof px);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, S, S, 8, S * 4, space, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO];
    [image drawInRect:NSMakeRect(0, 0, S, S)];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(c);
    int ink = 0;
    *colored = NO;
    for (int i = 0; i < S * S; i++) {
        out[i] = px[4 * i + 3];
        ink += out[i] > 100;
        if (abs(px[4 * i] - px[4 * i + 2]) > 20) *colored = YES;
    }
    return ink;
}
static int differ(const unsigned char *a, const unsigned char *b) {
    int n = 0;
    for (int i = 0; i < S * S; i++) n += (a[i] > 100) != (b[i] > 100);
    return n;
}
static NSImage *image(NSImageName name) {
    NSImage *i = [NSImage imageNamed:name];
    if (!i) printf("no %s\n", name.UTF8String);
    CHECK(i);
    return i;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSArray<NSImageName> *templates = @[
            NSImageNameActionTemplate, NSImageNameAddTemplate, NSImageNameBluetoothTemplate, NSImageNameBookmarksTemplate,
            NSImageNameColumnViewTemplate, NSImageNameEnterFullScreenTemplate, NSImageNameExitFullScreenTemplate,
            NSImageNameFlowViewTemplate, NSImageNameFollowLinkFreestandingTemplate, NSImageNameGoBackTemplate,
            NSImageNameGoForwardTemplate, NSImageNameGoLeftTemplate, NSImageNameGoRightTemplate, NSImageNameHomeTemplate,
            NSImageNameIChatTheaterTemplate, NSImageNameIconViewTemplate, NSImageNameInvalidDataFreestandingTemplate,
            NSImageNameLeftFacingTriangleTemplate, NSImageNameListViewTemplate, NSImageNameLockLockedTemplate,
            NSImageNameLockUnlockedTemplate, NSImageNameMenuMixedStateTemplate, NSImageNameMenuOnStateTemplate,
            NSImageNamePathTemplate, NSImageNameQuickLookTemplate, NSImageNameRefreshFreestandingTemplate,
            NSImageNameRefreshTemplate, NSImageNameRemoveTemplate, NSImageNameRevealFreestandingTemplate,
            NSImageNameRightFacingTriangleTemplate, NSImageNameShareTemplate, NSImageNameSlideshowTemplate,
            NSImageNameSmartBadgeTemplate, NSImageNameStopProgressFreestandingTemplate, NSImageNameStopProgressTemplate,
            NSImageNameTouchBarCommunicationVideoTemplate, NSImageNameTouchBarMailTemplate,
            NSImageNameTouchBarNewMessageTemplate, NSImageNameTouchBarListViewTemplate,
        ];
        NSArray<NSImageName> *icons = @[
            NSImageNameAdvanced, NSImageNameApplicationIcon, NSImageNameBonjour, NSImageNameCaution, NSImageNameColorPanel,
            NSImageNameComputer, NSImageNameEveryone, NSImageNameFolder, NSImageNameFolderBurnable, NSImageNameFolderSmart,
            NSImageNameFontPanel, NSImageNameInfo, NSImageNameMobileMe, NSImageNameMultipleDocuments, NSImageNameNetwork,
            NSImageNamePreferencesGeneral, NSImageNameTrashEmpty, NSImageNameTrashFull, NSImageNameUser,
            NSImageNameUserAccounts, NSImageNameUserGroup, NSImageNameUserGuest, NSImageNameStatusAvailable,
            NSImageNameStatusPartiallyAvailable, NSImageNameStatusUnavailable, NSImageNameStatusNone,
        ];
        NSArray<NSImageName> *all = [templates arrayByAddingObjectsFromArray:icons];
        if (getenv("SHEET")) {
            NSImage *sheet = [[NSImage alloc] initWithSize:NSMakeSize(10 * 120, 7 * 100)];
            [sheet lockFocus];
            [NSColor.whiteColor set];
            NSRectFill(NSMakeRect(0, 0, 1200, 700));
            for (NSUInteger i = 0; i < all.count; i++) {
                CGFloat x = i % 10 * 120, y = 600 - i / 10 * 100;
                [image(all[i]) drawInRect:NSMakeRect(x + 28, y + 26, 64, 64)];
                [[all[i] substringFromIndex:2] drawAtPoint:NSMakePoint(x + 4, y + 6)
                                             withAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:8]}];
            }
            [sheet unlockFocus];
            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithData:sheet.TIFFRepresentation];
            [[rep representationUsingType:4 /* PNG */ properties:@{}] writeToFile:@(getenv("SHEET")) atomically:NO];
        }

        static unsigned char seen[80][S * S];
        for (NSUInteger i = 0; i < all.count; i++) {
            NSImage *one = image(all[i]);
            BOOL template = i < templates.count, colored;
            CHECK([all[i] hasPrefix:@"NS"] && one.isTemplate == template);
            if (all[i] != NSImageNameApplicationIcon) CHECK([one.name isEqualToString:all[i]] && one == image(all[i]));
            CHECK(one.size.width > 0 && one.size.width == one.size.height);
            int ink = coverage(one, seen[i], &colored);
            if (all[i] == NSImageNameStatusNone) continue;
            if (ink < 20 || (template && colored)) printf("%s: %d pixels%s\n", all[i].UTF8String, ink, colored ? ", coloured" : "");
            CHECK(ink >= 20 && !(template && colored));
        }

        /* Which way things face, and what tells one from another. */
#define SEEN(name) seen[[all indexOfObject:name]]
        unsigned char *left = SEEN(NSImageNameLeftFacingTriangleTemplate), *right = SEEN(NSImageNameRightFacingTriangleTemplate);
        int mirrored = 0;
        for (int y = 0; y < S; y++)
            for (int x = 0; x < S; x++) mirrored += (left[y * S + x] > 100) != (right[y * S + S - 1 - x] > 100);
        CHECK(differ(left, right) > 60 && mirrored < 30);
        CHECK(right[16 * S + 8] == 0 && right[16 * S + 12] > 200 && right[7 * S + 23] == 0);
        CHECK(SEEN(NSImageNameMenuMixedStateTemplate)[16 * S + 16] > 200 && SEEN(NSImageNameMenuMixedStateTemplate)[4 * S + 16] == 0);
        unsigned char *views[] = {SEEN(NSImageNameListViewTemplate), SEEN(NSImageNameIconViewTemplate), SEEN(NSImageNameColumnViewTemplate),
                                  SEEN(NSImageNameFlowViewTemplate)};
        for (int i = 0; i < 4; i++)
            for (int j = 0; j < i; j++) CHECK(differ(views[i], views[j]) > 60);
        CHECK(differ(SEEN(NSImageNameTrashEmpty), SEEN(NSImageNameTrashFull)) > 20);
        CHECK(differ(SEEN(NSImageNameLockLockedTemplate), SEEN(NSImageNameLockUnlockedTemplate)) > 5);

        /* The lights are the size of small text and of different colours. */
        CHECK(NSEqualSizes(image(NSImageNameStatusAvailable).size, NSMakeSize(16, 16)));
        NSColor *(^middle)(NSImageName) = ^(NSImageName name) {
            NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithData:image(name).TIFFRepresentation];
            return [[rep colorAtX:8 y:8] colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        };
        NSColor *green = middle(NSImageNameStatusAvailable), *red = middle(NSImageNameStatusUnavailable), *yellow = middle(NSImageNameStatusPartiallyAvailable);
        CHECK(green.greenComponent > green.redComponent + 0.2 && red.redComponent > red.greenComponent + 0.2);
        CHECK(yellow.redComponent > 0.8 && yellow.greenComponent > 0.6 && yellow.blueComponent < 0.4);
        CHECK(middle(NSImageNameStatusNone).alphaComponent < 0.6);

        /* A program's own image of that name comes first; other names have none. */
        NSImage *own = [[NSImage alloc] initWithSize:NSMakeSize(3, 3)];
        CHECK([own setName:NSImageNameHomeTemplate] && image(NSImageNameHomeTemplate) == own);
        CHECK(![NSImage imageNamed:@"NSNoSuchTemplate"] && ![NSImage imageNamed:@"ListViewTemplate"]);
    }
    puts("named images ok");
    return 0;
}
