/* What this program's windows, views and controls answer to the
 * accessibility client calls (src/frameworks/carbon/ax.c). An object's own
 * accessibility methods come first; what they leave out is read off the
 * object itself. */
#import <AppKit/AppKit.h>
#include <string.h>

typedef int AXError;
enum { Success = 0, Failure = -25200, IllegalArgument = -25201, AttributeUnsupported = -25205, ActionUnsupported = -25206, CannotComplete = -25204, NoValue = -25212, ParameterizedUnsupported = -25213 };
enum { PointValue = 1, SizeValue, RectValue, RangeValue };
CFTypeRef bitten_ax_element(const void *object);
void bitten_ax_notify(const void *object, CFStringRef name, CFTypeRef info);
CFTypeRef AXValueCreate(uint32_t type, const void *bytes);
Boolean AXValueGetValue(CFTypeRef value, uint32_t type, void *out);

NSString *NSAccessibilityRoleDescription(NSString *role, NSString *subrole);
@interface NSSlider (BittenRange)
@property double minValue, maxValue;
@end
@interface NSObject (BittenAXOld)
- (NSArray *)accessibilityActionNames;
- (void)accessibilityPerformAction:(NSString *)action;
- (NSArray *)accessibilityParameterizedAttributeNames;
- (id)accessibilityAttributeValue:(NSString *)name;
- (NSArray *)accessibilityAttributeNames;
- (id)accessibilityAttributeValue:(NSString *)name forParameter:(id)parameter;
- (BOOL)accessibilityIsAttributeSettable:(NSString *)name;
- (void)accessibilitySetValue:(id)value forAttribute:(NSString *)name;
@end

/* ---- the objects ---- */

