/* What cross-platform toolkits (Qt's Cocoa plug-in, VLC's interface) ask of
 * AppKit beyond the everyday API: screen depths, other-purpose events,
 * tablet and gesture responders, modal sessions one step at a time, CMYK and
 * pattern queries on colours, content borders, printing panels, and the
 * font panel, colour sampler and combo box. Hardware that is not here
 * (tablets, trackpads, printers) reports nothing. */
#import <AppKit/AppKit.h>
#import "AppKitControlsPrivate.h"
#include <math.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <string.h>

static id get(id o, const void *k) { return objc_getAssociatedObject(o, k); }
static void put(id o, const void *k, id v) { objc_setAssociatedObject(o, k, v, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
#define KEEP_OBJ(type, name, setName)                              \
    static const char k_##name;                                    \
    -(type)name { return get(self, &k_##name); }                   \
    -(void)setName:(type)v { put(self, &k_##name, v); }
#define KEEP_NUM(type, name, setName, initial, unbox)              \
    static const char k_##name;                                    \
    -(type)name { NSNumber *n = get(self, &k_##name); return n ? (type)n.unbox : (initial); } \
    -(void)setName:(type)v { put(self, &k_##name, @(v)); }

/* ---- screens and depths ---- */

/* A window depth: bits per sample, bits per pixel in the low byte's place,
 * and the colour model above them. 0x208 is 24-bit RGB. */
enum { BNDepth24RGB = 0x208 };
typedef int BNWindowDepth;
NSInteger NSBitsPerSampleFromDepth(BNWindowDepth depth) { return depth & 0xff; }
NSInteger NSBitsPerPixelFromDepth(BNWindowDepth depth) {
    NSInteger bits = depth & 0xff;
    switch (depth >> 8) {
    case 1: return bits;           /* grey */
    case 2: return bits * 3;       /* RGB */
    }
    return bits * 4;
}
BOOL NSPlanarFromDepth(BNWindowDepth depth) { return NO; }
NSString *NSColorSpaceFromDepth(BNWindowDepth depth) {
    return depth >> 8 == 1 ? @"NSCalibratedWhiteColorSpace" : @"NSCalibratedRGBColorSpace";
}
BNWindowDepth NSBestDepth(NSString *space, NSInteger bps, NSInteger bpp, BOOL planar, BOOL *exact) {
    if (exact) *exact = bps == 8 && bpp == 24;
    return BNDepth24RGB;
}

CFDataRef CGColorSpaceCopyICCData(CGColorSpaceRef space);
@implementation NSScreen (BittenToolkit)
+ (BOOL)screensHaveSeparateSpaces { return YES; }
- (int)depth { return BNDepth24RGB; }
- (const int *)supportedWindowDepths {
    static const int depths[] = {BNDepth24RGB, 0};
    return depths;
}
- (NSColorSpace *)colorSpace { return [NSColorSpace sRGBColorSpace]; }
- (BOOL)canRepresentDisplayGamut:(NSInteger)gamut { return gamut == 1; }
- (NSRect)convertRectToBacking:(NSRect)r {
    CGFloat s = self.backingScaleFactor;
    return NSMakeRect(r.origin.x * s, r.origin.y * s, r.size.width * s, r.size.height * s);
}
- (NSRect)convertRectFromBacking:(NSRect)r {
    CGFloat s = 1 / self.backingScaleFactor;
    return NSMakeRect(r.origin.x * s, r.origin.y * s, r.size.width * s, r.size.height * s);
}
@end

/* ---- events ---- */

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
@implementation NSEvent (BittenToolkit)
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
@end

/* Gestures and tablets travel up the responder chain like other events. */
@implementation NSResponder (BittenToolkit)
#define UP(sel) -(void)sel:(NSEvent *)event { [self.nextResponder sel:event]; }
UP(magnifyWithEvent) UP(smartMagnifyWithEvent) UP(rotateWithEvent) UP(swipeWithEvent) UP(beginGestureWithEvent)
UP(endGestureWithEvent) UP(tabletPoint) UP(tabletProximity) UP(touchesBeganWithEvent) UP(touchesMovedWithEvent)
UP(touchesEndedWithEvent) UP(touchesCancelledWithEvent) UP(pressureChangeWithEvent)
- (BOOL)tryToPerform:(SEL)action with:(id)object {
    for (NSResponder *r = self; r; r = r.nextResponder) {
        if (![r respondsToSelector:action]) continue;
        ((void (*)(id, SEL, id))objc_msgSend)(r, action, object);
        return YES;
    }
    return NO;
}
@end

@implementation NSView (BittenToolkit)
KEEP_NUM(NSUInteger, allowedTouchTypes, setAllowedTouchTypes, 0, unsignedIntegerValue)
- (void)removeFromSuperviewWithoutNeedingDisplay { [self removeFromSuperview]; }
- (void)displayRectIgnoringOpacity:(NSRect)rect inContext:(NSGraphicsContext *)context {
    if (!context) return;
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:context];
    [self drawRect:rect];
    [NSGraphicsContext restoreGraphicsState];
}
- (void)dragImage:(NSImage *)image at:(NSPoint)at offset:(NSSize)offset event:(NSEvent *)event
       pasteboard:(NSPasteboard *)pasteboard source:(id)source slideBack:(BOOL)slideBack {
    NSMutableArray *items = [NSMutableArray array];
    for (NSPasteboardItem *from in pasteboard.pasteboardItems) {
        NSPasteboardItem *copy = [NSPasteboardItem new];
        for (NSPasteboardType type in from.types) {
            NSData *data = [from dataForType:type];
            if (data) [copy setData:data forType:type];
        }
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:(id)copy];
        NSSize size = image ? image.size : NSMakeSize(1, 1);
        [item setDraggingFrame:NSMakeRect(at.x, at.y, size.width, size.height) contents:items.count ? nil : image];
        [items addObject:item];
    }
    if (items.count) [self beginDraggingSessionWithItems:items event:event source:source];
}
@end

/* ---- modal sessions ---- */

@interface BNModalSession : NSObject {
  @public
    NSWindow *window;
    BOOL ended;
}
@end
@implementation BNModalSession
@end
@interface NSApplication (BittenModalSteps)
- (void)_bn_pushModal:(NSWindow *)window;
- (NSModalResponse)_bn_stepModal;
- (void)_bn_popModal;
@end
@implementation NSApplication (BittenToolkit)
- (void *)beginModalSessionForWindow:(NSWindow *)window {
    BNModalSession *s = [BNModalSession new];
    s->window = window;
    [self _bn_pushModal:window];
    [window makeKeyAndOrderFront:nil];
    return (__bridge_retained void *)s;
}
- (NSModalResponse)runModalSession:(void *)session { return session ? [self _bn_stepModal] : NSModalResponseStop; }
- (void)endModalSession:(void *)session {
    if (!session) return;
    BNModalSession *s = (__bridge_transfer BNModalSession *)session;
    if (!s->ended) [self _bn_popModal];
    s->ended = YES;
}
- (void)beginSheet:(NSWindow *)sheet modalForWindow:(NSWindow *)window modalDelegate:(id)delegate
       didEndSelector:(SEL)didEnd contextInfo:(void *)info {
    void (^done)(NSModalResponse) = ^(NSModalResponse code) {
        if (delegate && didEnd)
            ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, didEnd, sheet, code, info);
    };
    if (window) [window beginSheet:sheet completionHandler:done];
    else done([self runModalForWindow:sheet]);
}
@end

/* ---- windows ---- */

@implementation NSWindow (BittenToolkit)
static const char k_borders, k_file;
- (instancetype)initWithContentRect:(NSRect)rect styleMask:(NSWindowStyleMask)style backing:(NSBackingStoreType)backing
                              defer:(BOOL)defer screen:(NSScreen *)screen {
    NSPoint o = screen ? screen.frame.origin : NSZeroPoint;
    return [self initWithContentRect:NSOffsetRect(rect, o.x, o.y) styleMask:style backing:backing defer:defer];
}
- (CGFloat)contentBorderThicknessForEdge:(NSRectEdge)edge { return [get(self, &k_borders)[@(edge)] doubleValue]; }
- (void)setContentBorderThickness:(CGFloat)thickness forEdge:(NSRectEdge)edge {
    NSMutableDictionary *d = get(self, &k_borders);
    if (!d) put(self, &k_borders, d = [NSMutableDictionary dictionary]);
    d[@(edge)] = @(thickness);
}
- (BOOL)autorecalculatesContentBorderThicknessForEdge:(NSRectEdge)edge { return NO; }
- (void)setAutorecalculatesContentBorderThickness:(BOOL)flag forEdge:(NSRectEdge)edge {}
- (NSString *)representedFilename { return get(self, &k_file) ?: @""; }
- (void)setRepresentedFilename:(NSString *)path { put(self, &k_file, [path copy]); }
- (void)setTitleWithRepresentedFilename:(NSString *)path {
    self.representedFilename = path;
    self.title = path.lastPathComponent ?: @"";
}
- (BOOL)setWindowFrameAutosaveName:(NSString *)name { return [self setFrameAutosaveName:name]; }
@end

@implementation NSMenu (BittenToolkit)
- (NSInteger)indexOfItemWithSubmenu:(NSMenu *)submenu {
    NSInteger i = 0;
    for (NSMenuItem *item in self.itemArray) {
        if (item.submenu == submenu) return i;
        i++;
    }
    return -1;
}
- (void)submenuAction:(id)sender {}
@end

/* ---- colours ---- */

@implementation NSColor (BittenToolkit)
+ (NSColor *)colorWithDeviceCyan:(CGFloat)c magenta:(CGFloat)m yellow:(CGFloat)y black:(CGFloat)k alpha:(CGFloat)a {
    return [NSColor colorWithDeviceRed:(1 - c) * (1 - k) green:(1 - m) * (1 - k) blue:(1 - y) * (1 - k) alpha:a];
}
- (void)getCyan:(CGFloat *)c magenta:(CGFloat *)m yellow:(CGFloat *)y black:(CGFloat *)k alpha:(CGFloat *)a {
    CGFloat r = self.redComponent, g = self.greenComponent, b = self.blueComponent;
    CGFloat key = 1 - fmax(r, fmax(g, b)), rest = 1 - key;
    if (c) *c = rest > 0 ? (rest - r) / rest : 0;
    if (m) *m = rest > 0 ? (rest - g) / rest : 0;
    if (y) *y = rest > 0 ? (rest - b) / rest : 0;
    if (k) *k = key;
    if (a) *a = self.alphaComponent;
}
- (void)getWhite:(CGFloat *)white alpha:(CGFloat *)alpha {
    if (white) *white = self.whiteComponent;
    if (alpha) *alpha = self.alphaComponent;
}
/* NSColorTypeComponentBased 0, Pattern 1, Catalog 2. */
- (NSInteger)type { return 0; }
- (NSColor *)colorUsingType:(NSInteger)type {
    return type == 0 ? [NSColor colorWithSRGBRed:self.redComponent green:self.greenComponent blue:self.blueComponent
                                           alpha:self.alphaComponent] : nil;
}
- (NSString *)catalogNameComponent { return @"System"; }
+ (NSColor *)unemphasizedSelectedTextColor { return [NSColor textColor]; }
+ (NSUInteger)currentControlTint { return 1; } /* NSBlueControlTint */
@end
@implementation NSColorSpace (BittenToolkit)
static const char k_icc;
+ (NSColorSpace *)genericCMYKColorSpace { return [NSColorSpace sRGBColorSpace]; }
- (instancetype)initWithICCProfileData:(NSData *)data {
    /* The profile's own colour space, at offset 16: RGB and grey are kept,
     * others are not converted here. */
    if (data.length < 128) return nil;
    const char *model = (const char *)data.bytes + 16;
    BOOL grey = !memcmp(model, "GRAY", 4);
    if (!grey && memcmp(model, "RGB ", 4)) return nil;
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(grey ? kCGColorSpaceGenericGrayGamma2_2 : kCGColorSpaceSRGB);
    self = [self initWithCGColorSpace:cs];
    CGColorSpaceRelease(cs);
    if (self) put(self, &k_icc, [data copy]);
    return self;
}
- (NSData *)ICCProfileData {
    NSData *given = get(self, &k_icc);
    return given ?: (__bridge_transfer NSData *)CGColorSpaceCopyICCData(self.CGColorSpace);
}
@end

/* ---- cells and controls ---- */

@implementation NSCell (BittenToolkit)
- (BOOL)startTrackingAt:(NSPoint)start inView:(NSView *)view { return YES; }
- (BOOL)continueTracking:(NSPoint)last at:(NSPoint)at inView:(NSView *)view { return YES; }
- (void)stopTracking:(NSPoint)last at:(NSPoint)stop inView:(NSView *)view mouseIsUp:(BOOL)up {}
- (BOOL)showsFirstResponder { return [get(self, @selector(showsFirstResponder)) boolValue]; }
- (void)setShowsFirstResponder:(BOOL)b { put(self, @selector(showsFirstResponder), @(b)); }
- (void)performClick:(id)sender {
    id view = self.controlView;
    if (self.isEnabled && self.action) [NSApp sendAction:self.action to:self.target from:view ?: self];
}
@end
@implementation NSPopUpButtonCell (BittenToolkit)
KEEP_NUM(NSInteger, arrowPosition, setArrowPosition, 2, integerValue)
- (void)performClickWithFrame:(NSRect)frame inView:(NSView *)view {
    [self.menu popUpMenuPositioningItem:self.selectedItem atLocation:frame.origin inView:view];
}
@end
@implementation NSSlider (BittenToolkit)
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)index {
    NSRect b = self.bounds;
    NSInteger n = [(id)self respondsToSelector:@selector(numberOfTickMarks)]
        ? ((NSInteger (*)(id, SEL))objc_msgSend)(self, @selector(numberOfTickMarks)) : 0;
    if (index < 0 || index >= n) return NSZeroRect;
    CGFloat inset = 8, at = n > 1 ? (CGFloat)index / (n - 1) : 0.5;
    if (b.size.width >= b.size.height)
        return NSMakeRect(b.origin.x + inset + at * (b.size.width - 2 * inset), b.origin.y, 1, 7);
    return NSMakeRect(b.origin.x, b.origin.y + inset + at * (b.size.height - 2 * inset), 7, 1);
}
@end
@implementation NSSliderCell (BittenToolkit)
- (NSRect)rectOfTickMarkAtIndex:(NSInteger)index { return [(id)self.controlView rectOfTickMarkAtIndex:index]; }
- (void)drawTickMarks {
    NSSlider *slider = (id)self.controlView;
    if (![slider isKindOfClass:[NSSlider class]]) return;
    [[NSColor tertiaryLabelColor] setFill];
    for (NSInteger i = 0;; i++) {
        NSRect r = [slider rectOfTickMarkAtIndex:i];
        if (NSIsEmptyRect(r)) break;
        NSRectFill(r);
    }
}
- (NSRect)trackRect { return self.controlView.bounds; }
@end
@implementation NSScroller (BittenToolkit)
/* NSScrollerPart: NoPart 0, DecrementPage 1, Knob 2, IncrementPage 3, KnobSlot 6. */
- (NSRect)rectForPart:(NSUInteger)part {
    NSRect b = self.bounds;
    BOOL vertical = b.size.height >= b.size.width;
    CGFloat length = vertical ? b.size.height : b.size.width;
    CGFloat knob = fmax(20, length * self.knobProportion), at = (length - knob) * self.doubleValue;
    CGFloat from, to;
    switch (part) {
    case 1: from = 0; to = at; break;
    case 2: from = at; to = at + knob; break;
    case 3: from = at + knob; to = length; break;
    case 6: return b;
    default: return NSZeroRect;
    }
    return vertical ? NSMakeRect(b.origin.x, b.origin.y + from, b.size.width, to - from)
                    : NSMakeRect(b.origin.x + from, b.origin.y, to - from, b.size.height);
}
- (void)drawKnobSlotInRect:(NSRect)rect highlight:(BOOL)highlight {
    [[[NSColor labelColor] colorWithAlphaComponent:0.06] setFill];
    NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
}
- (NSUInteger)hitPart { return 0; }
@end
@implementation NSFontManager (BittenToolkit)
- (NSString *)localizedNameForFamily:(NSString *)family face:(NSString *)face {
    return face.length ? [NSString stringWithFormat:@"%@ %@", family, face] : family;
}
@end
@implementation NSProgressIndicator (BittenToolkit)
- (void)startAnimation { [self startAnimation:nil]; }
- (void)stopAnimation { [self stopAnimation:nil]; }
@end

@implementation NSStepperCell
- (instancetype)init {
    if ((self = [super init])) {
        _maxValue = 59;
        _increment = 1;
        _valueWraps = _autorepeat = YES;
    }
    return self;
}
- (NSSize)cellSize { return NSMakeSize(19, 27); }
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    NSBezierPath *box = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(frame, 2.5, 1.5) xRadius:4 yRadius:4];
    [[NSColor controlColor] setFill];
    [box fill];
    [[NSColor separatorColor] setStroke];
    [box stroke];
    CGFloat x = NSMidX(frame), y = NSMidY(frame), up = view.isFlipped ? -1 : 1;
    [[NSColor controlTextColor] setStroke];
    for (int s = -1; s <= 1; s += 2) {
        NSBezierPath *arrow = [NSBezierPath bezierPath];
        [arrow moveToPoint:NSMakePoint(x - 3, y + s * up * 4)];
        [arrow lineToPoint:NSMakePoint(x, y + s * up * 7)];
        [arrow lineToPoint:NSMakePoint(x + 3, y + s * up * 4)];
        [arrow stroke];
    }
}
@end

/* ---- the combo box ---- */

NSNotificationName const NSComboBoxSelectionDidChangeNotification = @"NSComboBoxSelectionDidChangeNotification";
NSNotificationName const NSComboBoxSelectionIsChangingNotification = @"NSComboBoxSelectionIsChangingNotification";
NSNotificationName const NSComboBoxWillPopUpNotification = @"NSComboBoxWillPopUpNotification";
NSNotificationName const NSComboBoxWillDismissNotification = @"NSComboBoxWillDismissNotification";

@interface NSComboBoxCell : NSTextFieldCell
@end
static NSRect combo_button(NSRect frame) {
    CGFloat w = fmin(18, frame.size.width);
    return NSMakeRect(NSMaxX(frame) - w - 1, frame.origin.y + 1, w, fmax(0, frame.size.height - 2));
}
static void draw_combo_button(NSRect frame, BOOL flipped, BOOL enabled, BOOL pressed) {
    NSRect r = combo_button(frame);
    NSColor *fill = enabled ? [NSColor controlAccentColor] : [NSColor quaternaryLabelColor];
    [(pressed ? [fill blendedColorWithFraction:0.2 ofColor:NSColor.blackColor] ?: fill : fill) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:4 yRadius:4] fill];
    CGFloat x = NSMidX(r), y = NSMidY(r), down = flipped ? 1 : -1;
    NSBezierPath *arrow = [NSBezierPath bezierPath];
    [arrow moveToPoint:NSMakePoint(x - 3.5, y - down * 1.5)];
    [arrow lineToPoint:NSMakePoint(x, y + down * 2)];
    [arrow lineToPoint:NSMakePoint(x + 3.5, y - down * 1.5)];
    [[NSColor whiteColor] setStroke];
    arrow.lineWidth = 1.5;
    [arrow stroke];
}

@interface NSControl (BittenDefaultCell)
+ (Class)_bn_defaultCellClass;
@end
@interface NSComboBox : NSTextField
@property BOOL usesDataSource, completes, hasVerticalScroller, buttonBordered;
@property (nullable, weak) id dataSource;
@property NSInteger numberOfVisibleItems;
@property CGFloat itemHeight;
@property NSSize intercellSpacing;
@property (readonly) NSInteger indexOfSelectedItem, numberOfItems;
@property (nullable, readonly) id objectValueOfSelectedItem;
@property (readonly, copy) NSArray *objectValues;
- (void)selectItemAtIndex:(NSInteger)index;
@end
@implementation NSComboBox {
    NSMutableArray *_items;
    NSInteger _selected;
}
- (NSMutableArray *)_bn_items {
    if (!_items) {
        _items = [NSMutableArray array];
        _selected = -1;
    }
    return _items;
}
- (NSInteger)numberOfItems {
    if (_usesDataSource) {
        id s = _dataSource;
        return [s respondsToSelector:@selector(numberOfItemsInComboBox:)]
            ? ((NSInteger (*)(id, SEL, id))objc_msgSend)(s, @selector(numberOfItemsInComboBox:), self) : 0;
    }
    return (NSInteger)self._bn_items.count;
}
- (id)itemObjectValueAtIndex:(NSInteger)i {
    if (i < 0 || i >= self.numberOfItems) return nil;
    if (_usesDataSource)
        return ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(_dataSource, @selector(comboBox:objectValueForItemAtIndex:), self, i);
    return self._bn_items[(NSUInteger)i];
}
- (NSArray *)objectValues { return [self._bn_items copy]; }
- (void)addItemWithObjectValue:(id)v { [self._bn_items addObject:v]; }
- (void)addItemsWithObjectValues:(NSArray *)a { [self._bn_items addObjectsFromArray:a]; }
- (void)insertItemWithObjectValue:(id)v atIndex:(NSInteger)i { [self._bn_items insertObject:v atIndex:(NSUInteger)i]; }
- (void)removeAllItems {
    [self._bn_items removeAllObjects];
    _selected = -1;
}
- (void)removeItemAtIndex:(NSInteger)i {
    [self._bn_items removeObjectAtIndex:(NSUInteger)i];
    if (_selected == i) _selected = -1;
    else if (_selected > i) _selected--;
}
- (void)removeItemWithObjectValue:(id)v {
    NSUInteger i = [self._bn_items indexOfObject:v];
    if (i != NSNotFound) [self removeItemAtIndex:(NSInteger)i];
}
- (NSInteger)indexOfItemWithObjectValue:(id)v {
    NSUInteger i = [self._bn_items indexOfObject:v];
    return i == NSNotFound ? NSNotFound : (NSInteger)i;
}
- (NSInteger)indexOfSelectedItem { [self _bn_items]; return _selected; }
- (id)objectValueOfSelectedItem { return [self itemObjectValueAtIndex:self.indexOfSelectedItem]; }
- (void)selectItemAtIndex:(NSInteger)i {
    [self _bn_items];
    if (i < 0 || i >= self.numberOfItems || i == _selected) return;
    _selected = i;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSComboBoxSelectionDidChangeNotification object:self];
}
- (void)selectItemWithObjectValue:(id)v {
    NSInteger i = [self indexOfItemWithObjectValue:v];
    if (i != NSNotFound) [self selectItemAtIndex:i];
}
- (void)deselectItemAtIndex:(NSInteger)i { if (_selected == i) _selected = -1; }
- (void)reloadData { self.needsDisplay = YES; }
- (void)noteNumberOfItemsChanged { self.needsDisplay = YES; }
- (void)scrollItemAtIndexToTop:(NSInteger)i {}
- (void)scrollItemAtIndexToVisible:(NSInteger)i {}
+ (Class)_bn_defaultCellClass {
    Class usual = [super _bn_defaultCellClass];
    return usual == [NSTextFieldCell class] ? (Class)[NSComboBoxCell class] : usual;
}
- (NSRect)_bn_button { return combo_button(self.bounds); }
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    draw_combo_button(self.bounds, self.isFlipped, self.isEnabled, NO);
}
- (void)_bn_choose:(NSMenuItem *)item {
    [self selectItemAtIndex:item.tag];
    self.objectValue = [self itemObjectValueAtIndex:item.tag];
    if (self.action) [NSApp sendAction:self.action to:self.target from:self];
}
- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (!self.isEnabled || !NSPointInRect(p, self._bn_button)) { [super mouseDown:event]; return; }
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center postNotificationName:NSComboBoxWillPopUpNotification object:self];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    for (NSInteger i = 0, n = self.numberOfItems; i < n; i++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:[[self itemObjectValueAtIndex:i] description] ?: @""
                                                      action:@selector(_bn_choose:) keyEquivalent:@""];
        item.target = self;
        item.tag = i;
        item.state = i == self.indexOfSelectedItem;
        [menu addItem:item];
    }
    menu.minimumWidth = self.bounds.size.width;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, self.isFlipped ? NSMaxY(self.bounds) : 0) inView:self];
    [center postNotificationName:NSComboBoxWillDismissNotification object:self];
}
@end
/* Qt draws combo boxes with the cell alone, and presses its button through
 * the private _buttonCell. */
