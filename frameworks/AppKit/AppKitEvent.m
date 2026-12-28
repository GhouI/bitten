/* NSEvent. Where events come from is in AppKitEvents.m. */
#import <AppKit/AppKit.h>
#include <time.h>

@interface BNOtherEvent : NSEvent {
  @public
    short _subtype;
    NSInteger _data1, _data2;
}
@end
@implementation BNOtherEvent
- (short)subtype { return _subtype; }
- (NSInteger)data1 { return _data1; }
- (NSInteger)data2 { return _data2; }
@end
@interface BNCrossingEvent : NSEvent {
  @public
    NSInteger _eventNumber, _trackingNumber;
    void *_userData;
}
@end
@implementation BNCrossingEvent
- (NSInteger)eventNumber { return _eventNumber; }
- (NSInteger)trackingNumber { return _trackingNumber; }
- (void *)userData { return _userData; }
@end
@interface NSEvent (BittenBase)
- (void)_bn_setType:(NSEventType)type location:(NSPoint)location flags:(NSEventModifierFlags)flags
          timestamp:(NSTimeInterval)time windowNumber:(NSInteger)number;
@end

@implementation NSEvent {
  @public
    NSEventType _type;
    NSEventModifierFlags _flags;
    NSPoint _location;
    NSString *_chars, *_charsIgnoring;
    NSTimeInterval _timestamp;
    NSInteger _windowNumber, _clickCount;
    unsigned short _keyCode;
    CGFloat _dx, _dy;
    BOOL _repeat;
}
static NSPoint mouse_location;
static NSEventModifierFlags current_flags;

+ (NSEvent *)mouseEventWithType:(NSEventType)type location:(NSPoint)location modifierFlags:(NSEventModifierFlags)flags
                      timestamp:(NSTimeInterval)time windowNumber:(NSInteger)wn context:(id)context
                    eventNumber:(NSInteger)n clickCount:(NSInteger)clicks pressure:(float)pressure {
    NSEvent *e = [NSEvent new];
    e->_type = type;
    e->_location = location;
    e->_flags = flags;
    e->_timestamp = time;
    e->_windowNumber = wn;
    e->_clickCount = clicks;
    return e;
}
+ (NSEvent *)keyEventWithType:(NSEventType)type location:(NSPoint)location modifierFlags:(NSEventModifierFlags)flags
                    timestamp:(NSTimeInterval)time windowNumber:(NSInteger)wn context:(id)context
                   characters:(NSString *)chars charactersIgnoringModifiers:(NSString *)unmod
                    isARepeat:(BOOL)repeat keyCode:(unsigned short)code {
    NSEvent *e = [NSEvent new];
    e->_type = type;
    e->_location = location;
    e->_flags = flags;
    e->_timestamp = time;
    e->_windowNumber = wn;
    e->_chars = [chars copy];
    e->_charsIgnoring = [unmod copy];
    e->_repeat = repeat;
    e->_keyCode = code;
    return e;
}
- (void)_bn_setType:(NSEventType)type location:(NSPoint)location flags:(NSEventModifierFlags)flags
          timestamp:(NSTimeInterval)time windowNumber:(NSInteger)number {
    _type = type;
    _location = location;
    _flags = flags;
    _timestamp = time;
    _windowNumber = number;
}
- (NSEventType)type { return _type; }
- (NSEventModifierFlags)modifierFlags { return _flags; }
- (NSTimeInterval)timestamp { return _timestamp; }
- (NSInteger)windowNumber { return _windowNumber; }
- (NSWindow *)window {
    for (NSWindow *w in [NSApp windows])
        if (w.windowNumber == _windowNumber) return w;
    return nil;
}
- (NSPoint)locationInWindow { return _location; }
- (NSInteger)clickCount { return _clickCount; }
- (NSString *)characters { return _chars; }
- (NSString *)charactersIgnoringModifiers { return _charsIgnoring ?: _chars; }
/* The characters this key makes with other modifiers, on the US layout
 * (ANSI virtual key codes): unshifted and shifted characters per key. */