static NSString *role_of(id o) {
    if (o == NSApp) return @"AXApplication";
    if ([o isKindOfClass:[NSWindow class]]) return @"AXWindow";
    if ([o isKindOfClass:[NSPopUpButton class]]) return @"AXPopUpButton";
    if ([o isKindOfClass:[NSButton class]]) return @"AXButton";
    if ([o isKindOfClass:[NSTextField class]]) return [o isEditable] ? @"AXTextField" : @"AXStaticText";
    if ([o isKindOfClass:[NSTextView class]]) return @"AXTextArea";
    if ([o isKindOfClass:[NSSlider class]]) return @"AXSlider";
    if ([o isKindOfClass:[NSImageView class]]) return @"AXImage";
    if ([o isKindOfClass:[NSTableView class]]) return @"AXTable";
    if ([o isKindOfClass:[NSScrollView class]]) return @"AXScrollArea";
    if ([o isKindOfClass:[NSView class]]) return @"AXGroup";
    return @"AXUnknown";
}
/* A view that only holds others is passed over, for what it holds. */
static BOOL exposed(NSView *v) { return v.isAccessibilityElement || [v accessibilityRole] || ![role_of(v) isEqual:@"AXGroup"]; }
static NSArray *children_of(NSView *v) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSView *each in v.subviews) {
        if (each.hidden) continue;
        if (exposed(each)) [all addObject:each];
        else [all addObjectsFromArray:[each accessibilityChildren] ?: children_of(each)];
    }
    return all;
}
/* It or what it lies in, up to the window. */
static id exposed_from(NSView *v) {
    NSWindow *w = v.window;
    while (v && v != w.contentView && !exposed(v)) v = v.superview;
    return !v || v == w.contentView ? (id)w : v;
}
static NSRect frame_of(id o) {                       /* from the screen's top left */
    NSRect r = NSZeroRect;
    if ([o isKindOfClass:[NSWindow class]]) r = [o frame];
    else if ([o isKindOfClass:[NSView class]] && [o window]) r = [[o window] convertRectToScreen:[o convertRect:[o bounds] toView:nil]];
    else if ([o respondsToSelector:@selector(accessibilityFrame)]) r = [o accessibilityFrame];
    r.origin.y = NSMaxY(NSScreen.screens.firstObject.frame) - NSMaxY(r);
    return r;
}
static BOOL has_frame(id o) {
    return [o isKindOfClass:[NSWindow class]] || ([o isKindOfClass:[NSView class]] && [o window]) || !NSIsEmptyRect(frame_of(o));
}
static NSArray *windows(void) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSWindow *w in NSApp.windows) if (w.visible || w.miniaturized) [all addObject:w];
    return all;
}
static id focused(void) {
    id first = NSApp.keyWindow.firstResponder;
    /* a field's text is edited by a text view that stands in for it */
    if ([first isKindOfClass:[NSTextView class]] && [first isFieldEditor] && [[first delegate] isKindOfClass:[NSView class]]) return (id)[first delegate];
    return first;
}
static id value_of_application(NSString *a) {
    if ([a isEqual:@"AXTitle"]) return NSRunningApplication.currentApplication.localizedName ?: NSProcessInfo.processInfo.processName;
    if ([a isEqual:@"AXChildren"] || [a isEqual:@"AXWindows"]) return windows();
    if ([a isEqual:@"AXFocusedWindow"]) return NSApp.keyWindow;
    if ([a isEqual:@"AXMainWindow"]) return NSApp.mainWindow;
    if ([a isEqual:@"AXFocusedUIElement"] || [a isEqual:@"AXFocusedApplication"]) return [a isEqual:@"AXFocusedUIElement"] ? focused() : NSApp;
    if ([a isEqual:@"AXFrontmost"]) return @(NSApp.active);
    if ([a isEqual:@"AXHidden"]) return @(NSApp.hidden);
    return nil;
}
static id value_of_window(NSWindow *w, NSString *a) {
    if ([a isEqual:@"AXTitle"]) return w.title;
    if ([a isEqual:@"AXSubrole"]) return w.styleMask & NSWindowStyleMaskTitled ? @"AXStandardWindow" : @"AXUnknown";
    if ([a isEqual:@"AXParent"]) return NSApp;
    if ([a isEqual:@"AXChildren"]) return w.contentView ? children_of(w.contentView) : @[];
    if ([a isEqual:@"AXMain"]) return @(w.mainWindow);
    if ([a isEqual:@"AXFocused"]) return @(w.keyWindow);
    if ([a isEqual:@"AXMinimized"]) return @(w.miniaturized);
    if ([a isEqual:@"AXModal"]) return @(NSApp.modalWindow == w);
    return nil;
}
static id value_of_view(NSView *v, NSString *a) {
    BOOL control = [v isKindOfClass:[NSControl class]];
    if ([a isEqual:@"AXTitle"]) return [v isKindOfClass:[NSButton class]] ? [(NSButton *)v title] : nil;
    if ([a isEqual:@"AXHelp"]) return v.toolTip;
    if ([a isEqual:@"AXWindow"] || [a isEqual:@"AXTopLevelUIElement"]) return v.window;
    if ([a isEqual:@"AXParent"]) return exposed_from(v.superview) ?: v.window;
    if ([a isEqual:@"AXChildren"]) return control ? @[] : children_of(v);
    if ([a isEqual:@"AXFocused"]) return @(focused() == v);
    if ([a isEqual:@"AXEnabled"]) return control ? @([(NSControl *)v isEnabled]) : nil;
    if ([a isEqual:@"AXValue"]) {
        if ([v isKindOfClass:[NSTextView class]]) return [(NSTextView *)v string];
        if ([v isKindOfClass:[NSTextField class]] || [v isKindOfClass:[NSPopUpButton class]]) return [(NSControl *)v stringValue];
        if ([v isKindOfClass:[NSButton class]]) return @([(NSButton *)v state]);
        if ([v isKindOfClass:[NSSlider class]]) return @([(NSSlider *)v doubleValue]);
    }
    if ([v isKindOfClass:[NSSlider class]] && [a isEqual:@"AXMinValue"]) return @([(NSSlider *)v minValue]);
    if ([v isKindOfClass:[NSSlider class]] && [a isEqual:@"AXMaxValue"]) return @([(NSSlider *)v maxValue]);
    return nil;
}
static id value_of(id o, NSString *a) {
    id own = [o accessibilityAttributeValue:a];
    if (own) return own;
    if ([a isEqual:@"AXRole"]) return role_of(o);
    if ([a isEqual:@"AXRoleDescription"]) return NSAccessibilityRoleDescription(value_of(o, @"AXRole"), value_of(o, @"AXSubrole"));
    if ([a isEqual:@"AXPosition"] || [a isEqual:@"AXSize"] || [a isEqual:@"AXFrame"]) {
        if (!has_frame(o)) return nil;
        NSRect r = frame_of(o);
        return [a isEqual:@"AXPosition"] ? [NSValue valueWithPoint:r.origin] : [a isEqual:@"AXSize"] ? [NSValue valueWithSize:r.size] : [NSValue valueWithRect:r];
    }
    return o == NSApp ? value_of_application(a) : [o isKindOfClass:[NSWindow class]] ? value_of_window(o, a) : [o isKindOfClass:[NSView class]] ? value_of_view(o, a) : nil;
}
static NSArray *attributes_of(id o) {
    NSArray *known = @[
        @"AXRole", @"AXSubrole", @"AXRoleDescription", @"AXTitle", @"AXDescription", @"AXHelp", @"AXValue", @"AXIdentifier", @"AXParent", @"AXChildren", @"AXWindow",
        @"AXTopLevelUIElement", @"AXPosition", @"AXSize", @"AXFrame", @"AXEnabled", @"AXFocused", @"AXMinValue", @"AXMaxValue", @"AXMain", @"AXMinimized", @"AXModal"
    ];
    NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSetWithArray:[o accessibilityAttributeNames] ?: @[]];
    for (NSString *a in known) if (value_of(o, a)) [names addObject:a];
    if (o == NSApp) [names addObjectsFromArray:@[ @"AXWindows", @"AXFocusedWindow", @"AXMainWindow", @"AXFocusedUIElement", @"AXFrontmost", @"AXHidden" ]];
    return names.array;
}