@implementation NSComboBoxCell {
    NSButtonCell *_button;
}
- (NSButtonCell *)_buttonCell {
    if (!_button) _button = [[NSButtonCell alloc] initTextCell:@""];
    return _button;
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    [super drawWithFrame:frame inView:view];
    draw_combo_button(frame, NSGraphicsContext.currentContext.isFlipped, self.isEnabled, _button.isHighlighted);
}
- (NSRect)drawingRectForBounds:(NSRect)bounds {
    NSRect r = [super drawingRectForBounds:bounds];
    r.size.width = fmax(0, r.size.width - combo_button(bounds).size.width);
    return r;
}
@end

/* ---- the font panel and the colour sampler ---- */

@interface NSFontPanel : NSPanel
@property (nullable, strong) NSView *accessoryView;
@property (getter=isEnabled) BOOL enabled;
@end
static NSFontPanel *font_panel;
@implementation NSFontPanel {
    NSFont *_font;
}
+ (NSFontPanel *)sharedFontPanel {
    if (!font_panel) {
        font_panel = [[NSFontPanel alloc] initWithContentRect:NSMakeRect(200, 200, 445, 270)
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                              NSWindowStyleMaskResizable | 1 << 4 /* utility window */
                                                      backing:NSBackingStoreBuffered defer:YES];
        font_panel.title = @"Fonts";
        font_panel.enabled = YES;
        font_panel.releasedWhenClosed = NO;
    }
    return font_panel;
}
+ (BOOL)sharedFontPanelExists { return font_panel != nil; }
- (void)setPanelFont:(NSFont *)font isMultiple:(BOOL)multiple { _font = font; }
- (NSFont *)panelConvertFont:(NSFont *)font { return _font ?: font; }
- (BOOL)worksWhenModal { return YES; }
- (void)reloadDefaultFontFamilies {}
@end

