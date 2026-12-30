/* The images AppKit itself has names for: icons in colour and template
 * shapes. Apple's artwork is not ours to ship, so each is drawn here to be
 * what its documentation says it is. Templates that are also a system symbol
 * are drawn as the symbol. */
#include <math.h>
#import "AppKitImagePrivate.h"

#define NAME(n) NSImageName const NSImageName##n = @"NS" #n;
NAME(ActionTemplate) NAME(BluetoothTemplate) NAME(Bonjour) NAME(BookmarksTemplate) NAME(Caution) NAME(ColumnViewTemplate)
NAME(EnterFullScreenTemplate) NAME(Everyone) NAME(ExitFullScreenTemplate) NAME(FlowViewTemplate) NAME(Folder)
NAME(FolderBurnable) NAME(FolderSmart) NAME(FollowLinkFreestandingTemplate) NAME(FontPanel) NAME(GoBackTemplate)
NAME(GoForwardTemplate) NAME(GoLeftTemplate) NAME(GoRightTemplate) NAME(HomeTemplate) NAME(IChatTheaterTemplate)
NAME(IconViewTemplate) NAME(InvalidDataFreestandingTemplate) NAME(LeftFacingTriangleTemplate) NAME(ListViewTemplate)
NAME(LockLockedTemplate) NAME(LockUnlockedTemplate) NAME(MenuMixedStateTemplate) NAME(MenuOnStateTemplate) NAME(MobileMe)
NAME(MultipleDocuments) NAME(PathTemplate) NAME(QuickLookTemplate) NAME(RefreshFreestandingTemplate) NAME(RefreshTemplate)
NAME(RevealFreestandingTemplate) NAME(RightFacingTriangleTemplate) NAME(ShareTemplate) NAME(SlideshowTemplate)
NAME(SmartBadgeTemplate) NAME(StatusAvailable) NAME(StatusNone) NAME(StatusPartiallyAvailable) NAME(StatusUnavailable)
NAME(StopProgressFreestandingTemplate) NAME(StopProgressTemplate) NAME(TrashEmpty) NAME(TrashFull) NAME(User)
NAME(UserAccounts) NAME(UserGuest) NAME(TouchBarColorPickerFont) NAME(TouchBarColorPickerStroke)
NAME(TouchBarCommunicationVideoTemplate) NAME(TouchBarMailTemplate) NAME(TouchBarNewMessageTemplate)

/* ---- drawing, in a square of 32 units, y running up ---- */

typedef void (^Draw)(CGFloat u);
static NSColor *grey(CGFloat w) { return [NSColor colorWithSRGBRed:w green:w blue:w alpha:1]; }
static NSColor *rgb(CGFloat r, CGFloat g, CGFloat b) { return [NSColor colorWithSRGBRed:r green:g blue:b alpha:1]; }
static NSImage *drawn(CGFloat side, BOOL template, Draw draw) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(side, side) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [NSColor.blackColor set];
        draw(r.size.width / 32);
        return YES;
    }];
    image.template = template;
    return image;
}
static void box(CGFloat u, CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat radius) {
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x * u, y * u, w * u, h * u) xRadius:radius * u yRadius:radius * u] fill];
}
static void frame(CGFloat u, CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat radius, CGFloat line) {
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x * u, y * u, w * u, h * u) xRadius:radius * u yRadius:radius * u];
    p.lineWidth = line * u;
    [p stroke];
}
static NSBezierPath *oval(CGFloat u, CGFloat x, CGFloat y, CGFloat r) {
    return [NSBezierPath bezierPathWithOvalInRect:NSMakeRect((x - r) * u, (y - r) * u, 2 * r * u, 2 * r * u)];
}
static void disc(CGFloat u, CGFloat x, CGFloat y, CGFloat r) { [oval(u, x, y, r) fill]; }
static void ring(CGFloat u, CGFloat x, CGFloat y, CGFloat r, CGFloat line) {
    NSBezierPath *p = oval(u, x, y, r);
    p.lineWidth = line * u;
    [p stroke];
}
/* Through the points: filled, or with a line width stroked. */
static void shape(CGFloat u, CGFloat line, int count, const CGFloat *xy) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    for (int i = 0; i < count; i++) {
        NSPoint at = NSMakePoint(xy[2 * i] * u, xy[2 * i + 1] * u);
        i ? [p lineToPoint:at] : [p moveToPoint:at];
    }
    if (line > 0) {
        p.lineWidth = line * u;
        p.lineCapStyle = NSLineCapStyleRound;
        p.lineJoinStyle = NSLineJoinStyleRound;
        [p stroke];
    } else {
        [p closePath];
        [p fill];
    }
}
#define SHAPE(u, line, ...) do { const CGFloat xy_[] = {__VA_ARGS__}; shape(u, line, sizeof xy_ / sizeof *xy_ / 2, xy_); } while (0)
/* Letters, as high as `size` units, with their middle at x and their feet at y. */
static void letters(CGFloat u, NSString *s, CGFloat size, CGFloat x, CGFloat y, NSColor *color) {
    NSDictionary *look = @{NSFontAttributeName : [NSFont boldSystemFontOfSize:size * u], NSForegroundColorAttributeName : color};
    [s drawAtPoint:NSMakePoint(x * u - [s sizeWithAttributes:look].width / 2, y * u) withAttributes:look];
}

