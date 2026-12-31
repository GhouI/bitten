/* Menus on screen: pop-up and context menus drawn in a window of their own,
 * at the pop-up menu level, as AppKit shows them. Rows highlight under the
 * pointer (tracking areas) and with the arrow keys; a click or Return picks
 * an enabled item and sends its action; a submenu opens beside its item;
 * Escape or a click elsewhere closes the menu.
 *
 * AppKit tracks a pop-up menu in a nested event loop and returns when it
 * closes. Here the menu stays up while the program's own loop runs, and
 * popUpMenuPositioningItem:atLocation:inView: returns at once: the chosen
 * item's action (and the delegate's menuDidClose:) come when the menu is
 * used, which is what programs act on. */

#import <AppKit/AppKit.h>
#import "AppKitItemsPrivate.h"
#import "AppKitMenuBar.h"
#import "AppKitInternal.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

@interface NSMenu (BittenPrepare)
- (void)_bn_prepareForDisplay; /* AppKitMenu.m: the delegate fills the menu */
@end

static const CGFloat kRowHeight = 22, kSeparatorHeight = 10, kInset = 5;

@class BNMenuView;

/* The menus open at once: the one the program popped up and the submenus
 * opened from it, outermost first. */
@interface BNMenuSession : NSObject
@property (strong) NSMutableArray<NSWindow *> *windows;
@property (strong) id monitor;
@property (strong) NSMenu *root;
@property (strong) BNMenuBarView *bar;
@property (weak) NSWindow *keyboardWindow;
@property BOOL labelled; /* the root's first item is a button's label, and not shown */
@property (copy) void (^chosen)(NSMenuItem *item);
- (void)closeChosen:(NSMenuItem *)item;
- (void)openSubmenuOf:(NSMenuItem *)item from:(BNMenuView *)view row:(NSRect)row;
- (void)closeAfter:(NSWindow *)window;
@end

static BNMenuSession *current_session;

@interface BNMenuWindow : NSWindow
@end
@implementation BNMenuWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (uint32_t)_bn_styleFlags { return [super _bn_styleFlags] | (current_session.bar ? 4096 : 0); }
/* Menus are a material over what is behind them: the display blurs it. */
- (BOOL)_bn_hasBehindWindowMaterial { return YES; }
@end