/* There is no way to pick a pixel off other windows here: the user's
 * "cancelled" answer, delivered as AppKit does, after this call returns. */
@interface NSColorSampler : NSObject
@end
@implementation NSColorSampler
- (void)showSamplerWithSelectionHandler:(void (^)(NSColor *))handler {
    dispatch_async(dispatch_get_main_queue(), ^{ handler(nil); });
}
@end

/* ---- printing ---- */

/* Settings live in the dictionary; there are no printers, so both panels
 * answer "cancelled". */
NSString *const NSPrintJobDisposition = @"NSPrintJobDisposition";
NSString *const NSPrintJobSavingURL = @"NSPrintJobSavingURL";
NSString *const NSPrintSpoolJob = @"NSPrintSpoolJob";
NSString *const NSPrintSaveJob = @"NSPrintSaveJob";
NSString *const NSPrintPreviewJob = @"NSPrintPreviewJob";
NSString *const NSPrintCancelJob = @"NSPrintCancelJob";

extern int PMCreateSession(void **);
extern int PMCreatePageFormat(void **);
extern int PMCreatePrintSettings(void **);

@interface NSPrintInfo : NSObject <NSCopying>
@property NSSize paperSize;
@property (copy) NSString *paperName, *jobDisposition;
@property NSInteger orientation;
@property CGFloat scalingFactor, leftMargin, rightMargin, topMargin, bottomMargin;
@property (getter=isHorizontallyCentered) BOOL horizontallyCentered;
@property (getter=isVerticallyCentered) BOOL verticallyCentered;
@property NSUInteger horizontalPagination, verticalPagination;
@property (strong) id printer;
@end
@implementation NSPrintInfo {
    NSMutableDictionary *_dictionary;
    void *_session, *_format, *_settings;
}
static NSPrintInfo *shared_info;
+ (NSPrintInfo *)sharedPrintInfo { return shared_info ?: (shared_info = [NSPrintInfo new]); }
+ (void)setSharedPrintInfo:(NSPrintInfo *)info { shared_info = info; }
+ (id)defaultPrinter { return nil; }
- (instancetype)init { return [self initWithDictionary:@{}]; }
- (instancetype)initWithDictionary:(NSDictionary *)d {
    if ((self = [super init])) {
        _dictionary = [d mutableCopy] ?: [NSMutableDictionary dictionary];
        _paperSize = NSMakeSize(612, 792);
        _paperName = @"na-letter";
        _jobDisposition = NSPrintSpoolJob;
        _scalingFactor = 1;
        _leftMargin = _rightMargin = 72;
        _topMargin = _bottomMargin = 90;
        _horizontallyCentered = _verticallyCentered = YES;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSPrintInfo *c = [[NSPrintInfo alloc] initWithDictionary:_dictionary];
    c.paperSize = _paperSize;
    c.paperName = _paperName;
    c.jobDisposition = _jobDisposition;
    c.orientation = _orientation;
    c.scalingFactor = _scalingFactor;
    c.leftMargin = _leftMargin;
    c.rightMargin = _rightMargin;
    c.topMargin = _topMargin;
    c.bottomMargin = _bottomMargin;
    c.horizontallyCentered = _horizontallyCentered;
    c.verticallyCentered = _verticallyCentered;
    c.horizontalPagination = _horizontalPagination;
    c.verticalPagination = _verticalPagination;
    return c;
}
- (NSMutableDictionary *)dictionary { return _dictionary; }
- (NSMutableDictionary *)printSettings { return _dictionary; }
- (NSRect)imageablePageBounds { return NSMakeRect(18, 18, _paperSize.width - 36, _paperSize.height - 36); }
- (void)setUpPrintOperationDefaultValues {}
- (void *)PMPrintSession {
    if (!_session ) PMCreateSession(&_session);
    return _session;
}
- (void *)PMPageFormat {
    if (!_format ) PMCreatePageFormat(&_format);
    return _format;
}
- (void *)PMPrintSettings {
    if (!_settings ) PMCreatePrintSettings(&_settings);
    return _settings;
}
- (void)updateFromPMPageFormat {}
- (void)updateFromPMPrintSettings {}
- (void)dealloc {
    if (_session) CFRelease(_session);
    if (_format) CFRelease(_format);
    if (_settings) CFRelease(_settings);
}
@end

static void panel_ended(id panel, id delegate, SEL ended, void *info) {
    if (delegate && ended)
        dispatch_async(dispatch_get_main_queue(), ^{
            ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, ended, panel, NSModalResponseCancel, info);
        });
}
@interface NSPrintPanel : NSObject
@property NSUInteger options;
@property (copy) NSString *helpAnchor, *jobStyleHint;
@end
@implementation NSPrintPanel {
    NSMutableArray *_accessories;
}
+ (NSPrintPanel *)printPanel { return [NSPrintPanel new]; }
- (NSArray *)accessoryControllers { return [_accessories copy] ?: @[]; }
- (void)addAccessoryController:(id)c { if (!_accessories) _accessories = [NSMutableArray array]; [_accessories addObject:c]; }
- (void)removeAccessoryController:(id)c { [_accessories removeObject:c]; }
- (NSInteger)runModal { return NSModalResponseCancel; }
- (NSInteger)runModalWithPrintInfo:(NSPrintInfo *)info { return NSModalResponseCancel; }
- (void)beginSheetWithPrintInfo:(NSPrintInfo *)info modalForWindow:(NSWindow *)window delegate:(id)delegate
                 didEndSelector:(SEL)ended contextInfo:(void *)context { panel_ended(self, delegate, ended, context); }