/* ---- icons ---- */

static void folder(CGFloat u) {
    [rgb(0.27, 0.62, 0.86) setFill];
    box(u, 2, 14, 13, 13, 2);
    box(u, 2, 5, 28, 19, 2);
    [rgb(0.46, 0.78, 0.96) setFill];
    box(u, 2, 5, 28, 16.5, 2);
}
/* Head and shoulders, with the shoulders' foot at y. */
static void person(CGFloat u, CGFloat x, CGFloat y, CGFloat scale, NSColor *color) {
    [color setFill];
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(NSMakeRect((x - 9 * scale) * u, y * u, 18 * scale * u, 30 * scale * u));
    disc(u, x, y + 1 * scale, 9 * scale);
    [NSGraphicsContext restoreGraphicsState];
    disc(u, x, y + 15.5 * scale, 5.2 * scale);
}
static void sheet(CGFloat u, CGFloat x, CGFloat y) {
    [grey(0.62) setStroke];
    [NSColor.whiteColor setFill];
    box(u, x, y, 17, 22, 1);
    frame(u, x, y, 17, 22, 1, 1);
    [grey(0.78) setFill];
    for (int i = 0; i < 4; i++) box(u, x + 3, y + 4 + 4 * i, i == 3 ? 7 : 11, 1.4, 0);
}
static void bin(CGFloat u, BOOL full) {
    if (full) {
        [grey(0.97) setFill];
        [grey(0.6) setStroke];
        for (int i = 0; i < 3; i++) {
            CGFloat x = 9.5 + 6.5 * i, y = i == 1 ? 25 : 23.5;
            disc(u, x, y, 4);
            ring(u, x, y, 4, 0.8);
        }
    }
    [grey(0.86) setFill];
    SHAPE(u, 0, 6, 24, 26, 24, 24, 3, 8, 3);
    [grey(0.55) setStroke];
    SHAPE(u, 1.2, 6, 24, 8, 3, 24, 3, 26, 24);
    for (int i = 0; i < 4; i++) SHAPE(u, 0.9, 10.2 + 3.9 * i, 22.5, 11 + 3.35 * i, 4.5);
    [grey(0.7) setFill];
    box(u, 4.5, 22.8, 23, 2.6, 1.3);
}
static void globe(CGFloat u, NSColor *sea) {
    [sea setFill];
    disc(u, 16, 16, 13.5);
    [NSColor.whiteColor setStroke];
    [NSGraphicsContext saveGraphicsState];
    [oval(u, 16, 16, 13.5) addClip];
    for (int i = -1; i <= 1; i++) SHAPE(u, 1.1, 2, 16 + 7 * i, 30, 16 + 7 * i);
    SHAPE(u, 1.1, 16, 2, 16, 30);
    NSBezierPath *side = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(9.5 * u, 2.5 * u, 13 * u, 27 * u)];
    side.lineWidth = 1.1 * u;
    [side stroke];
    [NSGraphicsContext restoreGraphicsState];
}
static void gear(CGFloat u, NSColor *color, NSColor *middle) {
    [color setFill];
    NSBezierPath *p = [NSBezierPath bezierPath];
    for (int i = 0; i < 40; i++) {
        CGFloat a = i * M_PI / 20, r = i % 4 < 2 ? 14 : 11;
        NSPoint at = NSMakePoint((16 + r * cos(a)) * u, (16 + r * sin(a)) * u);
        i ? [p lineToPoint:at] : [p moveToPoint:at];
    }
    [p closePath];
    [p fill];
    [middle setFill];
    disc(u, 16, 16, 5);
}