static BOOL menu_dark(NSView *v) {
    return [[v.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
        isEqualToString:NSAppearanceNameDarkAqua];
}

/* A menu's key equivalent as macOS writes it: ⌃⌥⇧⌘ then the key. */
static NSString *key_label(NSMenuItem *item) {
    NSString *key = item.keyEquivalent;
    if (!key.length) return @"";
    NSEventModifierFlags m = item.keyEquivalentModifierMask;
    if (![key.lowercaseString isEqualToString:key]) m |= NSEventModifierFlagShift;
    NSMutableString *s = [NSMutableString string];
    if (m & NSEventModifierFlagControl) [s appendString:@"⌃"];
    if (m & NSEventModifierFlagOption) [s appendString:@"⌥"];
    if (m & NSEventModifierFlagShift) [s appendString:@"⇧"];
    if (m & NSEventModifierFlagCommand) [s appendString:@"⌘"];
    unichar c = [key characterAtIndex:0];
    switch (c) {
    case '\r': [s appendString:@"↩"]; break;
    case '\t': [s appendString:@"⇥"]; break;
    case 0x1b: [s appendString:@"⎋"]; break;
    case 0x7f: case 8: [s appendString:@"⌫"]; break;
    case ' ': [s appendString:@"Space"]; break;
    case 0xF700: [s appendString:@"↑"]; break;
    case 0xF701: [s appendString:@"↓"]; break;
    case 0xF702: [s appendString:@"←"]; break;
    case 0xF703: [s appendString:@"→"]; break;
    case 0xF728: [s appendString:@"⌦"]; break;
    case 0xF729: [s appendString:@"↖"]; break;   /* Home */
    case 0xF72B: [s appendString:@"↘"]; break;   /* End */
    case 0xF72C: [s appendString:@"⇞"]; break;   /* Page Up */
    case 0xF72D: [s appendString:@"⇟"]; break;   /* Page Down */
    case 0xF739: [s appendString:@"⌧"]; break;   /* Clear */
    case 0x03: [s appendString:@"⌤"]; break;     /* Enter */
    case 0x19: [s appendString:@"⇤"]; break;     /* Back Tab */
    default:
        if (c >= 0xF704 && c <= 0xF726) [s appendFormat:@"F%d", c - 0xF704 + 1];   /* F1-F35 */
        else [s appendString:key.uppercaseString];
        break;
    }
    return s;
}

/* (For tests: the label drawn for an item's key equivalent.) */
@implementation NSMenuItem (BittenKeyLabel)
- (NSString *)_bn_keyEquivalentLabel { return key_label(self); }
@end

@interface BNMenuView : NSView
@property NSInteger highlighted;
@property CGFloat offset, extent;
@property BOOL pendingUpdate;
@end

/* The items a menu shows: not hidden ones, and no separator at either end
 * or next to another (a menu that ends in one for items the system would
 * add shows no line with nothing under it). */
static NSArray<NSMenuItem *> *bn_shown_items(NSMenu *menu) {
    NSMutableArray<NSMenuItem *> *a = [NSMutableArray array];
    NSMenuItem *label = current_session.labelled && menu == current_session.root ? menu.itemArray.firstObject : nil;
    for (NSMenuItem *i in menu.itemArray) {
        if (i.isHidden || i == label) continue;
        if ([i respondsToSelector:@selector(isAlternate)] &&
            ((BOOL (*)(id, SEL))objc_msgSend)(i, @selector(isAlternate)))
            continue;
        if (i.isSeparatorItem && (a.count == 0 || a.lastObject.isSeparatorItem)) continue;
        [a addObject:i];
    }
    while (a.count && a.lastObject.isSeparatorItem) [a removeLastObject];
    return a;
}
@implementation BNMenuView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (NSArray<NSMenuItem *> *)visibleItems { return bn_shown_items(self.menu); }
static NSDictionary *text_attrs(NSFont *font, NSColor *color) {
    return @{NSFontAttributeName : font, NSForegroundColorAttributeName : color};
}
static NSAttributedString *menu_title(NSMenuItem *item, NSFont *font, NSColor *color, BOOL forceColor) {
    NSDictionary *defaults = text_attrs(font, color);
    NSAttributedString *custom = item.attributedTitle;
    if (!custom) return [[NSAttributedString alloc] initWithString:item.title ?: @"" attributes:defaults];
    NSMutableAttributedString *label = [[NSMutableAttributedString alloc] initWithString:custom.string
                                                                               attributes:defaults];
    for (NSUInteger i = 0; i < custom.length;) {
        NSRange run;
        NSDictionary *attributes = [custom attributesAtIndex:i effectiveRange:&run];
        if (!run.length) break;
        [label addAttributes:attributes range:run];
        i = NSMaxRange(run);
    }
    if (forceColor && label.length)
        [label addAttribute:NSForegroundColorAttributeName value:color range:NSMakeRange(0, label.length)];
    return label;
}
static CGFloat menu_row_height(NSMenuItem *i, NSFont *font) {
    if (i.isSeparatorItem) return kSeparatorHeight;
    if (i.view) return MAX(kRowHeight, i.view.frame.size.height);
    if (i.attributedTitle) {
        NSSize s = [menu_title(i, font, NSColor.labelColor, NO) size];
        return MAX(kRowHeight, ceil(s.height) + 4);
    }
    return kRowHeight;
}
static void bn_dump_view_tree(NSView *v, int depth) {
    NSRect f = v.frame;
    if ([v isKindOfClass:[NSButton class]]) {
        NSButton *b = (NSButton *)v;
        fprintf(stderr, "%*s%s frame=(%.1f,%.1f %.1fx%.1f) title='%s' img=%p pos=%ld bordered=%d enabled=%d\n",
                depth * 2, "", class_getName([v class]), f.origin.x, f.origin.y, f.size.width, f.size.height,
                b.title.UTF8String ?: "", (__bridge void *)b.image, (long)b.imagePosition,
                b.isBordered, b.isEnabled);
    } else {
        fprintf(stderr, "%*s%s frame=(%.1f,%.1f %.1fx%.1f)\n",
                depth * 2, "", class_getName([v class]), f.origin.x, f.origin.y, f.size.width, f.size.height);
    }
    for (NSView *sub in v.subviews) bn_dump_view_tree(sub, depth + 1);
}
/* The menu's size for its items. */
+ (NSSize)sizeForMenu:(NSMenu *)menu {
    /* BITTEN_MENU_DEBUG: the items of each menu shown */
    if (getenv("BITTEN_MENU_DEBUG"))
        for (NSMenuItem *i in menu.itemArray) {
            fprintf(stderr, "bitten: menu item '%s'%s%s%s key %s (U+%04X) mask 0x%lx view=%p\n", i.title.UTF8String ?: "",
                    i.isSeparatorItem ? " separator" : "", i.isHidden ? " hidden" : "", i.isEnabled ? "" : " disabled",
                    key_label(i).UTF8String, i.keyEquivalent.length ? [i.keyEquivalent characterAtIndex:0] : 0,
                    (unsigned long)i.keyEquivalentModifierMask, (__bridge void *)i.view);
            if (i.view) bn_dump_view_tree(i.view, 2);
        }
    NSFont *font = menu.font ?: [NSFont menuFontOfSize:0];
    CGFloat w = menu.minimumWidth, h = 2 * kInset;
    BOOL images = NO; /* one item's image indents them all */
    for (NSMenuItem *i in bn_shown_items(menu)) images |= i.image != nil;
    for (NSMenuItem *i in bn_shown_items(menu)) {
        if (i.isSeparatorItem) { h += kSeparatorHeight; continue; }
        if (i.view) {
            NSSize vs = i.view.frame.size;
            h += MAX(kRowHeight, vs.height);
            w = MAX(w, vs.width + 2 * kInset);
            continue;
        }
        h += menu_row_height(i, font);
        CGFloat tw = [menu_title(i, font, NSColor.labelColor, NO) size].width;
        CGFloat kw = [key_label(i) sizeWithAttributes:text_attrs(font, NSColor.labelColor)].width;
        CGFloat bw = bn_menu_badge_width(i);
        w = MAX(w, 24 + (images ? 22 : 0) + tw + (bw > 0 ? bw + 16 : 0) + (kw > 0 ? kw + 28 : 0) + (i.submenu ? 28 : 0) + 16);
    }
    return NSMakeSize(ceil(MAX(w, 120)), ceil(MAX(h, 2 * kInset + kRowHeight)));
}
/* The rows of the visible items, top down (separators included). */
- (NSArray<NSValue *> *)rows {
    NSMutableArray *rows = [NSMutableArray array];
    NSFont *font = self.menu.font ?: [NSFont menuFontOfSize:0];
    CGFloat y = kInset - self.offset;
    for (NSMenuItem *i in self.visibleItems) {
        CGFloat h = menu_row_height(i, font);
        [rows addObject:[NSValue valueWithRect:NSMakeRect(kInset, y, self.bounds.size.width - 2 * kInset, h)]];
        y += h;
    }
    return rows;
}
- (NSInteger)rowAt:(NSPoint)p {
    NSArray *rows = self.rows;
    for (NSUInteger k = 0; k < rows.count; k++)
        if (NSPointInRect(p, [rows[k] rectValue])) return (NSInteger)k;
    return -1;
}
- (BOOL)selectable:(NSInteger)row {
    NSArray *items = self.visibleItems;
    if (row < 0 || row >= (NSInteger)items.count) return NO;
    NSMenuItem *i = items[(NSUInteger)row];
    return !i.isSeparatorItem && !i.view && i.isEnabled;
}
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5) xRadius:7 yRadius:7];
    /* Light or dark as the menu's appearance; translucent over the blur
     * the display draws behind it. */
    BOOL dark = menu_dark(self);
    [[NSColor colorWithWhite:dark ? 0.17 : 0.97 alpha:0.86] setFill];
    [bg fill];
    [[NSColor colorWithWhite:dark ? 1 : 0 alpha:dark ? 0.16 : 0.18] setStroke];
    bg.lineWidth = 1;
    [bg stroke];
    NSFont *font = self.menu.font ?: [NSFont menuFontOfSize:0];
    NSArray *items = self.visibleItems, *rows = self.rows;
    if (!items.count)
        [@"(Empty)" drawAtPoint:NSMakePoint(24, 8) withAttributes:text_attrs(font, NSColor.disabledControlTextColor)];
    BOOL images = NO;
    for (NSMenuItem *i in items) images |= i.image != nil;
    for (NSUInteger k = 0; k < items.count; k++) {
        NSMenuItem *i = items[k];
        NSRect r = [rows[k] rectValue];
        if (!NSIntersectsRect(r, b)) continue;
        if (i.isSeparatorItem) {
            [[NSColor colorWithWhite:dark ? 1 : 0 alpha:dark ? 0.14 : 0.12] setFill];
            NSRectFill(NSMakeRect(r.origin.x + 6, NSMidY(r) - 0.5, r.size.width - 12, 1));
            continue;
        }
        if (i.view) continue;
        BOOL lit = (NSInteger)k == self.highlighted && i.isEnabled;
        if (lit) {
            [NSColor.controlAccentColor setFill];
            [[NSBezierPath bezierPathWithRoundedRect:r xRadius:4 yRadius:4] fill];
        }
        NSColor *color = !i.isEnabled ? NSColor.disabledControlTextColor : lit ? NSColor.whiteColor : NSColor.labelColor;
        NSDictionary *attrs = text_attrs(font, color);
        CGFloat textY = r.origin.y + (r.size.height - font.ascender + font.descender) / 2;
        if (i.state != NSControlStateValueOff)
            [(i.state == NSControlStateValueOn ? @"✓" : @"–") drawAtPoint:NSMakePoint(r.origin.x + 6, textY) withAttributes:attrs];
        CGFloat x = r.origin.x + 19;
        if (images) {
            if (i.image) [i.image drawInRect:NSMakeRect(x, r.origin.y + 3, 16, 16)];
            x += 22;
        }
        NSAttributedString *titleStr = menu_title(i, font, color, lit || !i.isEnabled);
        CGFloat drawY = i.attributedTitle ? r.origin.y + MAX(0, (r.size.height - titleStr.size.height) / 2) : textY;
        [titleStr drawAtPoint:NSMakePoint(x, drawY)];
        NSString *right = i.submenu ? @"›" : key_label(i);
        CGFloat badgeRight = NSMaxX(r) - 10;
        if (right.length) {
            NSSize s = [right sizeWithAttributes:attrs];
            badgeRight -= s.width + 8;
            NSDictionary *dim = text_attrs(font, lit ? NSColor.whiteColor : NSColor.secondaryLabelColor);
            [right drawAtPoint:NSMakePoint(NSMaxX(r) - 10 - s.width, textY) withAttributes:dim];
        }
        bn_menu_badge_draw(i, badgeRight, r, color);
    }
    if (self.extent > NSHeight(b)) {
        CGFloat h = NSHeight(b) - 12;
        CGFloat y = h * self.offset / self.extent;
        [[NSColor colorWithWhite:0.5 alpha:0.65] setFill];
        NSRectFill(NSMakeRect(NSWidth(b) - 5, 6 + y, 3, h * NSHeight(b) / self.extent));
    }
}
- (void)scrollBy:(CGFloat)delta {
    CGFloat next = MAX(0, MIN(self.offset + delta, self.extent - NSHeight(self.bounds)));
    if (next == self.offset) return;
    self.offset = next;
    self.needsDisplay = YES;
    NSArray *rows = self.rows, *items = self.visibleItems;
    for (NSUInteger i = 0; i < items.count; i++) {
        NSMenuItem *item = items[i];
        if (item.view) item.view.frame = [rows[i] rectValue];
    }
    [current_session closeAfter:self.window];
    self.highlighted = -1;
}
- (void)scrollWheel:(NSEvent *)event { [self scrollBy:-event.scrollingDeltaY]; }
- (void)highlight:(NSInteger)row {
    if (row == self.highlighted && (row < 0 || !current_session.bar || current_session.keyboardWindow ||
        current_session.windows.lastObject != self.window || ![self.visibleItems[row] submenu])) return;
    self.highlighted = row;
    self.needsDisplay = YES;
    [current_session closeAfter:self.window];
    NSArray *items = self.visibleItems;
    if (row >= 0 && row < (NSInteger)items.count && [items[(NSUInteger)row] submenu] && [self selectable:row] &&
        !current_session.keyboardWindow)
        [current_session openSubmenuOf:items[(NSUInteger)row] from:self row:[self.rows[(NSUInteger)row] rectValue]];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *a in self.trackingAreas) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                       options:NSTrackingMouseMoved | NSTrackingMouseEnteredAndExited |
                                                               NSTrackingActiveAlways | NSTrackingInVisibleRect
                                                         owner:self userInfo:nil]];
}
- (void)mouseMoved:(NSEvent *)e {
    NSInteger row = [self rowAt:[self convertPoint:e.locationInWindow fromView:nil]];
    [self highlight:[self selectable:row] ? row : -1];
}
- (void)mouseEntered:(NSEvent *)e { [self mouseMoved:e]; }
- (void)mouseExited:(NSEvent *)e {
    NSArray *items = self.visibleItems;
    /* a row whose submenu is open stays lit */
    if (self.highlighted >= 0 && self.highlighted < (NSInteger)items.count && [items[(NSUInteger)self.highlighted] submenu]) return;
    [self highlight:-1];
}
- (void)choose:(NSInteger)row {
    if (![self selectable:row]) return;
    NSMenuItem *item = self.visibleItems[(NSUInteger)row];
    if (item.submenu) return;
    [current_session closeChosen:item];
}
- (void)mouseDown:(NSEvent *)e {}
- (void)mouseUp:(NSEvent *)e { [self choose:[self rowAt:[self convertPoint:e.locationInWindow fromView:nil]]]; }
- (void)rightMouseUp:(NSEvent *)e { [self mouseUp:e]; }
- (void)keyDown:(NSEvent *)e {
    NSString *c = e.charactersIgnoringModifiers;
    unichar k = c.length ? [c characterAtIndex:0] : 0;
    NSInteger n = (NSInteger)self.visibleItems.count;
    if (k == NSUpArrowFunctionKey || k == NSDownArrowFunctionKey) {
        NSInteger step = k == NSUpArrowFunctionKey ? -1 : 1, row = self.highlighted;
        for (NSInteger tries = 0; tries < n; tries++) {
            row = row < 0 ? (step > 0 ? 0 : n - 1) : (row + step + n) % n;
            if ([self selectable:row]) break;
        }
        if ([self selectable:row]) {
            NSRect r = [self.rows[row] rectValue];
            if (NSMinY(r) < kInset) [self scrollBy:NSMinY(r) - kInset];
            else if (NSMaxY(r) > NSHeight(self.bounds) - kInset) [self scrollBy:NSMaxY(r) - NSHeight(self.bounds) + kInset];
            [self highlight:row];
        }
    } else if (k == '\r' || k == 3 || k == ' ') {
        [self choose:self.highlighted];
    } else if (k == 0x1b) {
        [current_session closeChosen:nil];
    } else if (k == NSLeftArrowFunctionKey) {
        NSWindow *w = self.window;
        if (current_session.windows.count > 1 && current_session.windows.lastObject == w) {
            NSWindow *parent = current_session.windows[current_session.windows.count - 2];
            [current_session closeAfter:parent];
            if (current_session.bar) current_session.keyboardWindow = parent;
            else [parent makeKeyAndOrderFront:nil];
        } else [current_session.bar moveBy:-1];
    } else if (k == NSRightArrowFunctionKey) {
        if (current_session.bar && self.window == current_session.windows.lastObject && [self selectable:self.highlighted]) {
            NSMenuItem *item = self.visibleItems[self.highlighted];
            if (item.submenu) [current_session openSubmenuOf:item from:self row:[self.rows[self.highlighted] rectValue]];
        }
        NSArray *windows = current_session.windows;
        NSUInteger i = [windows indexOfObjectIdenticalTo:self.window];
        if (i != NSNotFound && i + 1 < windows.count) {
            BNMenuView *sub = (BNMenuView *)[windows[i + 1] contentView];
            if (current_session.bar) current_session.keyboardWindow = windows[i + 1];
            else [windows[i + 1] makeKeyAndOrderFront:nil];
            for (NSInteger r = 0; r < (NSInteger)sub.visibleItems.count; r++)
                if ([sub selectable:r]) { [sub highlight:r]; break; }
        } else [current_session.bar moveBy:1];
    }
}
@end