@end
@interface NSPageLayout : NSObject
@end
@implementation NSPageLayout
+ (NSPageLayout *)pageLayout { return [NSPageLayout new]; }
- (NSInteger)runModal { return NSModalResponseCancel; }
- (NSInteger)runModalWithPrintInfo:(NSPrintInfo *)info { return NSModalResponseCancel; }
- (void)beginSheetWithPrintInfo:(NSPrintInfo *)info modalForWindow:(NSWindow *)window delegate:(id)delegate
                 didEndSelector:(SEL)ended contextInfo:(void *)context { panel_ended(self, delegate, ended, context); }
@end

/* ---- accessibility ---- */

/* The nearest element at or above this one that is exposed, and the
 * exposed elements among a list, looking inside the ones that are not. */
static BOOL exposed(id e) {
    return ![e respondsToSelector:@selector(isAccessibilityElement)] || [e isAccessibilityElement];
}
id NSAccessibilityUnignoredAncestor(id element) {
    while (element && !exposed(element))
        element = [element respondsToSelector:@selector(accessibilityParent)] ? [element accessibilityParent] : nil;
    return element;
}
NSArray *NSAccessibilityUnignoredChildren(NSArray *children) {
    NSMutableArray *out = [NSMutableArray array];
    for (id e in children) {
        if (exposed(e)) [out addObject:e];
        else if ([e respondsToSelector:@selector(accessibilityChildren)])
            [out addObjectsFromArray:NSAccessibilityUnignoredChildren([e accessibilityChildren])];
    }
    return out;
}
NSArray *NSAccessibilityUnignoredChildrenForOnlyChild(id child) {
    return child ? NSAccessibilityUnignoredChildren(@[ child ]) : @[];
}
id NSAccessibilityUnignoredDescendant(id element) {
    while (element && !exposed(element)) {
        NSArray *c = [element respondsToSelector:@selector(accessibilityChildren)] ? [element accessibilityChildren] : nil;
        if (c.count != 1) return nil;
        element = c[0];
    }
    return element;
}
NSString *NSAccessibilityRoleDescription(NSString *role, NSString *subrole) {
    NSString *r = subrole.length ? subrole : role;
    if ([r hasPrefix:@"AX"]) r = [r substringFromIndex:2];
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < r.length; i++) {
        unichar c = [r characterAtIndex:i];
        if (c >= 'A' && c <= 'Z') {
            if (i) [out appendString:@" "];
            c = (unichar)(c + 32);
        }
        [out appendFormat:@"%C", c];
    }
    return out;
}
NSString *NSAccessibilityActionDescription(NSString *action) { return NSAccessibilityRoleDescription(action, nil); }
@implementation NSApplication (BittenToolkitAccessibility)
- (id)accessibilityApplicationFocusedUIElement { return self.keyWindow.firstResponder; }
@end