static NSDictionary<NSString *, Draw> *icons(void) {
    static NSDictionary *all;
    if (all) return all;
    NSColor *blue = rgb(0.2, 0.48, 0.9), *skin = grey(0.5);
    all = @{
        NSImageNameFolder : ^(CGFloat u) { folder(u); },
        NSImageNameFolderBurnable : ^(CGFloat u) {
            folder(u);
            NSBezierPath *hazard = [NSBezierPath bezierPath];
            for (int i = 0; i < 3; i++) {
                CGFloat a = i * 120 + 90;
                [hazard moveToPoint:NSMakePoint(16 * u, 13 * u)];
                [hazard appendBezierPathWithArcWithCenter:NSMakePoint(16 * u, 13 * u) radius:6.5 * u startAngle:a - 30 endAngle:a + 30];
                [hazard closePath];
            }
            [rgb(0.1, 0.35, 0.55) set];
            [hazard fill];
            ring(u, 16, 13, 6.5, 0.8);
        },
        NSImageNameFolderSmart : ^(CGFloat u) {
            folder(u);
            [rgb(0.45, 0.35, 0.75) setFill];
            gear(u * 0.5, rgb(0.45, 0.35, 0.75), rgb(0.46, 0.78, 0.96));
        },
        NSImageNameTrashEmpty : ^(CGFloat u) { bin(u, NO); },
        NSImageNameTrashFull : ^(CGFloat u) { bin(u, YES); },
        NSImageNameMultipleDocuments : ^(CGFloat u) {
            sheet(u, 11, 7);
            sheet(u, 7.5, 4.5);
            sheet(u, 4, 2);
        },
        NSImageNameComputer : ^(CGFloat u) {
            [grey(0.75) setFill];
            SHAPE(u, 0, 12, 8, 20, 8, 21, 3, 11, 3);
            box(u, 8, 2, 16, 1.8, 0.9);
            [grey(0.82) setFill];
            box(u, 2, 7.5, 28, 21, 2);
            [blue setFill];
            box(u, 3.5, 11.5, 25, 15.5, 0.8);
        },
        NSImageNameNetwork : ^(CGFloat u) { globe(u, blue); },
        NSImageNameMobileMe : ^(CGFloat u) {
            [rgb(0.45, 0.65, 0.9) setFill];
            disc(u, 9, 13, 6);
            disc(u, 17, 17.5, 8);
            disc(u, 24.5, 13, 5);
            box(u, 9, 7, 15.5, 8, 0);
        },
        NSImageNameBonjour : ^(CGFloat u) {
            [blue set];
            disc(u, 16, 16, 3);
            for (int i = 1; i <= 3; i++) ring(u, 16, 16, 3 + 3.6 * i, 1.7);
        },
        NSImageNameUser : ^(CGFloat u) { person(u, 16, 3, 1.25, skin); },
        NSImageNameUserGuest : ^(CGFloat u) {
            person(u, 16, 3, 1.25, grey(0.72));
            letters(u, @"?", 11, 16, 2, NSColor.whiteColor);
        },
        NSImageNameUserGroup : ^(CGFloat u) {
            person(u, 22, 6, 0.95, grey(0.68));
            person(u, 11.5, 4, 1.1, skin);
        },
        NSImageNameUserAccounts : ^(CGFloat u) {
            person(u, 22, 6, 0.95, rgb(0.55, 0.72, 0.95));
            person(u, 11.5, 4, 1.1, blue);
        },
        NSImageNameEveryone : ^(CGFloat u) {
            person(u, 6.5, 9, 0.75, grey(0.75));
            person(u, 25.5, 9, 0.75, grey(0.75));
            person(u, 16, 4, 1.05, skin);
        },
        NSImageNamePreferencesGeneral : ^(CGFloat u) {
            [grey(0.8) setFill];
            box(u, 2, 3, 28, 26, 4);
            for (int i = 0; i < 3; i++) {
                [grey(0.55) setFill];
                box(u, 6, 23 - 7 * i, 20, 1.6, 0.8);
                [blue setFill];
                disc(u, (CGFloat[]){11, 21, 14}[i], 23.8 - 7 * i, 2.6);
            }
        },
        NSImageNameAdvanced : ^(CGFloat u) { gear(u, grey(0.55), grey(0.9)); },
        NSImageNameInfo : ^(CGFloat u) {
            [blue setFill];
            disc(u, 16, 16, 14);
            [NSColor.whiteColor setFill];
            disc(u, 16, 23, 2.2);
            box(u, 14.2, 7.5, 3.6, 11.5, 1);
        },
        NSImageNameCaution : ^(CGFloat u) {
            [rgb(1, 0.8, 0.1) set];
            SHAPE(u, 0, 16, 28, 30, 4, 2, 4);
            SHAPE(u, 2.5, 16, 28, 30, 4, 2, 4, 16, 28);
            [grey(0.12) setFill];
            box(u, 14.4, 12, 3.2, 10, 1.6);
            disc(u, 16, 8, 1.9);
        },
        NSImageNameFontPanel : ^(CGFloat u) {
            [NSColor.whiteColor setFill];
            [grey(0.65) setStroke];
            box(u, 2.5, 2.5, 27, 27, 4);
            frame(u, 2.5, 2.5, 27, 27, 4, 1);
            letters(u, @"A", 17, 12, 6, grey(0.2));
            letters(u, @"a", 13, 22.5, 7, blue);
        },
        NSImageNameColorPanel : ^(CGFloat u) {
            for (int i = 0; i < 36; i++) {
                NSBezierPath *slice = [NSBezierPath bezierPath];
                [slice moveToPoint:NSMakePoint(16 * u, 16 * u)];
                [slice appendBezierPathWithArcWithCenter:NSMakePoint(16 * u, 16 * u) radius:14 * u startAngle:i * 10 endAngle:i * 10 + 10.8];
                [slice closePath];
                [[NSColor colorWithDeviceHue:i / 36.0 saturation:0.85 brightness:0.95 alpha:1] setFill];
                [slice fill];
            }
            [NSColor.whiteColor setFill];
            disc(u, 16, 16, 4);
        },
        NSImageNameTouchBarColorPickerFont : ^(CGFloat u) {
            letters(u, @"A", 21, 16, 7, NSColor.blackColor);
            [rgb(0.9, 0.25, 0.2) setFill];
            box(u, 5, 2, 22, 4, 1);
        },
        NSImageNameTouchBarColorPickerStroke : ^(CGFloat u) {
            [rgb(0.9, 0.25, 0.2) setStroke];
            frame(u, 5, 5, 22, 22, 2, 4.5);
        },
    };
    return all;
}