@implementation BNMenuSession
/* A window for `menu` with its top-left corner at `topLeft` (screen),
 * kept on the screen. */
- (NSWindow *)windowFor:(NSMenu *)menu topLeft:(NSPoint)topLeft {
    [menu _bn_prepareForDisplay];
    id<NSMenuDelegate> d = menu.delegate;
    if ([d respondsToSelector:@selector(menuWillOpen:)]) [d menuWillOpen:menu];
    [menu update];
    BNMenuWindow *w = [[BNMenuWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1, 1) styleMask:NSWindowStyleMaskBorderless
                                                        backing:NSBackingStoreBuffered defer:NO];
    w.level = NSPopUpMenuWindowLevel;
    w.opaque = NO;
    w.backgroundColor = NSColor.clearColor;
    w.releasedWhenClosed = NO;
    BNMenuView *v = [[BNMenuView alloc] initWithFrame:NSMakeRect(0, 0, 1, 1)];
    v.menu = menu;
    w.contentView = v;
    [self layout:v topLeft:topLeft];
    [w makeFirstResponder:v];
    return w;
}
- (void)layout:(BNMenuView *)v topLeft:(NSPoint)topLeft {
    NSMenu *menu = v.menu;
    NSSize size = [BNMenuView sizeForMenu:menu];
    NSRect screen;
    if (self.bar && bn_menu_area(&screen))
        screen.size.height = MAX(0, NSHeight(screen) - NSHeight(self.bar.window.frame));
    else screen = NSScreen.mainScreen.visibleFrame;
    CGFloat extent = size.height;
    size.height = MIN(size.height, screen.size.height);
    size.width = MIN(size.width, screen.size.width);
    NSRect f = NSMakeRect(topLeft.x, topLeft.y - size.height, size.width, size.height);
    if (NSMaxX(f) > NSMaxX(screen)) f.origin.x = NSMaxX(screen) - f.size.width;
    if (f.origin.x < screen.origin.x) f.origin.x = screen.origin.x;
    if (f.origin.y < screen.origin.y) f.origin.y = screen.origin.y;
    if (NSMaxY(f) > NSMaxY(screen)) f.origin.y = NSMaxY(screen) - f.size.height;
    if (!NSEqualRects(v.window.frame, f)) [v.window setFrame:f display:NO];
    v.offset = MIN(v.offset, extent - size.height);
    v.extent = extent;
    v.highlighted = -1;
    NSArray<NSMenuItem *> *shown = v.visibleItems;
    NSArray<NSValue *> *rows = v.rows;
    for (NSView *sub in v.subviews.copy) [sub removeFromSuperview];
    for (NSUInteger k = 0; k < shown.count && k < rows.count; k++) {
        NSView *cv = shown[k].view;
        if (cv) {
            [cv removeFromSuperview];
            cv.frame = [rows[k] rectValue];
            [v addSubview:cv];
        }
    }
    v.needsDisplay = YES;
}
- (void)openSubmenuOf:(NSMenuItem *)item from:(BNMenuView *)view row:(NSRect)row {
    NSRect inWindow = [view convertRect:row toView:nil];
    NSRect onScreen = [view.window convertRectToScreen:inWindow];
    NSWindow *w = [self windowFor:item.submenu topLeft:NSMakePoint(NSMaxX(onScreen) + 2, NSMaxY(onScreen) + kInset)];
    if (self != current_session) { [w close]; return; }
    if (NSMinX(w.frame) < NSMaxX(onScreen) && NSMinX(onScreen) - NSWidth(w.frame) >= NSMinX(NSScreen.mainScreen.visibleFrame))
        [w setFrameOrigin:NSMakePoint(NSMinX(onScreen) - NSWidth(w.frame) - 2, NSMinY(w.frame))];
    [self.windows addObject:w];
    [w orderFront:nil];
}
/* Closes the submenus opened from `window`'s menu. */
- (void)closeAfter:(NSWindow *)window {
    NSUInteger i = [self.windows indexOfObjectIdenticalTo:window];
    if (i == NSNotFound) return;
    while (self.windows.count > i + 1) {
        NSWindow *w = self.windows.lastObject;
        [self.windows removeLastObject];
        [self tellClosed:w];
        [w close];
    }
}
- (void)tellClosed:(NSWindow *)w {
    NSMenu *menu = [(BNMenuView *)w.contentView menu];
    id<NSMenuDelegate> d = menu.delegate;
    if ([d respondsToSelector:@selector(menuDidClose:)]) [d menuDidClose:menu];
}
/* Ends the session; with an item, sends its action (after the menus are
 * gone, as AppKit does). */
