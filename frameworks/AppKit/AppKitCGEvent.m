/* NSEvent from a CGEvent and back. Both number their types and modifiers
 * alike; a CGEvent's place is on the screen, from its top left. */
#import <AppKit/AppKit.h>

CGEventRef CGEventCreateCopy(CGEventRef), CGEventCreate(CGEventSourceRef);
uint64_t CGEventGetTimestamp(CGEventRef);
void CGEventSetTimestamp(CGEventRef, uint64_t);
CFTypeRef CFAutorelease(CFTypeRef);
void CGEventSetType(CGEventRef, CGEventType);
void CGEventKeyboardGetUnicodeString(CGEventRef, unsigned long, unsigned long *, UniChar *);
void CGEventKeyboardSetUnicodeString(CGEventRef, unsigned long, const UniChar *);
@interface NSEvent (BittenScroll)
- (void)_bn_setScrollDeltaX:(CGFloat)dx y:(CGFloat)dy;
@end
enum { CLICKS = 1, BUTTON = 3, REPEATS = 8, KEY_CODE = 9, WINDOW = 91, POINTS = 96 };    /* CGEventField */
static BOOL is_key(NSUInteger type) { return type >= NSEventTypeKeyDown && type <= NSEventTypeFlagsChanged; }

@implementation NSEvent (BittenCGEvent)
+ (NSEvent *)eventWithCGEvent:(CGEventRef)e {
    if (!e) return nil;
    NSEventType type = CGEventGetType(e);
    BOOL mouse = (type >= NSEventTypeLeftMouseDown && type <= NSEventTypeRightMouseDragged) || type == NSEventTypeScrollWheel ||
                 (type >= NSEventTypeOtherMouseDown && type <= NSEventTypeOtherMouseDragged);
    if (!mouse && !is_key(type)) return nil;
    CGPoint at = CGEventGetLocation(e);
    NSPoint place = NSMakePoint(at.x, NSMaxY(NSScreen.mainScreen.frame) - at.y);
    NSWindow *window = is_key(type) ? NSApp.keyWindow : [NSApp windowWithWindowNumber:CGEventGetIntegerValueField(e, WINDOW)];
    if (window) place.x -= window.frame.origin.x, place.y -= window.frame.origin.y;
    NSEventModifierFlags flags = CGEventGetFlags(e);
    NSTimeInterval time = CGEventGetTimestamp(e) / 1e9;
    if (is_key(type)) {
        UniChar text[20];
        unsigned long n = 0;
        CGEventKeyboardGetUnicodeString(e, 20, &n, text);
        unsigned short code = (unsigned short)CGEventGetIntegerValueField(e, KEY_CODE);
        BOOL repeats = CGEventGetIntegerValueField(e, REPEATS) != 0;
        NSEvent *bare = [NSEvent keyEventWithType:type location:place modifierFlags:flags timestamp:time windowNumber:window.windowNumber
                                          context:nil characters:@"" charactersIgnoringModifiers:@"" isARepeat:repeats keyCode:code];
        if (type == NSEventTypeFlagsChanged) return bare;
        NSString *plain = [bare charactersByApplyingModifiers:flags & NSEventModifierFlagShift];
        NSString *typed = n ? [NSString stringWithCharacters:text length:n] : [bare charactersByApplyingModifiers:flags];
        return [NSEvent keyEventWithType:type location:place modifierFlags:flags timestamp:time windowNumber:window.windowNumber context:nil
                              characters:typed charactersIgnoringModifiers:plain.length ? plain : typed isARepeat:repeats keyCode:code];
    }
    NSEvent *made = [NSEvent mouseEventWithType:type location:place modifierFlags:flags timestamp:time windowNumber:window.windowNumber
                                        context:nil eventNumber:0 clickCount:CGEventGetIntegerValueField(e, CLICKS) pressure:1];
    if (type == NSEventTypeScrollWheel)
        [made _bn_setScrollDeltaX:CGEventGetIntegerValueField(e, POINTS + 1) y:CGEventGetIntegerValueField(e, POINTS)];
    return made;
}

- (CGEventRef)CGEvent {
    NSEventType type = self.type;
    if (type > NSEventTypeOtherMouseDragged) return NULL;
    CGEventRef e = CGEventCreate(NULL);
    NSPoint place = self.locationInWindow;
    NSWindow *window = self.window;
    if (window) place.x += window.frame.origin.x, place.y += window.frame.origin.y;
    CGEventSetType(e, (CGEventType)type);
    CGEventSetLocation(e, CGPointMake(place.x, NSMaxY(NSScreen.mainScreen.frame) - place.y));
    CGEventSetFlags(e, self.modifierFlags);
    CGEventSetTimestamp(e, (uint64_t)(self.timestamp * 1e9));
    CGEventSetIntegerValueField(e, WINDOW, self.windowNumber);
    if (is_key(type)) {
        CGEventSetIntegerValueField(e, KEY_CODE, self.keyCode);
        CGEventSetIntegerValueField(e, REPEATS, self.isARepeat);
        UniChar text[20];
        NSString *typed = self.characters;
        NSUInteger n = MIN(typed.length, 20);
        [typed getCharacters:text range:NSMakeRange(0, n)];
        CGEventKeyboardSetUnicodeString(e, n, text);
    } else if (type == NSEventTypeScrollWheel) {
        CGEventSetIntegerValueField(e, POINTS, (int64_t)self.scrollingDeltaY);
        CGEventSetIntegerValueField(e, POINTS + 1, (int64_t)self.scrollingDeltaX);
    } else {
        CGEventSetIntegerValueField(e, BUTTON, self.buttonNumber);
        CGEventSetIntegerValueField(e, CLICKS, self.clickCount);
    }
    return (CGEventRef)CFAutorelease(e);
}
@end