static const struct { unsigned short code; char plain, shifted; } bn_us_keys[] = {
    {0, 'a', 'A'}, {1, 's', 'S'}, {2, 'd', 'D'}, {3, 'f', 'F'}, {4, 'h', 'H'}, {5, 'g', 'G'},
    {6, 'z', 'Z'}, {7, 'x', 'X'}, {8, 'c', 'C'}, {9, 'v', 'V'}, {11, 'b', 'B'}, {12, 'q', 'Q'},
    {13, 'w', 'W'}, {14, 'e', 'E'}, {15, 'r', 'R'}, {16, 'y', 'Y'}, {17, 't', 'T'}, {18, '1', '!'},
    {19, '2', '@'}, {20, '3', '#'}, {21, '4', '$'}, {22, '6', '^'}, {23, '5', '%'}, {24, '=', '+'},
    {25, '9', '('}, {26, '7', '&'}, {27, '-', '_'}, {28, '8', '*'}, {29, '0', ')'}, {30, ']', '}'},
    {31, 'o', 'O'}, {32, 'u', 'U'}, {33, '[', '{'}, {34, 'i', 'I'}, {35, 'p', 'P'}, {37, 'l', 'L'},
    {38, 'j', 'J'}, {39, '\'', '"'}, {40, 'k', 'K'}, {41, ';', ':'}, {42, '\\', '|'}, {43, ',', '<'},
    {44, '/', '?'}, {45, 'n', 'N'}, {46, 'm', 'M'}, {47, '.', '>'}, {50, '`', '~'}, {49, ' ', ' '},
    {36, '\r', '\r'}, {48, '\t', '\t'}, {51, 0x7f, 0x7f}, {53, 0x1b, 0x1b},
};
- (NSString *)charactersByApplyingModifiers:(NSEventModifierFlags)modifiers {
    for (size_t i = 0; i < sizeof bn_us_keys / sizeof *bn_us_keys; i++) {
        if (bn_us_keys[i].code != _keyCode) continue;
        char c = (modifiers & (NSEventModifierFlagShift | NSEventModifierFlagCapsLock)) ? bn_us_keys[i].shifted
                                                                                        : bn_us_keys[i].plain;
        if ((modifiers & NSEventModifierFlagCapsLock) && !(modifiers & NSEventModifierFlagShift) &&
            !(c >= 'A' && c <= 'Z'))
            c = bn_us_keys[i].plain;
        if ((modifiers & NSEventModifierFlagControl) && ((c | 0x20) >= 'a' && (c | 0x20) <= 'z')) c = (char)(c & 0x1f);
        return [NSString stringWithFormat:@"%c", c];
    }
    /* Keys outside the table (arrows, function keys): what the event carries. */
    return self.charactersIgnoringModifiers ?: @"";
}
- (BOOL)isARepeat { return _repeat; }
- (unsigned short)keyCode { return _keyCode; }
- (CGFloat)scrollingDeltaX { return _dx; }
- (CGFloat)scrollingDeltaY { return _dy; }
- (CGFloat)deltaX { return _dx; }
- (CGFloat)deltaY { return _dy; }
- (BOOL)hasPreciseScrollingDeltas { return YES; }
- (NSInteger)buttonNumber {
    switch (_type) {
    case NSEventTypeRightMouseDown: case NSEventTypeRightMouseUp: case NSEventTypeRightMouseDragged: return 1;
    case NSEventTypeOtherMouseDown: case NSEventTypeOtherMouseUp: case NSEventTypeOtherMouseDragged: return 2;
    default: return 0;
    }
}
+ (NSPoint)mouseLocation { return mouse_location; }
+ (NSEventModifierFlags)modifierFlags { return current_flags; }
+ (void)_bn_setMouseLocation:(NSPoint)p flags:(NSEventModifierFlags)f {
    mouse_location = p;
    current_flags = f;
}
- (void)_bn_setScrollDeltaX:(CGFloat)dx y:(CGFloat)dy {
    _dx = dx;
    _dy = dy;
}
/* What every event answers, whatever its type; the rest are the answers of a
 * device without pressure or gestures. */