/* ---- what may be done to them ---- */

static const struct { NSString *__unsafe_unretained name; const char *selector; } actions[] = {
    {@"AXPress", "accessibilityPerformPress"}, {@"AXIncrement", "accessibilityPerformIncrement"}, {@"AXDecrement", "accessibilityPerformDecrement"},
    {@"AXConfirm", "accessibilityPerformConfirm"}, {@"AXCancel", "accessibilityPerformCancel"}, {@"AXShowMenu", "accessibilityPerformShowMenu"},
    {@"AXPick", "accessibilityPerformPick"}, {@"AXRaise", "accessibilityPerformRaise"}};
/* The method the program wrote for it, not the one every responder has. */
static SEL written(id o, NSString *action) {
    for (size_t i = 0; i < sizeof actions / sizeof *actions; i++) {
        if (![actions[i].name isEqual:action]) continue;
        SEL s = sel_registerName(actions[i].selector);
        if (![o respondsToSelector:s]) return NULL;
        for (Class base in @[ [NSResponder class], [NSCell class], [NSMenuItem class], NSClassFromString(@"NSAccessibilityElement") ])
            if ([base instancesRespondToSelector:s] && [o methodForSelector:s] == [base instanceMethodForSelector:s]) return NULL;
        return s;
    }
    return NULL;
}
static NSArray *actions_of(id o) {
    NSMutableOrderedSet *names = [NSMutableOrderedSet orderedSet];
    if ([o respondsToSelector:@selector(accessibilityActionNames)]) [names addObjectsFromArray:[o accessibilityActionNames] ?: @[]];
    for (size_t i = 0; i < sizeof actions / sizeof *actions; i++) if (written(o, actions[i].name)) [names addObject:actions[i].name];
    if ([o isKindOfClass:[NSButton class]]) [names addObject:@"AXPress"];
    if ([o isKindOfClass:[NSSlider class]]) [names addObjectsFromArray:@[ @"AXIncrement", @"AXDecrement" ]];
    if ([o isKindOfClass:[NSWindow class]]) [names addObject:@"AXRaise"];
    if ([o isKindOfClass:[NSTextField class]] && [o isEditable]) [names addObject:@"AXConfirm"];
    return names.array;
}
static AXError perform(id o, NSString *action) {
    if (![actions_of(o) containsObject:action]) return ActionUnsupported;
    if ([o respondsToSelector:@selector(accessibilityActionNames)] && [[o accessibilityActionNames] containsObject:action]) {
        [o accessibilityPerformAction:action];
        return Success;
    }
    SEL own = written(o, action);
    if (own) return ((BOOL (*)(id, SEL))[o methodForSelector:own])(o, own) ? Success : Failure;
    if ([action isEqual:@"AXRaise"]) [o orderFront:nil];
    else if ([action isEqual:@"AXPress"]) [o performClick:nil];
    else if ([o isKindOfClass:[NSSlider class]]) {
        double step = ([o maxValue] - [o minValue]) / 10;
        [o setDoubleValue:[o doubleValue] + ([action isEqual:@"AXIncrement"] ? step : -step)];
        [o sendAction:[o action] to:[o target]];
    } else [o sendAction:[o action] to:[o target]];
    return Success;
}
/* Whether it can be set, and with a value sets it. */
static AXError set_value(id o, NSString *a, CFTypeRef value, BOOL *can) {
    id v = (__bridge id)value;
    CGPoint at;
    CGSize size;
    if ([o accessibilityIsAttributeSettable:a]) {
        *can = YES;
        if (v) [o accessibilitySetValue:v forAttribute:a];
        return Success;
    }
    NSWindow *w = [o isKindOfClass:[NSWindow class]] ? o : nil;
    BOOL truth = [v isKindOfClass:[NSNumber class]] && [v boolValue];
    if (w && ([a isEqual:@"AXPosition"] || ([a isEqual:@"AXSize"] && w.styleMask & NSWindowStyleMaskResizable))) {
        *can = YES;
        NSRect frame = w.frame;
        CGFloat top = NSMaxY(NSScreen.screens.firstObject.frame);
        if (!v) return Success;
        if ([a isEqual:@"AXPosition"]) {
            if (!AXValueGetValue(value, PointValue, &at)) return IllegalArgument;
            [w setFrameOrigin:NSMakePoint(at.x, top - at.y - frame.size.height)];
        } else {
            if (!AXValueGetValue(value, SizeValue, &size)) return IllegalArgument;
            [w setFrame:NSMakeRect(frame.origin.x, NSMaxY(frame) - size.height, size.width, size.height) display:YES];
        }
        return Success;
    }
    if (w && ([a isEqual:@"AXMain"] || [a isEqual:@"AXFocused"] || [a isEqual:@"AXMinimized"])) {
        *can = YES;
        if (!v) return Success;
        if ([a isEqual:@"AXMinimized"]) truth ? [w miniaturize:nil] : [w deminiaturize:nil];
        else if (truth) [a isEqual:@"AXMain"] ? [w makeMainWindow] : [w makeKeyAndOrderFront:nil];
        return Success;
    }
    if (o == NSApp && ([a isEqual:@"AXFrontmost"] || [a isEqual:@"AXHidden"])) {
        *can = YES;
        if (!v) return Success;
        if ([a isEqual:@"AXHidden"]) truth ? [NSApp hide:nil] : [NSApp unhide:nil];
        else if (truth) [NSApp activateIgnoringOtherApps:YES];
        return Success;
    }
    if (![o isKindOfClass:[NSView class]]) return AttributeUnsupported;
    if ([a isEqual:@"AXFocused"] && [o acceptsFirstResponder]) {
        *can = YES;
        if (v && truth && ![[o window] makeFirstResponder:o]) return Failure;
        return Success;
    }
    if ([a isEqual:@"AXValue"]) {
        BOOL text = ([o isKindOfClass:[NSTextField class]] || [o isKindOfClass:[NSTextView class]]) && [o isEditable], slider = [o isKindOfClass:[NSSlider class]];
        if (text || slider) *can = YES;
        if (!v || !*can) return *can ? Success : AttributeUnsupported;
        if (![v isKindOfClass:text ? [NSString class] : [NSNumber class]]) return IllegalArgument;
        if (slider) [o setDoubleValue:[v doubleValue]];
        else if ([o isKindOfClass:[NSTextView class]]) [o setString:v];
        else [o setStringValue:v];
        return Success;
    }
    return AttributeUnsupported;
}