- (void)closeChosen:(NSMenuItem *)item {
    if (current_session != self) return;
    BNMenuSession *keep = self; /* current_session held the last reference */
    current_session = nil;
    if (self.bar && (NSApp.presentationOptions & NSApplicationPresentationAutoHideMenuBar)) bn_menu_bar_changed();
    self.bar.selected = nil;
    self.bar.needsDisplay = YES;
    if (self.monitor) [NSEvent removeMonitor:self.monitor];
    self.monitor = nil;
    for (NSWindow *w in [self.windows reverseObjectEnumerator]) {
        [self tellClosed:w];
        [w close];
    }
    [self.windows removeAllObjects];
    if (!item) return;
    NSMenu *menu = item.menu;
    NSInteger index = [menu indexOfItem:item];
    if (getenv("BITTEN_EVENT_DEBUG"))
        fprintf(stderr, "bitten: menu item '%s' chosen: action %s target %s, index %ld in %s\n", item.title.UTF8String ?: "",
                item.action ? sel_getName(item.action) : "none", item.target ? object_getClassName(item.target) : "nil",
                (long)index, menu ? "its menu" : "no menu");
    if (self.chosen) self.chosen(item);
    if (index >= 0) [menu performActionForItemAtIndex:index];
    (void)keep;
}
@end

