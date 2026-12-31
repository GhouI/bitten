#import "AppKitMenuBar.h"
#import "AppKitInternal.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

@interface NSStatusBar (BittenBar)
- (void)_bn_layout;
@end

@interface NSApplication (BittenBar)
- (BOOL)_bn_hasMainMenu;
@end

@interface BNMenuBarWindow : NSWindow
@property BOOL statusOnly;
@end

@implementation BNMenuBarWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
- (uint32_t)_bn_styleFlags { return [super _bn_styleFlags] | 2048 | (self.statusOnly ? 8192 : 0); }
@end

static BNMenuBarWindow *bar;
static BOOL pointerInside;
static NSSize viewport;

void bn_menu_viewport(CGFloat width, CGFloat height) {
    if (width > 0 && width <= 16384 && height > 0 && height <= 16384)
        viewport = NSMakeSize(width, height);
}

BOOL bn_menu_area(NSRect *area) {
    if (!viewport.width) return bn_desktop_area(area);
    if (area) *area = NSMakeRect(0, NSMaxY(NSScreen.mainScreen.frame) - viewport.height, viewport.width, viewport.height);
    return YES;
}

BOOL bn_desktop_area(NSRect *area) {
    double r[4];
    if (!bitten_display_workarea(r)) return NO;
    if (area) {
        NSRect frame = NSScreen.mainScreen.frame;
        *area = getenv("BITTEN_SCREEN") ? frame : NSIntersectionRect(frame, NSMakeRect(r[0], r[1], r[2], r[3]));
    }
    return YES;
}

static BOOL available(void) {
    if (!bn_menu_bar_requested() || (NSApp.presentationOptions &
        (NSApplicationPresentationHideMenuBar | NSApplicationPresentationFullScreen))) return NO;
    for (NSWindow *w in bn_all_windows)
        if (w.isVisible && (w.styleMask & NSWindowStyleMaskFullScreen)) return NO;
    return YES;
}

BOOL bn_menu_bar_visible(void) {
    return available() && (!(NSApp.presentationOptions & NSApplicationPresentationAutoHideMenuBar) ||
                           pointerInside || bn_tracking_bar());
}

void bn_menu_bar_enter(BOOL entered) {
    pointerInside = entered;
    if (NSApp.presentationOptions & NSApplicationPresentationAutoHideMenuBar) bn_menu_bar_changed();
}

void bn_menu_bar_changed(void) {
    static BOOL pending;
    if (pending || !NSApp || !bn_menu_area(NULL)) return;
    pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        pending = NO;
        [NSStatusBar.systemStatusBar _bn_layout];
    });
}

static NSString *label(NSMenuItem *item, BOOL first) {
    if (first) {
        NSBundle *app = NSBundle.mainBundle;
        NSString *name = [app objectForInfoDictionaryKey:@"CFBundleDisplayName"];
        if (!name.length) name = [app objectForInfoDictionaryKey:@"CFBundleName"];
        if (!name.length) name = NSProcessInfo.processInfo.processName;
        if (name.length) return name;
    }
    return item.title.length ? item.title : item.submenu.title;
}

static NSFont *font(BOOL first) {
    return first ? [NSFont boldSystemFontOfSize:14] : [NSFont menuBarFontOfSize:14];
}

static CGFloat statusWidth(NSStatusItem *status, CGFloat h) {
    if (status.length > 0) return status.length;
    if (status.length != NSVariableStatusItemLength) return h;
    NSStatusBarButton *button = status.button;
    CGFloat text = button.imagePosition == NSImageOnly ? 0 : button.attributedTitle.size.width;
    CGFloat image = button.image && button.imagePosition != NSNoImage ? button.image.size.width : 0;
    return MAX(h, ceil(text + image + (text && image ? 4 : 0)) + 12);
}