/* ---- for the C side ---- */

/* An object's answer as a client sees it: an element for an object with an
 * accessibility of its own, geometry as an AXValue, the rest as it is. */
static id for_client(id value) {
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray *all = [NSMutableArray array];
        for (id one in value) [all addObject:for_client(one)];
        return all;
    }
    if ([value isKindOfClass:[NSValue class]] && ![value isKindOfClass:[NSNumber class]]) {
        const char *type = [value objCType];
        uint32_t kind = !strcmp(type, @encode(NSPoint)) ? PointValue : !strcmp(type, @encode(NSSize)) ? SizeValue : !strcmp(type, @encode(NSRect)) ? RectValue : !strcmp(type, @encode(NSRange)) ? RangeValue : 0;
        uint8_t bytes[32];
        if (!kind) return value;
        [value getValue:bytes];
        return (__bridge_transfer id)AXValueCreate(kind, bytes);
    }
    BOOL ours = [value isKindOfClass:[NSResponder class]] || [value isKindOfClass:[NSCell class]] || [value isKindOfClass:[NSMenuItem class]] || [value isKindOfClass:NSClassFromString(@"NSAccessibilityElement")] ||
                ([value respondsToSelector:@selector(accessibilityRole)] && [value respondsToSelector:@selector(accessibilityParent)]);
    return ours ? (__bridge_transfer id)bitten_ax_element(value == NSApp ? NULL : (__bridge void *)value) : value;
}
/* AppKit's objects are asked on its own thread. */
static AXError on_main(AXError (^ask)(void)) {
    if (!NSApp) return CannotComplete;
    if ([NSThread isMainThread]) return ask();
    __block AXError error;
    dispatch_sync(dispatch_get_main_queue(), ^{ error = ask(); });
    return error;
}
#define OBJECT(p) ((p) ? (__bridge id)(p) : (id)NSApp)
AXError bn_ax_copy_names(const void *object, int which, CFTypeRef *out) {
    return on_main(^{
        id o = OBJECT(object);
        NSArray *names = which == 0 ? attributes_of(o) : which == 1 ? actions_of(o) : [o respondsToSelector:@selector(accessibilityParameterizedAttributeNames)] ? [o accessibilityParameterizedAttributeNames] : nil;
        *out = (__bridge_retained CFTypeRef)[names ?: @[] copy];
        return Success;
    });
}
AXError bn_ax_copy_value(const void *object, CFTypeRef name, CFTypeRef parameter, bool takes_one, CFTypeRef *out) {
    return on_main(^{
        id o = OBJECT(object), value;
        NSString *a = (__bridge NSString *)name;
        if (takes_one) {
            NSArray *names = [o respondsToSelector:@selector(accessibilityParameterizedAttributeNames)] ? [o accessibilityParameterizedAttributeNames] : nil;
            if (![names containsObject:a]) return ParameterizedUnsupported;
            value = [o accessibilityAttributeValue:a forParameter:(__bridge id)parameter];
        } else value = value_of(o, a);
        if (value) *out = (__bridge_retained CFTypeRef)for_client(value);
        return value ? Success : takes_one || [attributes_of(o) containsObject:a] ? NoValue : AttributeUnsupported;
    });
}
AXError bn_ax_set_value(const void *object, CFTypeRef name, CFTypeRef value, Boolean *settable) {
    return on_main(^{
        BOOL can = NO;
        AXError error = set_value(OBJECT(object), (__bridge NSString *)name, value, &can);
        if (!settable) return error;
        *settable = can;
        return can || [attributes_of(OBJECT(object)) containsObject:(__bridge NSString *)name] ? Success : AttributeUnsupported;
    });
}
AXError bn_ax_perform(const void *object, CFTypeRef action) {
    return on_main(^{ return perform(OBJECT(object), (__bridge NSString *)action); });
}
AXError bn_ax_copy_at(double x, double y, CFTypeRef *out) {
    return on_main(^{
        NSPoint at = NSMakePoint(x, NSMaxY(NSScreen.screens.firstObject.frame) - y);
        for (NSWindow *w in NSApp.orderedWindows) {
            if (!w.visible || !NSPointInRect(at, w.frame)) continue;
            NSPoint inside = [w convertPointFromScreen:at];
            NSView *content = w.contentView, *hit = [content hitTest:[content.superview convertPoint:inside fromView:nil]];
            *out = bitten_ax_element((__bridge void *)(exposed_from(hit) ?: w));
            return Success;
        }
        return NoValue;
    });
}