@implementation NSMenu (BittenMenuWindow)
- (void)_bn_openFromBar:(BNMenuBarView *)bar at:(NSPoint)point {
    [current_session closeChosen:nil];
    BNMenuSession *s = [BNMenuSession new];
    s.windows = [NSMutableArray array];
    s.root = self;
    s.bar = bar;
    current_session = s;
    NSWindow *w = [s windowFor:self topLeft:[bar.window convertPointToScreen:point]];
    if (s != current_session) { [w close]; return; }
    [s.windows addObject:w];
    [w orderFront:nil];
}
/* Shows the menu with `item` (or its top) at `location` in `view` (or on
 * the screen when there is no view). */
- (BOOL)popUpMenuPositioningItem:(NSMenuItem *)item atLocation:(NSPoint)location inView:(NSView *)view {
    [self _bn_popUpPositioningItem:item atLocation:location inView:view withoutLabel:NO chosen:nil];
    return NO;
}
- (void)_bn_popUpPositioningItem:(NSMenuItem *)item atLocation:(NSPoint)location inView:(NSView *)view
                    withoutLabel:(BOOL)labelled chosen:(void (^)(NSMenuItem *))chosen {
    [current_session closeChosen:nil];
    NSPoint p = location;
    if (view.window) p = [view.window convertPointToScreen:[view convertPoint:location toView:nil]];
    BNMenuSession *s = [BNMenuSession new];
    s.windows = [NSMutableArray array];
    s.root = self;
    s.labelled = labelled;
    s.chosen = chosen;
    current_session = s;
    if (item) {
        /* the item's row goes where the menu was asked to put it */
        CGFloat above = kInset;
        for (NSMenuItem *i in bn_shown_items(self)) {
            if (i == item) break;
            above += i.isSeparatorItem ? kSeparatorHeight : kRowHeight;
        }
        p.y += above + (view && !view.isFlipped ? kRowHeight : 0);
    }
    NSWindow *w = [s windowFor:self topLeft:p];
    [s.windows addObject:w];
    [w makeKeyAndOrderFront:nil];
    if (item) {
        BNMenuView *v = (BNMenuView *)w.contentView;
        NSInteger row = (NSInteger)[v.visibleItems indexOfObjectIdenticalTo:item];
        if ([v selectable:row]) v.highlighted = row;
    }
    /* A click outside the menus closes them (and goes no further). */
    __weak BNMenuSession *weak = s;
    s.monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown
                                                      handler:^NSEvent *(NSEvent *e) {
        BNMenuSession *session = weak;
        if (!session || [session.windows indexOfObjectIdenticalTo:e.window] != NSNotFound) return e;
        [session closeChosen:nil];
        return nil;
    }];
}
+ (void)popUpContextMenu:(NSMenu *)menu withEvent:(NSEvent *)event forView:(NSView *)view {
    NSPoint p = [view convertPoint:event.locationInWindow fromView:nil];
    [menu popUpMenuPositioningItem:nil atLocation:p inView:view];
}
+ (void)popUpContextMenu:(NSMenu *)menu withEvent:(NSEvent *)event forView:(NSView *)view withFont:(NSFont *)font {
    [self popUpContextMenu:menu withEvent:event forView:view];
}
- (void)cancelTracking { [current_session closeChosen:nil]; }
- (void)cancelTrackingWithoutAnimation { [current_session closeChosen:nil]; }
@end