@implementation BNMenuBarView {
    NSMutableArray<NSMenuItem *> *_items;
    NSMutableArray<NSValue *> *_frames;
}
- (void)arrange:(NSArray<NSStatusItem *> *)statuses showMenus:(BOOL)show {
    CGFloat h = NSHeight(self.bounds), end = NSWidth(self.bounds) - 8;
    for (NSView *v in self.subviews.copy) [v removeFromSuperview];
    for (NSStatusItem *status in statuses) {
        if (!status.isVisible) continue;
        NSStatusBarButton *button = status.button;
        CGFloat w = statusWidth(status, h);
        end -= w;
        button.frame = NSMakeRect(end, 0, w, h);
        [self addSubview:button];
    }
    _items = [NSMutableArray array];
    _frames = [NSMutableArray array];
    CGFloat x = 8;
    if (show) for (NSMenuItem *item in NSApp.mainMenu.itemArray) {
        if (getenv("BITTEN_MENU_DEBUG"))
            fprintf(stderr, "bitten: main menu '%s' submenu '%s' %p attributed '%s'%s%s\n", item.title.UTF8String ?: "",
                    item.submenu.title.UTF8String ?: "", (__bridge void *)item.submenu, item.attributedTitle.string.UTF8String ?: "",
                    item.isHidden ? " hidden" : "", item.isEnabled ? "" : " disabled");
        if (item.isHidden || item.isSeparatorItem || !item.submenu) continue;
        BOOL first = !_items.count;
        NSString *text = label(item, first);
        if (!text.length) continue;
        CGFloat w = ceil([text sizeWithAttributes:@{NSFontAttributeName:font(first)}].width) + 20;
        if (x + w > end) break;
        [_items addObject:item];
        [_frames addObject:[NSValue valueWithRect:NSMakeRect(x, 0, w, h)]];
        x += w;
    }
    if (self.selected && (![_items containsObject:self.selected] || !self.selected.enabled)) bn_close_bar_menu();
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    BOOL dark = [[self.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]]
                     isEqualToString:NSAppearanceNameDarkAqua];
    [[NSColor colorWithWhite:dark ? 0.15 : 0.965 alpha:1] setFill];
    NSRectFill(self.bounds);
    [[NSColor colorWithWhite:dark ? 0.3 : 0.8 alpha:1] setFill];
    NSRectFill(NSMakeRect(0, 0, NSWidth(self.bounds), 1));
    for (NSUInteger i = 0; i < _items.count; i++) {
        NSMenuItem *item = _items[i];
        NSRect r = _frames[i].rectValue;
        BOOL lit = self.selected == item;
        if (lit) {
            [NSColor.controlAccentColor setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 0, 1) xRadius:5 yRadius:5] fill];
        }
        NSColor *ink = !item.enabled ? NSColor.disabledControlTextColor : lit ? NSColor.whiteColor : NSColor.labelColor;
        NSFont *f = font(!i);
        NSString *text = label(item, !i);
        NSDictionary *attrs = @{NSFontAttributeName:f, NSForegroundColorAttributeName:ink};
        CGFloat y = floor((NSHeight(r) - [text sizeWithAttributes:attrs].height) / 2);
        [text drawAtPoint:NSMakePoint(NSMinX(r) + 10, y) withAttributes:attrs];
    }
}
- (void)open:(NSUInteger)i {
    NSMenuItem *item = _items[i];
    if (!item.enabled) return;
    [item.submenu _bn_openFromBar:self at:_frames[i].rectValue.origin];
    self.selected = item;
    self.needsDisplay = YES;
}
- (void)moveBy:(NSInteger)step {
    NSInteger n = _items.count, index = [_items indexOfObjectIdenticalTo:self.selected];
    if (index == NSNotFound) return;
    for (NSInteger j = 0; j < n; j++) {
        index = (index + step + n) % n;
        if (_items[index].enabled) { [self open:index]; return; }
    }
}
- (void)track:(NSPoint)point clicked:(BOOL)clicked {
    for (NSUInteger i = 0; i < _items.count; i++) {
        if (!NSPointInRect(point, _frames[i].rectValue)) continue;
        if (_items[i] != self.selected) [self open:i];
        else if (clicked) [self.selected.submenu cancelTracking];
        return;
    }
    if (clicked) [self.selected.submenu cancelTracking];
}
- (void)mouseDown:(NSEvent *)event { [self track:event.locationInWindow clicked:YES]; }
@end

void bn_menu_bar_layout(NSArray<NSStatusItem *> *items) {
    BOOL menus = [NSApp _bn_hasMainMenu];
    NSRect area;
    CGFloat h = NSStatusBar.systemStatusBar.thickness;
    CGFloat width = 0;
    for (NSStatusItem *item in items) if (item.isVisible) width += statusWidth(item, h);
    if ((menus ? !NSApp.isActive : !width) || !available() || !bn_menu_area(&area) || NSHeight(area) <= h) {
        if (bar.visible) {
            bn_close_bar_menu();
            pointerInside = NO;
            [bar orderOut:nil];
        }
        return;
    }
    if (!bn_menu_bar_visible()) h = 1;
    width = menus ? NSWidth(area) : MIN(width + 16, NSWidth(area));
    NSRect frame = NSMakeRect(NSMaxX(area) - width, NSMaxY(area) - h, width, h);
    if (!bar) {
        bar = [[BNMenuBarWindow alloc] initWithContentRect:frame styleMask:NSWindowStyleMaskBorderless
                                                  backing:NSBackingStoreBuffered defer:NO];
        bar.level = NSMainMenuWindowLevel;
        bar.title = @"Menu Bar";
        bar.contentView = [[BNMenuBarView alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(frame), h)];
    }
    if (bar.visible && bar.statusOnly == menus) {
        bn_close_bar_menu();
        [bar orderOut:nil];
    }
    bar.statusOnly = !menus;
    if (!NSEqualRects(bar.frame, frame)) [bar setFrame:frame display:NO];
    [(BNMenuBarView *)bar.contentView arrange:h > 1 ? items : @[] showMenus:menus && h > 1];
    if (!bar.visible) [bar orderFront:nil];
}