/* ---- status lights, 16 points a side ---- */

static NSImage *light(NSString *name) {
    NSDictionary<NSString *, NSColor *> *colors = @{NSImageNameStatusAvailable : rgb(0.25, 0.78, 0.3),
        NSImageNameStatusPartiallyAvailable : rgb(1, 0.76, 0.15), NSImageNameStatusUnavailable : rgb(0.95, 0.3, 0.26),
        NSImageNameStatusNone : [NSColor colorWithSRGBRed:0.6 green:0.6 blue:0.6 alpha:0.35]};
    NSColor *color = colors[name];
    if (!color) return nil;
    return drawn(16, NO, ^(CGFloat u) {
        [color setFill];
        disc(u, 16, 16, 11);
        [[NSColor colorWithSRGBRed:0 green:0 blue:0 alpha:0.25] setStroke];
        ring(u, 16, 16, 10.5, 1.2);
    });
}

/* ---- templates no symbol stands for ---- */

static NSDictionary<NSString *, Draw> *shapes(void) {
    static NSDictionary *all;
    if (all) return all;
    all = @{
        NSImageNameListViewTemplate : ^(CGFloat u) {
            for (int i = 0; i < 4; i++) box(u, 4, 6 + 6 * i, 24, 2.6, 0.5);
        },
        NSImageNameIconViewTemplate : ^(CGFloat u) {
            for (int i = 0; i < 4; i++) frame(u, i % 2 ? 18.5 : 5, i / 2 ? 18.5 : 5, 8.5, 8.5, 1.5, 2.4);
        },
        NSImageNameColumnViewTemplate : ^(CGFloat u) {
            frame(u, 4, 6, 24, 20, 2, 2.4);
            box(u, 11, 6, 2.2, 20, 0);
            box(u, 19, 6, 2.2, 20, 0);
        },
        NSImageNameFlowViewTemplate : ^(CGFloat u) {
            frame(u, 10, 8, 12, 16, 1.5, 2.4);
            box(u, 5, 10, 2.4, 12, 0.6);
            box(u, 24.6, 10, 2.4, 12, 0.6);
            box(u, 1, 12, 2, 8, 0.6);
            box(u, 29, 12, 2, 8, 0.6);
        },
        NSImageNameRightFacingTriangleTemplate : ^(CGFloat u) { SHAPE(u, 0, 9, 5, 9, 27, 25, 16); },
        NSImageNameLeftFacingTriangleTemplate : ^(CGFloat u) { SHAPE(u, 0, 23, 5, 23, 27, 7, 16); },
        NSImageNameMenuOnStateTemplate : ^(CGFloat u) { SHAPE(u, 4, 6, 15, 13, 7, 26, 26); },
        NSImageNameMenuMixedStateTemplate : ^(CGFloat u) { box(u, 6, 14, 20, 4, 1); },
        NSImageNamePathTemplate : ^(CGFloat u) { /* folders one inside the other */
            box(u, 3, 23, 10, 6, 1);
            box(u, 11, 13, 10, 6, 1);
            box(u, 19, 3, 10, 6, 1);
            SHAPE(u, 1.8, 6, 22, 6, 16, 10, 16);
            SHAPE(u, 1.8, 14, 12, 14, 6, 18, 6);
        },
        NSImageNameSmartBadgeTemplate : ^(CGFloat u) {
            NSBezierPath *teeth = [NSBezierPath bezierPath];
            for (int i = 0; i < 40; i++) {
                CGFloat a = i * M_PI / 20, r = i % 4 < 2 ? 14 : 11;
                NSPoint at = NSMakePoint((16 + r * cos(a)) * u, (16 + r * sin(a)) * u);
                i ? [teeth lineToPoint:at] : [teeth moveToPoint:at];
            }
            [teeth closePath];
            [teeth appendBezierPath:oval(u, 16, 16, 4.5)];
            teeth.windingRule = NSWindingRuleEvenOdd;
            [teeth fill];
        },
        NSImageNameBluetoothTemplate : ^(CGFloat u) { SHAPE(u, 2.6, 8, 10, 24, 22, 16, 29, 16, 3, 24, 10, 8, 22); },
        NSImageNameBookmarksTemplate : ^(CGFloat u) { /* an open book */
            for (int side = -1; side <= 1; side += 2) {
                SHAPE(u, 2.2, 16, 24, 16 + 6 * side, 26, 16 + 13 * side, 25, 16 + 13 * side, 8, 16 + 6 * side, 9, 16, 6.5, 16, 24);
            }
        },
        NSImageNameIChatTheaterTemplate : ^(CGFloat u) { /* a screen on its stand, playing */
            frame(u, 3, 10, 26, 18, 2, 2.4);
            box(u, 10, 3.5, 12, 2.6, 1);
            box(u, 14.7, 5, 2.6, 5, 0);
            SHAPE(u, 0, 13, 14.5, 13, 23.5, 21, 19);
        },
        NSImageNameSlideshowTemplate : ^(CGFloat u) {
            frame(u, 3, 6, 26, 20, 2, 2.4);
            SHAPE(u, 0, 12.5, 10.5, 12.5, 21.5, 21.5, 16);
        },
        NSImageNameTouchBarCommunicationVideoTemplate : ^(CGFloat u) {
            box(u, 2, 8, 19, 16, 3);
            SHAPE(u, 0, 22.5, 14, 22.5, 18, 30, 23, 30, 9);
        },
        NSImageNameTouchBarMailTemplate : ^(CGFloat u) {
            frame(u, 3, 7, 26, 18, 2, 2.2);
            SHAPE(u, 2.2, 4, 24, 16, 14, 28, 24);
        },
        NSImageNameTouchBarNewMessageTemplate : ^(CGFloat u) {
            box(u, 3, 9, 26, 18, 7);
            SHAPE(u, 0, 7, 12, 15, 12, 6, 4);
        },
    };
    return all;
}