void bn_close_bar_menu(void) {
    if (current_session.bar) [current_session closeChosen:nil];
}

void bn_cancel_bar_window(NSWindow *window) {
    if ([current_session.windows containsObject:window]) bn_close_bar_menu();
}

void bn_menu_changed(NSMenu *menu) {
    if (menu == NSApp.mainMenu) bn_menu_bar_changed();
    BNMenuSession *s = current_session;
    if (!s.bar) return;
    for (NSWindow *window in s.windows) {
        BNMenuView *v = (BNMenuView *)window.contentView;
        if (v.menu != menu || v.pendingUpdate) continue;
        v.pendingUpdate = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            v.pendingUpdate = NO;
            if (s != current_session || !window.isVisible) return;
            [s closeAfter:window];
            [s layout:v topLeft:NSMakePoint(NSMinX(window.frame), NSMaxY(window.frame))];
        });
    }
}

BOOL bn_tracking_bar(void) { return current_session.bar != nil; }

@interface NSApplication (BittenCurrentEvent)
- (void)_bn_setCurrentEvent:(NSEvent *)event;
@end

/* What a menu or a status item does with an event may ask NSApp for it. */
BOOL bn_menu_bar_event(NSEvent *event, NSWindow *window) {
    BNMenuSession *s = current_session;
    BNMenuBarView *bar = s.bar;
    if (!bar) {
        if (window.level != NSMainMenuWindowLevel || ![window.contentView isKindOfClass:BNMenuBarView.class]) return NO;
        [NSApp _bn_setCurrentEvent:event];
        [window sendEvent:event];
        return YES;
    }
    NSEventType type = event.type;
    if (type == NSEventTypeKeyDown) {
        if (event.modifierFlags & NSEventModifierFlagCommand) {
            [s closeChosen:nil];
            return NO;
        }
        [NSApp _bn_setCurrentEvent:event];
        if (!s.keyboardWindow) s.keyboardWindow = s.windows.lastObject;
        [s.keyboardWindow.contentView keyDown:event];
        return YES;
    }
    BOOL down = type == NSEventTypeLeftMouseDown || type == NSEventTypeRightMouseDown;
    BOOL up = type == NSEventTypeLeftMouseUp || type == NSEventTypeRightMouseUp;
    BOOL moved = type == NSEventTypeMouseMoved || type == NSEventTypeLeftMouseDragged || type == NSEventTypeRightMouseDragged;
    if (!down && !up && !moved && type != NSEventTypeScrollWheel) return NO;
    [NSApp _bn_setCurrentEvent:event];
    s.keyboardWindow = nil;
    NSWindow *target = event.window;
    NSPoint p = [target convertPointToScreen:event.locationInWindow];
    if (NSPointInRect(p, bar.window.frame)) {
        if (down && !bar.selected) [s closeChosen:nil];
        else if (down || moved) [bar track:[bar.window convertPointFromScreen:p] clicked:down];
        return YES;
    }
    for (NSWindow *w in s.windows.reverseObjectEnumerator) {
        if (!NSPointInRect(p, w.frame)) continue;
        BNMenuView *v = (BNMenuView *)w.contentView;
        NSPoint loc = [v convertPoint:[w convertPointFromScreen:p] fromView:nil];
        if (type == NSEventTypeScrollWheel) [v scrollWheel:event];
        NSInteger row = [v rowAt:loc];
        if (row >= 0 && [v.visibleItems[row] view] && target == w) return NO;
        [v highlight:[v selectable:row] ? row : -1];
        if (up) [v choose:row];
        return YES;
    }
    if (down || up) [s closeChosen:nil];
    return YES;
}

/* A right click shows the view's context menu (menuForEvent:), as NSView
 * does; without one it goes up the responder chain. */
@implementation NSView (BittenContextMenu)
- (void)rightMouseDown:(NSEvent *)event {
    NSMenu *menu = [self menuForEvent:event];
    if (menu.numberOfItems || menu.delegate) {
        [NSMenu popUpContextMenu:menu withEvent:event forView:self];
        return;
    }
    [self.nextResponder rightMouseDown:event];
}
@end