/* ---- tables, screens and controls ---- */

@implementation NSScreen (BittenSafeArea)
- (NSEdgeInsets)safeAreaInsets { return NSEdgeInsetsMake(0, 0, 0, 0); }
- (NSRect)auxiliaryTopLeftArea { return NSZeroRect; }
- (NSRect)auxiliaryTopRightArea { return NSZeroRect; }
@end
@implementation NSButton (BittenHighlight)
- (void)highlight:(BOOL)on { self.highlighted = on; }
@end

/* ---- alerts as functions, and the named grays ---- */

const CGFloat NSBlack = 0, NSDarkGray = 1.0 / 3, NSLightGray = 2.0 / 3, NSWhite = 1;

static NSAlert *alert_for(NSAlertStyle style, NSString *title, NSString *format, va_list args, NSString *first, NSString *second,
                          NSString *third) {
    NSAlert *alert = [NSAlert new];
    alert.alertStyle = style;
    alert.messageText = title ?: @"Alert";
    alert.informativeText = format ? [[NSString alloc] initWithFormat:format arguments:args] : @"";
    [alert addButtonWithTitle:first ?: @"OK"];
    if (second) [alert addButtonWithTitle:second];
    if (third) [alert addButtonWithTitle:third];
    return alert;
}
/* The default button is 1, the alternate one 0, the other one -1. */
static NSInteger classic_answer(NSModalResponse response, BOOL hasSecond) {
    NSInteger at = response - NSAlertFirstButtonReturn;
    return at <= 0 ? 1 : at == 1 && hasSecond ? 0 : -1;
}
#define ALERT_PANEL(name, style)                                                                                        \
    NSInteger name(NSString *title, NSString *format, NSString *first, NSString *second, NSString *third, ...) {        \
        va_list args;                                                                                                   \
        va_start(args, third);                                                                                          \
        NSAlert *alert = alert_for(style, title, format, args, first, second, third);                                   \
        va_end(args);                                                                                                   \
        return classic_answer([alert runModal], second != nil);                                                         \
    }