- (NSGraphicsContext *)context { return nil; }
- (CGFloat)deltaZ { return 0; }
- (const void *)eventRef { return NULL; }
- (NSInteger)stage { return 0; }
- (CGFloat)stageTransition { return 0; }
- (NSEventMask)associatedEventsMask { return 0; }
- (NSInteger)pressureBehavior { return 0; }
+ (BOOL)isSwipeTrackingFromScrollEventsEnabled { return NO; }
- (NSInteger)_scrollPhase { return 0; }
- (id)copyWithZone:(NSZone *)zone { return self; } /* events never change */
+ (NSEvent *)otherEventWithType:(NSEventType)type location:(NSPoint)location modifierFlags:(NSEventModifierFlags)flags
                      timestamp:(NSTimeInterval)time windowNumber:(NSInteger)number context:(id)context
                        subtype:(short)subtype data1:(NSInteger)d1 data2:(NSInteger)d2 {
    BNOtherEvent *e = [BNOtherEvent new];
    [e _bn_setType:type location:location flags:flags timestamp:time windowNumber:number];
    e->_subtype = subtype;
    e->_data1 = d1;
    e->_data2 = d2;
    return e;
}
+ (NSEvent *)enterExitEventWithType:(NSEventType)type location:(NSPoint)location modifierFlags:(NSEventModifierFlags)flags
                          timestamp:(NSTimeInterval)time windowNumber:(NSInteger)number context:(id)context
                        eventNumber:(NSInteger)event trackingNumber:(NSInteger)tracking userData:(void *)data {
    BNCrossingEvent *e = [BNCrossingEvent new];
    [e _bn_setType:type location:location flags:flags timestamp:time windowNumber:number];
    e->_eventNumber = event;
    e->_trackingNumber = tracking;
    e->_userData = data;
    return e;
}
- (NSInteger)data1 { return 0; }
- (NSInteger)data2 { return 0; }
/* No tablet and no touch surface. */
- (NSInteger)absoluteX { return 0; }
- (NSInteger)absoluteY { return 0; }
- (NSInteger)absoluteZ { return 0; }
- (NSUInteger)buttonMask { return 0; }
- (NSPoint)tilt { return NSZeroPoint; }
- (float)rotation { return 0; }
- (float)tangentialPressure { return 0; }
- (id)vendorDefined { return nil; }
- (NSUInteger)vendorID { return 0; }
- (NSUInteger)tabletID { return 0; }
- (NSUInteger)pointingDeviceID { return 0; }
- (NSUInteger)systemTabletID { return 0; }
- (NSUInteger)vendorPointingDeviceType { return 0; }
- (NSUInteger)pointingDeviceSerialNumber { return 0; }
- (unsigned long long)uniqueID { return 0; }
- (NSUInteger)capabilityMask { return 0; }
- (NSInteger)pointingDeviceType { return 0; }
- (BOOL)isEnteringProximity { return NO; }
- (NSUInteger)deviceID { return 0; }
- (NSSet *)touchesMatchingPhase:(NSUInteger)phase inView:(NSView *)view { return [NSSet set]; }
- (NSSet *)allTouches { return [NSSet set]; }
static BOOL coalescing = YES;
+ (BOOL)isMouseCoalescingEnabled { return coalescing; }
+ (void)setMouseCoalescingEnabled:(BOOL)enabled { coalescing = enabled; }
/* Buttons held down now (bit 0 left, bit 1 right, bit 2 middle), from the events the
 * display has delivered (AppKitEvents.m). */
NSUInteger bn_pressed_buttons;
+ (NSUInteger)pressedMouseButtons { return bn_pressed_buttons; }
+ (NSTimeInterval)doubleClickInterval { return 0.4; }
+ (NSTimeInterval)keyRepeatDelay { return 0.5; }
+ (NSTimeInterval)keyRepeatInterval { return 0.05; }
+ (NSEvent *)eventWithCGEvent:(CGEventRef)event { return nil; }
+ (void)startPeriodicEventsAfterDelay:(NSTimeInterval)delay withPeriod:(NSTimeInterval)period {}
+ (void)stopPeriodicEvents {}
- (CGEventRef)CGEvent { return NULL; }
- (NSInteger)eventNumber { return 0; }
- (float)pressure {
    switch (self.type) {
    case NSEventTypeLeftMouseDown: case NSEventTypeLeftMouseDragged:
    case NSEventTypeRightMouseDown: case NSEventTypeRightMouseDragged:
    case NSEventTypeOtherMouseDown: case NSEventTypeOtherMouseDragged: return 1;
    default: return 0;
    }
}
/* Scroll gestures: a wheel here has no phases or momentum. */
- (NSUInteger)phase { return 0; }
- (NSUInteger)momentumPhase { return 0; }
- (BOOL)isDirectionInvertedFromDevice { return NO; }
/* Tracking loops need events delivered while the caller waits; here the
 * loop ends at once, as if the mouse had been released. */
- (void)trackSwipeEventWithOptions:(NSUInteger)options dampenAmountThresholdMin:(CGFloat)minDampenThreshold
                               max:(CGFloat)maxDampenThreshold
                      usingHandler:(void (^)(CGFloat, NSUInteger, BOOL, BOOL *))handler {}
@end

/* The gesture queries: this display reports no trackpad touches. */
@interface NSTouch : NSObject
@end

@implementation NSTouch
- (id)identity { return self; }
- (NSUInteger)phase { return 0; }
- (NSPoint)normalizedPosition { return NSZeroPoint; }
- (BOOL)isResting { return NO; }
- (id)device { return nil; }
- (NSSize)deviceSize { return NSZeroSize; }
@end