/* ---- templates that are a symbol ---- */

static NSString *symbol_for(NSString *name) {
    static NSDictionary<NSString *, NSString *> *all;
    if (!all)
        all = @{
            @"NSActionTemplate" : @"gearshape",
            @"NSAddTemplate" : @"plus",
            @"NSEnterFullScreenTemplate" : @"arrow.up.left.and.arrow.down.right",
            @"NSExitFullScreenTemplate" : @"arrow.down.right.and.arrow.up.left",
            @"NSFollowLinkFreestandingTemplate" : @"arrow.right.circle",
            @"NSGoBackTemplate" : @"chevron.left",
            @"NSGoForwardTemplate" : @"chevron.right",
            @"NSGoLeftTemplate" : @"chevron.left",
            @"NSGoRightTemplate" : @"chevron.right",
            @"NSHomeTemplate" : @"house",
            @"NSInvalidDataFreestandingTemplate" : @"exclamationmark.circle",
            @"NSLockLockedTemplate" : @"lock.fill",
            @"NSLockUnlockedTemplate" : @"lock.open",
            @"NSQuickLookTemplate" : @"eye",
            @"NSRefreshFreestandingTemplate" : @"arrow.clockwise",
            @"NSRefreshTemplate" : @"arrow.clockwise",
            @"NSRemoveTemplate" : @"minus",
            @"NSRevealFreestandingTemplate" : @"magnifyingglass",
            @"NSSecurity" : @"lock.fill",
            @"NSShareTemplate" : @"square.and.arrow.up",
            @"NSStopProgressFreestandingTemplate" : @"xmark.circle",
            @"NSStopProgressTemplate" : @"xmark",
            @"NSTouchBarAddDetailTemplate" : @"plus.circle",
            @"NSTouchBarAddTemplate" : @"plus",
            @"NSTouchBarAlarmTemplate" : @"clock",
            @"NSTouchBarAudioInputMuteTemplate" : @"speaker.slash",
            @"NSTouchBarAudioInputTemplate" : @"speaker",
            @"NSTouchBarAudioOutputMuteTemplate" : @"speaker.slash",
            @"NSTouchBarAudioOutputVolumeHighTemplate" : @"speaker.wave.3",
            @"NSTouchBarAudioOutputVolumeLowTemplate" : @"speaker.wave.1",
            @"NSTouchBarAudioOutputVolumeMediumTemplate" : @"speaker.wave.2",
            @"NSTouchBarAudioOutputVolumeOffTemplate" : @"speaker.slash",
            @"NSTouchBarBookmarksTemplate" : @"star",
            @"NSTouchBarColorPickerFill" : @"square.fill",
            @"NSTouchBarCommunicationAudioTemplate" : @"speaker",
            @"NSTouchBarComposeTemplate" : @"square.and.pencil",
            @"NSTouchBarDeleteTemplate" : @"trash",
            @"NSTouchBarDownloadTemplate" : @"arrow.down.circle",
            @"NSTouchBarEnterFullScreenTemplate" : @"arrow.up.left.and.arrow.down.right",
            @"NSTouchBarExitFullScreenTemplate" : @"arrow.down.right.and.arrow.up.left",
            @"NSTouchBarFastForwardTemplate" : @"forward.fill",
            @"NSTouchBarFolderCopyToTemplate" : @"folder",
            @"NSTouchBarFolderMoveToTemplate" : @"folder",
            @"NSTouchBarFolderTemplate" : @"folder",
            @"NSTouchBarGetInfoTemplate" : @"info.circle",
            @"NSTouchBarGoBackTemplate" : @"chevron.left",
            @"NSTouchBarGoDownTemplate" : @"chevron.down",
            @"NSTouchBarGoForwardTemplate" : @"chevron.right",
            @"NSTouchBarGoUpTemplate" : @"chevron.up",
            @"NSTouchBarHistoryTemplate" : @"clock",
            @"NSTouchBarIconViewTemplate" : @"square.grid.2x2",
            @"NSTouchBarListViewTemplate" : @"list.bullet",
            @"NSTouchBarNewFolderTemplate" : @"folder",
            @"NSTouchBarOpenInBrowserTemplate" : @"arrow.up.right",
            @"NSTouchBarPauseTemplate" : @"pause.fill",
            @"NSTouchBarPlayPauseTemplate" : @"play.fill",
            @"NSTouchBarPlayTemplate" : @"play.fill",
            @"NSTouchBarPlayheadTemplate" : @"play.fill",
            @"NSTouchBarQuickLookTemplate" : @"eye",
            @"NSTouchBarRecordStartTemplate" : @"circle.fill",
            @"NSTouchBarRecordStopTemplate" : @"stop.fill",
            @"NSTouchBarRefreshTemplate" : @"arrow.clockwise",
            @"NSTouchBarRewindTemplate" : @"backward.fill",
            @"NSTouchBarRotateLeftTemplate" : @"arrow.counterclockwise",
            @"NSTouchBarRotateRightTemplate" : @"arrow.clockwise",
            @"NSTouchBarSearchTemplate" : @"magnifyingglass",
            @"NSTouchBarShareTemplate" : @"square.and.arrow.up",
            @"NSTouchBarSidebarTemplate" : @"sidebar.left",
            @"NSTouchBarSkipAhead15SecondsTemplate" : @"arrow.clockwise",
            @"NSTouchBarSkipAhead30SecondsTemplate" : @"arrow.clockwise",
            @"NSTouchBarSkipAheadTemplate" : @"forward.end.fill",
            @"NSTouchBarSkipBack15SecondsTemplate" : @"arrow.counterclockwise",
            @"NSTouchBarSkipBack30SecondsTemplate" : @"arrow.counterclockwise",
            @"NSTouchBarSkipBackTemplate" : @"backward.end.fill",
            @"NSTouchBarSkipToEndTemplate" : @"forward.end.fill",
            @"NSTouchBarSkipToStartTemplate" : @"backward.end.fill",
            @"NSTouchBarSlideshowTemplate" : @"play.rectangle",
            @"NSTouchBarTagIconTemplate" : @"tag",
            @"NSTouchBarTextBoldTemplate" : @"bold",
            @"NSTouchBarTextBoxTemplate" : @"textformat",
            @"NSTouchBarTextCenterAlignTemplate" : @"text.aligncenter",
            @"NSTouchBarTextItalicTemplate" : @"italic",
            @"NSTouchBarTextJustifiedAlignTemplate" : @"text.justify",
            @"NSTouchBarTextLeftAlignTemplate" : @"text.alignleft",
            @"NSTouchBarTextListTemplate" : @"list.bullet",
            @"NSTouchBarTextRightAlignTemplate" : @"text.alignright",
            @"NSTouchBarTextStrikethroughTemplate" : @"strikethrough",
            @"NSTouchBarTextUnderlineTemplate" : @"underline",
            @"NSTouchBarUserAddTemplate" : @"person.badge.plus",
            @"NSTouchBarUserGroupTemplate" : @"person.2",
            @"NSTouchBarUserTemplate" : @"person",
            @"NSTouchBarVolumeDownTemplate" : @"speaker.wave.1",
            @"NSTouchBarVolumeUpTemplate" : @"speaker.wave.3",
        };
    return all[name];
}

/* The system's image by that name, or nil. */
NSImage *bn_system_image(NSString *name) {
    Draw draw = icons()[name];
    if (draw) return drawn(32, NO, draw);
    draw = shapes()[name];
    if (draw) return drawn([name hasPrefix:@"NSMenu"] ? 9 : [name hasPrefix:@"NSTouchBar"] ? 18 : 14, YES, draw);
    NSString *symbol = symbol_for(name);
    if (symbol) return [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:name];
    return light(name);
}