ALERT_PANEL(NSRunAlertPanel, NSAlertStyleWarning)
ALERT_PANEL(NSRunInformationalAlertPanel, NSAlertStyleInformational)
ALERT_PANEL(NSRunCriticalAlertPanel, NSAlertStyleCritical)

static void begin_sheet(NSAlert *alert, NSWindow *window, id delegate, SEL ended, SEL dismissed, void *context, BOOL hasSecond) {
    void (^answer)(NSModalResponse) = ^(NSModalResponse response) {
        NSInteger code = classic_answer(response, hasSecond);
        if (ended) ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, ended, window, code, context);
        if (dismissed) ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, dismissed, window, code, context);
    };
    if (window) [alert beginSheetModalForWindow:window completionHandler:answer];
    else answer([alert runModal]);
}
#define ALERT_SHEET(name, style)                                                                                        \
    void name(NSString *title, NSString *first, NSString *second, NSString *third, NSWindow *window, id delegate,       \
              SEL ended, SEL dismissed, void *context, NSString *format, ...) {                                         \
        va_list args;                                                                                                   \
        va_start(args, format);                                                                                         \
        NSAlert *alert = alert_for(style, title, format, args, first, second, third);                                   \
        va_end(args);                                                                                                   \
        begin_sheet(alert, window, delegate, ended, dismissed, context, second != nil);                                 \
    }
ALERT_SHEET(NSBeginAlertSheet, NSAlertStyleWarning)
ALERT_SHEET(NSBeginInformationalAlertSheet, NSAlertStyleInformational)
ALERT_SHEET(NSBeginCriticalAlertSheet, NSAlertStyleCritical)