/* ---- what happens to them ---- */

void NSAccessibilityPostNotificationWithUserInfo(id element, NSAccessibilityNotificationName notification, NSDictionary *info) {
    if (element) bitten_ax_notify(element == NSApp ? NULL : (__bridge void *)element, (__bridge CFStringRef)notification, (__bridge CFTypeRef)info);
}
void NSAccessibilityPostNotification(id element, NSAccessibilityNotificationName notification) {
    NSAccessibilityPostNotificationWithUserInfo(element, notification, nil);
}
/* The windows' and the application's own, from the first observer on. */
void bn_ax_start_notices(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *said = @{
            NSWindowDidBecomeKeyNotification : @"AXFocusedWindowChanged", NSWindowDidBecomeMainNotification : @"AXMainWindowChanged",
            NSWindowDidMoveNotification : @"AXWindowMoved", NSWindowDidResizeNotification : @"AXWindowResized",
            NSWindowDidMiniaturizeNotification : @"AXWindowMiniaturized", NSWindowDidDeminiaturizeNotification : @"AXWindowDeminiaturized",
            NSWindowWillCloseNotification : @"AXUIElementDestroyed", NSApplicationDidBecomeActiveNotification : @"AXApplicationActivated",
            NSApplicationDidResignActiveNotification : @"AXApplicationDeactivated", NSApplicationDidHideNotification : @"AXApplicationHidden",
            NSApplicationDidUnhideNotification : @"AXApplicationShown"
        };
        for (NSString *name in said)
            [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) { NSAccessibilityPostNotification(n.object, said[name]); }];
    });
}
