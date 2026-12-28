/* AppKit's older calls, which SWT (Eclipse, DBeaver) is still written
 * against: pattern and system 3D colours, colour lists, Bezier path elements,
 * sheets with a modal delegate, screen coordinate conversion on NSWindow,
 * scroll view size arithmetic, event constructors, NSDatePicker and
 * NSCalendarDate. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <CoreText/CoreText.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* Implemented in AppKitDrawing.m and AppKitControlsExtra.m. */
@interface NSBezierPath (BittenSWTState)
@property NSUInteger windingRule;
+ (NSBezierPath *)_bn_bezierPathWithCGPath:(CGPathRef)path;
- (void)_bn_setCGPath:(CGPathRef)path;
@end
@interface NSBox (BittenSWTState)
@property (copy) NSString *title;
@property NSInteger titlePosition;
@property NSSize contentViewMargins;
- (CGFloat)_bn_titleHeight;
- (CGFloat)_bn_borderLine;
@end

/* ---- colours ------------------------------------------------------------ */

/* A colour that paints with an image, tiled from the window's lower left
 * corner. Its components are the image's average,
 * for code that can only use a plain colour. */
static void draw_pattern_image(void *info, CGContextRef c) {
    NSImage *image = (__bridge NSImage *)info;
    NSGraphicsContext *before = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [image drawInRect:NSMakeRect(0, 0, image.size.width, image.size.height)];
    [NSGraphicsContext setCurrentContext:before];
}
static void release_pattern_image(void *info) { CFRelease(info); }
@interface BNPatternColor : NSColor
@end
@implementation BNPatternColor {
    NSImage *_image;
    CGColorRef _cg;
    CGFloat _c[4];
}
- (instancetype)initWithPatternImage:(NSImage *)image {
    if (!(self = [super init])) return nil;
    _image = image;
    unsigned char pixel[4] = {0};
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(pixel, 1, 1, 8, 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    if (c) {
        NSGraphicsContext *before = [NSGraphicsContext currentContext];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
        [image drawInRect:NSMakeRect(0, 0, 1, 1)];
        [NSGraphicsContext setCurrentContext:before];
        CGContextRelease(c);
    }
    CGFloat a = pixel[3] / 255.0;
    for (int i = 0; i < 3; i++) _c[i] = a > 0 ? fmin(1, pixel[i] / 255.0 / a) : 0;
    _c[3] = a;
    return self;
}
- (CGFloat)redComponent { return _c[0]; }
- (CGFloat)greenComponent { return _c[1]; }
- (CGFloat)blueComponent { return _c[2]; }
- (CGFloat)alphaComponent { return _c[3]; }
- (NSImage *)patternImage { return _image; }
- (CGColorRef)CGColor {
    if (_cg) return _cg;
    NSSize s = _image.size;
    CGPatternCallbacks callbacks = {0, draw_pattern_image, release_pattern_image};
    CGPatternRef pattern = CGPatternCreate((__bridge_retained void *)_image, CGRectMake(0, 0, s.width, s.height),
                                           CGAffineTransformIdentity, s.width, s.height, 0, true, &callbacks);
    CGColorSpaceRef space = CGColorSpaceCreatePattern(NULL);
    CGFloat alpha = 1;
    if (pattern) _cg = CGColorCreateWithPattern(space, pattern, &alpha);
    CGColorSpaceRelease(space);
    CGPatternRelease(pattern);
    return _cg;
}
- (void)dealloc { CGColorRelease(_cg); }
- (NSString *)colorSpaceName { return @"NSPatternColorSpace"; }
- (NSColor *)colorWithAlphaComponent:(CGFloat)a { return self; }
- (NSString *)description { return [NSString stringWithFormat:@"NSPatternColorSpace %@", _image]; }
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:[self class]] && ((BNPatternColor *)other)->_image == _image); }
- (NSUInteger)hash { return _image.hash; }
@end

@implementation NSColor (BittenSWT)
+ (NSColor *)colorWithPatternImage:(NSImage *)image {
    return image ? [[BNPatternColor alloc] initWithPatternImage:image] : [NSColor clearColor];
}
+ (NSColor *)controlHighlightColor { return [NSColor colorWithWhite:0.89 alpha:1]; }
+ (NSColor *)controlLightHighlightColor { return [NSColor colorWithWhite:1 alpha:1]; }
+ (NSColor *)controlShadowColor { return [NSColor colorWithWhite:0.67 alpha:1]; }
+ (NSColor *)controlDarkShadowColor { return [NSColor colorWithWhite:0.33 alpha:1]; }
+ (NSColor *)alternateSelectedControlColor { return [NSColor selectedContentBackgroundColor]; }
+ (NSColor *)secondarySelectedControlColor { return [NSColor colorWithWhite:0.86 alpha:1]; }
- (NSColor *)colorUsingColorSpaceName:(NSString *)name {
    if ([name isEqualToString:@"NSPatternColorSpace"] || [name isEqualToString:@"NSNamedColorSpace"]) return nil;
    CGFloat r = self.redComponent, g = self.greenComponent, b = self.blueComponent, a = self.alphaComponent;
    if ([name hasSuffix:@"WhiteColorSpace"]) return [NSColor colorWithWhite:0.299 * r + 0.587 * g + 0.114 * b alpha:a];
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a];
}
- (NSColor *)colorUsingColorSpaceName:(NSString *)name device:(NSDictionary *)device {
    return [self colorUsingColorSpaceName:name];
}
@end

@interface NSColorList : NSObject
@end
@implementation NSColorList {
    NSString *_name;
    NSMutableArray<NSString *> *_keys;
    NSMutableDictionary<NSString *, NSColor *> *_colors;
}
static NSMutableArray<NSColorList *> *color_lists(void) {
    static NSMutableArray *lists;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lists = [NSMutableArray array];
        NSColorList *system = [[NSColorList alloc] initWithName:@"System"];
        NSArray *names = @[ @"blackColor", @"whiteColor", @"grayColor", @"lightGrayColor", @"darkGrayColor", @"redColor",
                            @"greenColor", @"blueColor", @"cyanColor", @"magentaColor", @"yellowColor", @"orangeColor",
                            @"purpleColor", @"brownColor", @"labelColor", @"controlColor", @"windowBackgroundColor",
                            @"selectedContentBackgroundColor", @"textColor", @"textBackgroundColor" ];
        for (NSString *n in names) {
            SEL s = NSSelectorFromString(n);
            if ([NSColor respondsToSelector:s])
                [system setColor:((id (*)(id, SEL))objc_msgSend)([NSColor class], s) forKey:n];
        }
        [lists addObject:system];
    });
    return lists;
}
+ (NSArray *)availableColorLists { return [color_lists() copy]; }
+ (NSColorList *)colorListNamed:(NSString *)name {
    for (NSColorList *l in color_lists())
        if ([l->_name isEqualToString:name]) return l;
    return nil;
}
- (instancetype)initWithName:(NSString *)name {
    if ((self = [super init])) {
        _name = [name copy];
        _keys = [NSMutableArray array];
        _colors = [NSMutableDictionary dictionary];
    }
    return self;
}
- (instancetype)initWithName:(NSString *)name fromFile:(NSString *)path { return [self initWithName:name]; }
- (NSString *)name { return _name; }
- (NSArray<NSString *> *)allKeys { return [_keys copy]; }
- (BOOL)isEditable { return YES; }
- (NSColor *)colorWithKey:(NSString *)key { return _colors[key]; }
- (void)insertColor:(NSColor *)color key:(NSString *)key atIndex:(NSUInteger)i {
    if (!color || !key) return;
    [_keys removeObject:key];
    [_keys insertObject:key atIndex:MIN(i, _keys.count)];
    _colors[key] = color;
}
- (void)setColor:(NSColor *)color forKey:(NSString *)key {
    if (!_colors[key]) [self insertColor:color key:key atIndex:_keys.count];
    else if (color) _colors[key] = color;
}
- (void)removeColorWithKey:(NSString *)key {
    [_keys removeObject:key];
    [_colors removeObjectForKey:key];
}
@end

@implementation NSColor (BittenCatalog)
/* The System catalog's names are the names of the class methods. */
+ (NSColor *)colorWithCatalogName:(NSString *)list colorName:(NSString *)name {
    if (![list isEqualToString:@"System"]) return [[NSColorList colorListNamed:list] colorWithKey:name];
    SEL get = NSSelectorFromString(name);
    if (![name hasSuffix:@"Color"] || ![self respondsToSelector:get]) return nil;
    return ((NSColor * (*)(id, SEL))objc_msgSend)(self, get);
}
@end

/* ---- Bezier paths ---------------------------------------------------------- */

/* NSBezierPathElement: move, line, curve, close. Quadratic curves come out
 * as the cubic ones they equal. */
typedef void (^BNElementVisitor)(NSInteger index, NSInteger kind, const CGPoint *points, BOOL *stop);
static void visit_elements(CGPathRef path, BNElementVisitor visit) {
    __block NSInteger index = 0;
    __block CGPoint current = CGPointZero, start = CGPointZero;
    __block BOOL stop = NO;
    CGPathApplyWithBlock(path, ^(const CGPathElement *e) {
        if (stop) return;
        CGPoint q[3];
        switch (e->type) {
        case kCGPathElementMoveToPoint:
            visit(index++, 0, e->points, &stop);
            current = start = e->points[0];
            break;
        case kCGPathElementAddLineToPoint:
            visit(index++, 1, e->points, &stop);
            current = e->points[0];
            break;
        case kCGPathElementAddQuadCurveToPoint:
            q[0] = CGPointMake(current.x + 2 * (e->points[0].x - current.x) / 3, current.y + 2 * (e->points[0].y - current.y) / 3);
            q[1] = CGPointMake(e->points[1].x + 2 * (e->points[0].x - e->points[1].x) / 3,
                               e->points[1].y + 2 * (e->points[0].y - e->points[1].y) / 3);
            q[2] = e->points[1];
            visit(index++, 2, q, &stop);
            current = q[2];
            break;
        case kCGPathElementAddCurveToPoint:
            visit(index++, 2, e->points, &stop);
            current = e->points[2];
            break;
        case kCGPathElementCloseSubpath:
            visit(index++, 3, &start, &stop);
            current = start;
            break;
        }
    });
}

static CGFloat default_flatness = 0.6;
@implementation NSBezierPath (BittenSWT)
+ (CGFloat)defaultFlatness { return default_flatness; }
+ (void)setDefaultFlatness:(CGFloat)f { default_flatness = f; }
- (NSInteger)elementCount {
    __block NSInteger n = 0;
    visit_elements(self.CGPath, ^(NSInteger i, NSInteger kind, const CGPoint *p, BOOL *stop) { n++; });
    return n;
}
- (NSUInteger)elementAtIndex:(NSInteger)wanted associatedPoints:(NSPoint *)points {
    __block NSInteger found = -1;
    visit_elements(self.CGPath, ^(NSInteger i, NSInteger kind, const CGPoint *p, BOOL *stop) {
        if (i != wanted) return;
        found = kind;
        if (points) memcpy(points, p, (kind == 2 ? 3 : 1) * sizeof *points);
        *stop = YES;
    });
    if (found < 0) [NSException raise:NSRangeException format:@"-[NSBezierPath elementAtIndex:]: index %ld out of bounds", (long)wanted];
    return (NSUInteger)found;
}
- (NSUInteger)elementAtIndex:(NSInteger)index { return [self elementAtIndex:index associatedPoints:NULL]; }
- (NSPoint)currentPoint { return CGPathGetCurrentPoint(self.CGPath); }
- (NSRect)controlPointBounds { return CGPathGetBoundingBox(self.CGPath); }
- (void)transformUsingAffineTransform:(NSAffineTransform *)transform {
    NSAffineTransformStruct s = transform.transformStruct;
    CGAffineTransform t = {s.m11, s.m12, s.m21, s.m22, s.tX, s.tY};
    CGPathRef moved = CGPathCreateCopyByTransformingPath(self.CGPath, &t);
    [self _bn_setCGPath:moved];
    CGPathRelease(moved);
}
- (NSBezierPath *)bezierPathByFlatteningPath {
    NSBezierPath *flat = [NSBezierPath bezierPath];
    __block NSPoint from = NSZeroPoint;
    visit_elements(self.CGPath, ^(NSInteger i, NSInteger kind, const CGPoint *p, BOOL *stop) {
        if (kind == 0) [flat moveToPoint:p[0]];
        else if (kind == 1) [flat lineToPoint:p[0]];
        else if (kind == 3) [flat closePath];
        else {
            CGFloat length = hypot(p[0].x - from.x, p[0].y - from.y) + hypot(p[1].x - p[0].x, p[1].y - p[0].y) +
                             hypot(p[2].x - p[1].x, p[2].y - p[1].y);
            int steps = (int)fmax(2, fmin(100, sqrt(length / fmax(default_flatness, 0.05)) * 2));
            for (int k = 1; k <= steps; k++) {
                CGFloat t = (CGFloat)k / steps, u = 1 - t;
                [flat lineToPoint:NSMakePoint(
                    u * u * u * from.x + 3 * u * u * t * p[0].x + 3 * u * t * t * p[1].x + t * t * t * p[2].x,
                    u * u * u * from.y + 3 * u * u * t * p[0].y + 3 * u * t * t * p[1].y + t * t * t * p[2].y)];
            }
        }
        from = kind == 2 ? p[2] : p[0];
    });
    flat.lineWidth = self.lineWidth;
    flat.windingRule = self.windingRule;
    return flat;
}
- (void)appendBezierPathWithCGGlyphs:(const CGGlyph *)glyphs count:(NSInteger)n inFont:(NSFont *)font {
    CGPoint at = self.isEmpty ? CGPointZero : self.currentPoint;
    for (NSInteger i = 0; i < n; i++) {
        CGAffineTransform t = CGAffineTransformMakeTranslation(at.x, at.y);
        CGPathRef outline = CTFontCreatePathForGlyph((__bridge CTFontRef)font, glyphs[i], &t);
        if (outline) [self appendBezierPath:[NSBezierPath _bn_bezierPathWithCGPath:outline]];
        CGPathRelease(outline);
        CGSize advance = CGSizeZero;
        CTFontGetAdvancesForGlyphs((__bridge CTFontRef)font, kCTFontOrientationHorizontal, &glyphs[i], &advance, 1);
        at.x += advance.width;
    }
}
/* NSGlyph is 32 bits wide, CGGlyph 16. */
- (void)appendBezierPathWithGlyphs:(const unsigned *)glyphs count:(NSInteger)n inFont:(NSFont *)font {
    CGGlyph *narrow = n > 0 ? malloc((size_t)n * sizeof *narrow) : NULL;
    if (!narrow) return;
    for (NSInteger i = 0; i < n; i++) narrow[i] = (CGGlyph)glyphs[i];
    [self appendBezierPathWithCGGlyphs:narrow count:n inFont:font];
    free(narrow);
}
@end

/* ---- sheets that report to a delegate's selector ------------------------------- */

static void sheet_ended(id delegate, SEL did_end, id sheet, NSInteger code, void *context) {
    if (delegate && did_end)
        ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, did_end, sheet, code, context);
}
@implementation NSApplication (BittenSWT)
- (void)replyToOpenOrPrint:(NSUInteger)reply {}
@end
@implementation NSSavePanel (BittenSWT)
- (void)beginSheetForDirectory:(NSString *)directory file:(NSString *)name modalForWindow:(NSWindow *)window
                 modalDelegate:(id)delegate didEndSelector:(SEL)did_end contextInfo:(void *)context {
    if (directory.length) self.directoryURL = [NSURL fileURLWithPath:directory];
    if (name) self.nameFieldStringValue = name;
    [self beginSheetModalForWindow:window completionHandler:^(NSModalResponse code) {
        sheet_ended(delegate, did_end, self, code, context);
    }];
}
- (NSInteger)runModalForDirectory:(NSString *)directory file:(NSString *)name {
    if (directory.length) self.directoryURL = [NSURL fileURLWithPath:directory];
    if (name) self.nameFieldStringValue = name;
    return [self runModal];
}
- (NSString *)filename { return self.URL.path; }
@end
@implementation NSOpenPanel (BittenSWT)
- (NSArray<NSString *> *)filenames {
    NSMutableArray *paths = [NSMutableArray array];
    for (NSURL *u in self.URLs) [paths addObject:u.path];
    return paths;
}
@end

/* ---- windows and views ------------------------------------------------------------- */

static const char default_button_key, touches_key;
/* A button answers to its own key, not its cell's. */
static void set_key(NSButtonCell *cell, NSString *key) {
    cell.keyEquivalent = key;
    if ([cell.controlView isKindOfClass:[NSButton class]]) ((NSButton *)cell.controlView).keyEquivalent = key;
}
@implementation NSWindow (BittenSWT)
- (NSPoint)convertBaseToScreen:(NSPoint)p { return [self convertRectToScreen:NSMakeRect(p.x, p.y, 0, 0)].origin; }
- (NSPoint)convertScreenToBase:(NSPoint)p { return [self convertRectFromScreen:NSMakeRect(p.x, p.y, 0, 0)].origin; }
+ (CGFloat)minFrameWidthWithTitle:(NSString *)title styleMask:(NSWindowStyleMask)style {
    CGFloat buttons = style & NSWindowStyleMaskClosable ? 78 : 16;
    NSDictionary *attributes = @{NSFontAttributeName: [NSFont titleBarFontOfSize:0]};
    return ceil([title ?: @"" sizeWithAttributes:attributes].width) + 2 * buttons;
}
- (BOOL)areCursorRectsEnabled { return YES; }
- (BOOL)showsResizeIndicator { return NO; }
- (void)setShowsResizeIndicator:(BOOL)b {}
- (BOOL)showsToolbarButton { return self.toolbar != nil; }
- (void)setShowsToolbarButton:(BOOL)b {}
- (NSButtonCell *)defaultButtonCell { return objc_getAssociatedObject(self, &default_button_key); }
- (void)setDefaultButtonCell:(NSButtonCell *)cell {
    NSButtonCell *old = self.defaultButtonCell;
    if (old != cell && [old.keyEquivalent isEqualToString:@"\r"]) set_key(old, @"");
    objc_setAssociatedObject(self, &default_button_key, cell, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    set_key(cell, @"\r");
}
@end

@implementation NSView (BittenSWT)
- (BOOL)mouse:(NSPoint)p inRect:(NSRect)r { return NSMouseInRect(p, r, self.isFlipped); }
- (BOOL)acceptsTouchEvents { return [objc_getAssociatedObject(self, &touches_key) boolValue]; }
- (void)setAcceptsTouchEvents:(BOOL)b { objc_setAssociatedObject(self, &touches_key, @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)wantsRestingTouches { return NO; }
- (void)setWantsRestingTouches:(BOOL)b {}
- (BOOL)lockFocusIfCanDraw { return NO; }
- (void)scrollRect:(NSRect)r by:(NSSize)delta { [self setNeedsDisplayInRect:NSUnionRect(r, NSOffsetRect(r, delta.width, delta.height))]; }
- (void)scrollClipView:(NSClipView *)clip toPoint:(NSPoint)p { [clip scrollToPoint:p]; }
- (BOOL)shouldDelayWindowOrderingForEvent:(NSEvent *)event { return NO; }
@end

@implementation NSScroller (BittenSWT)
+ (CGFloat)scrollerWidth { return [self scrollerWidthForControlSize:NSControlSizeRegular]; }
+ (CGFloat)scrollerWidthForControlSize:(NSControlSize)size {
    return [self scrollerWidthForControlSize:size scrollerStyle:NSScrollerStyleLegacy];
}
- (NSInteger)hitPart { return 0; }
- (NSInteger)testPart:(NSPoint)p { return 0; }
- (NSRect)rectForPart:(NSInteger)part {
    NSRect b = self.bounds;
    BOOL vertical = b.size.height >= b.size.width;
    CGFloat length = vertical ? b.size.height : b.size.width, knob = MAX(20, length * self.knobProportion);
    CGFloat at = (length - knob) * self.doubleValue;
    if (part == 6) return b;      /* NSScrollerKnobSlot */
    if (part != 2) return NSZeroRect;
    return vertical ? NSMakeRect(0, at, b.size.width, knob) : NSMakeRect(at, 0, knob, b.size.height);
}
@end

@implementation NSScrollView (BittenSWT)
static NSSize scroll_extra(Class h, Class v, NSUInteger border, NSControlSize size, NSScrollerStyle style) {
    CGFloat edge = border == 0 ? 0 : 2;
    return NSMakeSize(edge + (v ? [v scrollerWidthForControlSize:size scrollerStyle:style] : 0),
                      edge + (h ? [h scrollerWidthForControlSize:size scrollerStyle:style] : 0));
}
+ (NSSize)frameSizeForContentSize:(NSSize)s horizontalScrollerClass:(Class)h verticalScrollerClass:(Class)v
                       borderType:(NSBorderType)border controlSize:(NSControlSize)size scrollerStyle:(NSScrollerStyle)style {
    NSSize e = scroll_extra(h, v, border, size, style);
    return NSMakeSize(s.width + e.width, s.height + e.height);
}
+ (NSSize)contentSizeForFrameSize:(NSSize)s horizontalScrollerClass:(Class)h verticalScrollerClass:(Class)v
                       borderType:(NSBorderType)border controlSize:(NSControlSize)size scrollerStyle:(NSScrollerStyle)style {
    NSSize e = scroll_extra(h, v, border, size, style);
    return NSMakeSize(MAX(0, s.width - e.width), MAX(0, s.height - e.height));
}
+ (NSSize)frameSizeForContentSize:(NSSize)s hasHorizontalScroller:(BOOL)h hasVerticalScroller:(BOOL)v
                       borderType:(NSBorderType)border {
    return [self frameSizeForContentSize:s horizontalScrollerClass:h ? [NSScroller class] : Nil
                   verticalScrollerClass:v ? [NSScroller class] : Nil borderType:border
                             controlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
}
+ (NSSize)contentSizeForFrameSize:(NSSize)s hasHorizontalScroller:(BOOL)h hasVerticalScroller:(BOOL)v
                       borderType:(NSBorderType)border {
    return [self contentSizeForFrameSize:s horizontalScrollerClass:h ? [NSScroller class] : Nil
                   verticalScrollerClass:v ? [NSScroller class] : Nil borderType:border
                             controlSize:NSControlSizeRegular scrollerStyle:NSScrollerStyleLegacy];
}
@end

@implementation NSBox (BittenSWT)
static const char title_cell_key, title_font_key;
- (NSFont *)titleFont { return objc_getAssociatedObject(self, &title_font_key) ?: [NSFont systemFontOfSize:11]; }
- (void)setTitleFont:(NSFont *)f {
    objc_setAssociatedObject(self, &title_font_key, f, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.needsDisplay = YES;
}
- (id)titleCell {
    NSTextFieldCell *cell = objc_getAssociatedObject(self, &title_cell_key);
    if (!cell) {
        cell = [[NSTextFieldCell alloc] initTextCell:self.title ?: @""];
        objc_setAssociatedObject(self, &title_cell_key, cell, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    cell.stringValue = self.title ?: @"";
    cell.font = self.titleFont;
    return cell;
}
- (void)setFrameFromContentFrame:(NSRect)content {
    NSSize m = self.contentViewMargins;
    CGFloat line = self._bn_borderLine;
    self.frame = NSMakeRect(content.origin.x - m.width - line, content.origin.y - m.height - line,
                            content.size.width + 2 * (m.width + line), content.size.height + 2 * (m.height + line) + self._bn_titleHeight);
}
@end

/* ---- images ------------------------------------------------------------------------------ */

@implementation NSImage (BittenSWT)
- (BOOL)scalesWhenResized { return YES; }
- (void)setScalesWhenResized:(BOOL)b {}
- (NSImageRep *)bestRepresentationForDevice:(NSDictionary *)device { return self.representations.firstObject; }
@end
@implementation NSImageRep (BittenSWT)
+ (NSImageRep *)imageRepWithContentsOfFile:(NSString *)path {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data ? [NSBitmapImageRep imageRepWithData:data] : nil;
}
@end

/* ---- strings ------------------------------------------------------------------------------- */

@interface NSCalendarDate : NSDate
@end
/* A date with its calendar fields in a time zone. */
@implementation NSCalendarDate {
    NSTimeInterval _at;
    NSTimeZone *_zone;
}
+ (instancetype)calendarDate { return [[self alloc] initWithTimeIntervalSinceReferenceDate:[NSDate timeIntervalSinceReferenceDate]]; }
+ (instancetype)dateWithYear:(NSInteger)y month:(NSUInteger)mo day:(NSUInteger)d hour:(NSUInteger)h minute:(NSUInteger)mi
                      second:(NSUInteger)s timeZone:(NSTimeZone *)zone {
    NSDateComponents *c = [[NSDateComponents alloc] init];
    c.year = y;
    c.month = (NSInteger)mo;
    c.day = (NSInteger)d;
    c.hour = (NSInteger)h;
    c.minute = (NSInteger)mi;
    c.second = (NSInteger)s;
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = zone ?: [NSTimeZone defaultTimeZone];
    NSCalendarDate *date =
        [[self alloc] initWithTimeIntervalSinceReferenceDate:[calendar dateFromComponents:c].timeIntervalSinceReferenceDate];
    date->_zone = calendar.timeZone;
    return date;
}
- (instancetype)initWithTimeIntervalSinceReferenceDate:(NSTimeInterval)t {
    if ((self = [super initWithTimeIntervalSinceReferenceDate:t])) {
        _at = t;
        _zone = [NSTimeZone defaultTimeZone];
    }
    return self;
}
- (NSTimeInterval)timeIntervalSinceReferenceDate { return _at; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSTimeZone *)timeZone { return _zone; }
- (void)setTimeZone:(NSTimeZone *)zone { _zone = zone ?: [NSTimeZone defaultTimeZone]; }
- (NSInteger)_bn_unit:(NSCalendarUnit)unit {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = _zone;
    return [calendar component:unit fromDate:[NSDate dateWithTimeIntervalSinceReferenceDate:_at]];
}
- (NSInteger)yearOfCommonEra { return [self _bn_unit:NSCalendarUnitYear]; }
- (NSInteger)monthOfYear { return [self _bn_unit:NSCalendarUnitMonth]; }
- (NSInteger)dayOfMonth { return [self _bn_unit:NSCalendarUnitDay]; }
- (NSInteger)dayOfWeek { return [self _bn_unit:NSCalendarUnitWeekday] - 1; }
- (NSInteger)hourOfDay { return [self _bn_unit:NSCalendarUnitHour]; }
- (NSInteger)minuteOfHour { return [self _bn_unit:NSCalendarUnitMinute]; }
- (NSInteger)secondOfMinute { return [self _bn_unit:NSCalendarUnitSecond]; }
@end
@implementation NSDate (BittenSWT)
- (NSCalendarDate *)dateWithCalendarFormat:(NSString *)format timeZone:(NSTimeZone *)zone {
    NSCalendarDate *d = [[NSCalendarDate alloc] initWithTimeIntervalSinceReferenceDate:self.timeIntervalSinceReferenceDate];
    if (zone) d.timeZone = zone;
    return d;
}
@end

/* ---- NSDatePicker ----------------------------------------------------------------------------- */

@interface NSDatePicker : NSControl
@end
@implementation NSDatePicker {
    NSDate *_date, *_min, *_max;
    NSUInteger _elements, _style, _mode;
    NSColor *_text, *_background;
    NSCalendar *_calendar;
    NSLocale *_locale;
    NSTimeZone *_zone;
    BOOL _bezeled, _bordered, _drawsBackground;
    __weak id _delegate;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _date = [NSDate date];
        _elements = 0xe0 | 0xc;      /* year, month and day; hour and minute */
        _bezeled = _drawsBackground = YES;
    }
    return self;
}
- (NSDate *)dateValue { return _date; }
- (void)setDateValue:(NSDate *)d {
    if (_min && [d compare:_min] == NSOrderedAscending) d = _min;
    if (_max && [d compare:_max] == NSOrderedDescending) d = _max;
    _date = [d copy] ?: _date;
    self.needsDisplay = YES;
}
- (NSDate *)minDate { return _min; }
- (void)setMinDate:(NSDate *)d { _min = [d copy]; }
- (NSDate *)maxDate { return _max; }
- (void)setMaxDate:(NSDate *)d { _max = [d copy]; }
- (NSUInteger)datePickerElements { return _elements; }
- (void)setDatePickerElements:(NSUInteger)e { _elements = e; self.needsDisplay = YES; }
- (NSUInteger)datePickerStyle { return _style; }
- (void)setDatePickerStyle:(NSUInteger)s { _style = s; self.needsDisplay = YES; }
- (NSUInteger)datePickerMode { return _mode; }
- (void)setDatePickerMode:(NSUInteger)m { _mode = m; }
- (NSColor *)textColor { return _text ?: [NSColor textColor]; }
- (void)setTextColor:(NSColor *)c { _text = c; self.needsDisplay = YES; }
- (NSColor *)backgroundColor { return _background ?: [NSColor textBackgroundColor]; }
- (void)setBackgroundColor:(NSColor *)c { _background = c; self.needsDisplay = YES; }
- (BOOL)drawsBackground { return _drawsBackground; }
- (void)setDrawsBackground:(BOOL)b { _drawsBackground = b; self.needsDisplay = YES; }
- (BOOL)isBezeled { return _bezeled; }
- (void)setBezeled:(BOOL)b { _bezeled = b; self.needsDisplay = YES; }
- (BOOL)isBordered { return _bordered; }
- (void)setBordered:(BOOL)b { _bordered = b; self.needsDisplay = YES; }
- (NSCalendar *)calendar { return _calendar; }
- (void)setCalendar:(NSCalendar *)c { _calendar = c; }
- (NSLocale *)locale { return _locale; }
- (void)setLocale:(NSLocale *)l { _locale = l; self.needsDisplay = YES; }
- (NSTimeZone *)timeZone { return _zone; }
- (void)setTimeZone:(NSTimeZone *)z { _zone = z; self.needsDisplay = YES; }
- (id)delegate { return _delegate; }
- (void)setDelegate:(id)d { _delegate = d; }
- (NSString *)_bn_text {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    if (_locale) f.locale = _locale;
    if (_zone) f.timeZone = _zone;
    f.dateStyle = _elements & 0xc0 ? NSDateFormatterShortStyle : NSDateFormatterNoStyle;
    f.timeStyle = !(_elements & 0xe) ? NSDateFormatterNoStyle : (_elements & 0x2) ? NSDateFormatterMediumStyle : NSDateFormatterShortStyle;
    return [f stringFromDate:_date];
}
- (NSSize)intrinsicContentSize {
    if (_style == 1) return NSMakeSize(139, 148);      /* the month's calendar */
    NSFont *font = self.font ?: [NSFont systemFontOfSize:13];
    NSSize s = [self._bn_text sizeWithAttributes:@{NSFontAttributeName: font}];
    return NSMakeSize(ceil(s.width) + 26, 24);
}
- (NSSize)fittingSize { return self.intrinsicContentSize; }
- (void)sizeToFit { [self setFrameSize:self.intrinsicContentSize]; }
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    if (_drawsBackground) {
        [self.backgroundColor setFill];
        NSRectFill(b);
    }
    if (_bezeled || _bordered) {
        [[NSColor separatorColor] setFill];
        NSFrameRect(b);
    }
    NSFont *font = self.font ?: [NSFont systemFontOfSize:13];
    NSDictionary *attributes = @{NSFontAttributeName: font, NSForegroundColorAttributeName: self.textColor};
    NSSize s = [self._bn_text sizeWithAttributes:attributes];
    [self._bn_text drawAtPoint:NSMakePoint(5, floor((b.size.height - s.height) / 2)) withAttributes:attributes];
}
/* The arrow keys move the date by a day and by a week. */
- (BOOL)acceptsFirstResponder { return self.isEnabled; }
- (void)keyDown:(NSEvent *)event {
    unichar c = event.characters.length ? [event.characters characterAtIndex:0] : 0;
    NSInteger days = c == NSRightArrowFunctionKey ? 1 : c == NSLeftArrowFunctionKey ? -1 : c == NSUpArrowFunctionKey ? -7
                     : c == NSDownArrowFunctionKey ? 7 : 0;
    if (!days) {
        [super keyDown:event];
        return;
    }
    self.dateValue = [_date dateByAddingTimeInterval:days * 86400.0];
    [self sendAction:self.action to:self.target];
}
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

/* ---- cells, text and windows --------------------------------------------- */

@implementation NSCell (BittenSWT)
/* The cell's whole text always fits its tool tip's place: nothing expands. */
- (NSRect)expansionFrameWithFrame:(NSRect)frame inView:(NSView *)view { return NSZeroRect; }
- (void)drawWithExpansionFrame:(NSRect)frame inView:(NSView *)view { [self drawInteriorWithFrame:frame inView:view]; }
- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view { return frame; }
- (NSUInteger)hitTestForEvent:(NSEvent *)event inRect:(NSRect)frame ofView:(NSView *)view {
    NSPoint p = [view convertPoint:event.locationInWindow fromView:nil];
    return NSMouseInRect(p, frame, view.isFlipped) ? 1 /* content */ : 0;
}
@end

@implementation NSAttributedString (BittenSWT)
- (NSArray *)paragraphs {
    NSMutableArray *all = [NSMutableArray array];
    NSString *text = self.string;
    for (NSUInteger at = 0; at < text.length;) {
        NSRange r = [text paragraphRangeForRange:NSMakeRange(at, 0)];
        [all addObject:[self attributedSubstringFromRange:r]];
        at = NSMaxRange(r);
    }
    return all;
}
@end

@interface NSWindow (BittenSWTBacking)
- (CGContextRef)_bn_backingContext;
@end
@implementation NSGraphicsContext (BittenSWT)
/* On the window's backing bitmap, or, before it has one, on nothing. */
+ (NSGraphicsContext *)graphicsContextWithWindow:(NSWindow *)window {
    CGContextRef c = [window _bn_backingContext];
    if (c) return [self graphicsContextWithCGContext:c flipped:NO];
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    c = CGBitmapContextCreate(NULL, 1, 1, 8, 4, rgb, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(rgb);
    NSGraphicsContext *g = [self graphicsContextWithCGContext:c flipped:NO];
    CGContextRelease(c);
    return g;
}
@end

/* For programs whose main is not NSApplicationMain. */
BOOL NSApplicationLoad(void) { return [NSApplication sharedApplication] != nil; }

/* ---- constants ---------------------------------------------------------- */

NSString *const NSDeviceResolution = @"NSDeviceResolution";
NSString *const NSAttachmentAttributeName = @"NSAttachment";
NSString *const NSCursorAttributeName = @"NSCursor";
NSString *const NSStrikethroughColorAttributeName = @"NSStrikethroughColor";
NSString *const NSStrokeWidthAttributeName = @"NSStrokeWidth";
NSString *const NSDragPboard = @"Apple CFPasteboard drag";
NSString *const NSGeneralPboard = @"Apple CFPasteboard general";
NSString *const NSFindPboard = @"Apple CFPasteboard find";
NSString *const NSFontPboard = @"Apple CFPasteboard font";
NSString *const NSRulerPboard = @"Apple CFPasteboard ruler";
NSString *const NSPICTPboardType = @"Apple PICT pasteboard type";
NSString *const NSKernAttributeName = @"NSKern";
NSString *const NSFontWeightTrait = @"NSCTFontWeightTrait";
NSString *const NSFontWidthTrait = @"NSCTFontProportionTrait";
NSString *const NSFontSlantTrait = @"NSCTFontSlantTrait";
NSString *const NSPrintSelectionOnly = @"NSPrintSelectionOnly";
NSString *const NSTIFFPboardType = @"NeXT TIFF v4.0 pasteboard type";
NSString *const NSURLPboardType = @"Apple URL pasteboard type";
NSString *const NSPrintAllPages = @"NSPrintAllPages";
NSString *const NSPrintCopies = @"NSCopies";
NSString *const NSPrintFirstPage = @"NSFirstPage";
NSString *const NSPrintLastPage = @"NSLastPage";
NSString *const NSPrintMustCollate = @"NSMustCollate";
NSString *const NSPrintOrientation = @"NSOrientation";
NSString *const NSPrintSavePath = @"NSSavePath";
NSString *const NSPrintScalingFactor = @"NSScalingFactor";
NSString *const NSViewGlobalFrameDidChangeNotification = @"NSViewGlobalFrameDidChangeNotification";

NSString *const NSAccessibilityException = @"NSAccessibilityException";
NSString *const NSAccessibilityErrorCodeExceptionInfo = @"NSAccessibilityErrorCodeExceptionInfo";
NSString *const NSAccessibilityMenuBarItemRole = @"AXMenuBarItem";
NSString *const NSAccessibilityPickAction = @"AXPick";
NSString *const NSAccessibilityBackgroundColorTextAttribute = @"AXBackgroundColor";
NSString *const NSAccessibilityCellForColumnAndRowParameterizedAttribute = @"AXCellForColumnAndRow";
NSString *const NSAccessibilityColumnIndexRangeAttribute = @"AXColumnIndexRange";
NSString *const NSAccessibilityColumnsAttribute = @"AXColumns";
NSString *const NSAccessibilityConfirmAction = @"AXConfirm";
NSString *const NSAccessibilityContentsAttribute = @"AXContents";
NSString *const NSAccessibilityEnabledAttribute = @"AXEnabled";
NSString *const NSAccessibilityExpandedAttribute = @"AXExpanded";
NSString *const NSAccessibilityFontFamilyKey = @"AXFontFamily";
NSString *const NSAccessibilityFontNameKey = @"AXFontName";
NSString *const NSAccessibilityFontSizeKey = @"AXFontSize";
NSString *const NSAccessibilityFontTextAttribute = @"AXFont";
NSString *const NSAccessibilityForegroundColorTextAttribute = @"AXForegroundColor";
NSString *const NSAccessibilityHeaderAttribute = @"AXHeader";
NSString *const NSAccessibilityHelpAttribute = @"AXHelp";
NSString *const NSAccessibilityHelpTagRole = @"AXHelpTag";
NSString *const NSAccessibilityHorizontalOrientationValue = @"AXHorizontalOrientation";
NSString *const NSAccessibilityIndexAttribute = @"AXIndex";
NSString *const NSAccessibilityInsertionPointLineNumberAttribute = @"AXInsertionPointLineNumber";
NSString *const NSAccessibilityLanguageTextAttribute = @"AXLanguage";
NSString *const NSAccessibilityLinkTextAttribute = @"AXLink";
NSString *const NSAccessibilityMaxValueAttribute = @"AXMaxValue";
NSString *const NSAccessibilityMinValueAttribute = @"AXMinValue";
NSString *const NSAccessibilityMisspelledTextAttribute = @"AXMisspelled";
NSString *const NSAccessibilityMovedNotification = @"AXMoved";
NSString *const NSAccessibilityNextContentsAttribute = @"AXNextContents";
NSString *const NSAccessibilityNumberOfCharactersAttribute = @"AXNumberOfCharacters";
NSString *const NSAccessibilityOutlineRowSubrole = @"AXOutlineRow";
NSString *const NSAccessibilityPreviousContentsAttribute = @"AXPreviousContents";
NSString *const NSAccessibilityRangeForIndexParameterizedAttribute = @"AXRangeForIndex";
NSString *const NSAccessibilityRoleDescriptionAttribute = @"AXRoleDescription";
NSString *const NSAccessibilityRowCountChangedNotification = @"AXRowCountChanged";
NSString *const NSAccessibilityRowIndexRangeAttribute = @"AXRowIndexRange";
NSString *const NSAccessibilityRowsAttribute = @"AXRows";
NSString *const NSAccessibilitySelectedAttribute = @"AXSelected";
NSString *const NSAccessibilitySelectedChildrenAttribute = @"AXSelectedChildren";
NSString *const NSAccessibilitySelectedChildrenChangedNotification = @"AXSelectedChildrenChanged";
NSString *const NSAccessibilitySelectedColumnsAttribute = @"AXSelectedColumns";
NSString *const NSAccessibilitySelectedRowsAttribute = @"AXSelectedRows";
NSString *const NSAccessibilitySelectedRowsChangedNotification = @"AXSelectedRowsChanged";
NSString *const NSAccessibilitySelectedTextAttribute = @"AXSelectedText";
NSString *const NSAccessibilitySelectedTextRangesAttribute = @"AXSelectedTextRanges";
NSString *const NSAccessibilityServesAsTitleForUIElementsAttribute = @"AXServesAsTitleForUIElements";
NSString *const NSAccessibilityStrikethroughColorTextAttribute = @"AXStrikethroughColor";
NSString *const NSAccessibilityStrikethroughTextAttribute = @"AXStrikethrough";
NSString *const NSAccessibilityTableRowSubrole = @"AXTableRow";
NSString *const NSAccessibilityTabsAttribute = @"AXTabs";
NSString *const NSAccessibilityTitleUIElementAttribute = @"AXTitleUIElement";
NSString *const NSAccessibilityTextAlignmentAttribute = @"AXTextAlignment";
NSString *const NSAccessibilityToggleSubrole = @"AXToggle";
NSString *const NSAccessibilityTopLevelUIElementAttribute = @"AXTopLevelUIElement";
NSString *const NSAccessibilityUnderlineColorTextAttribute = @"AXUnderlineColor";
NSString *const NSAccessibilityUnderlineTextAttribute = @"AXUnderline";
NSString *const NSAccessibilityVerticalOrientationValue = @"AXVerticalOrientation";
NSString *const NSAccessibilityVisibleCharacterRangeAttribute = @"AXVisibleCharacterRange";
NSString *const NSAccessibilityVisibleChildrenAttribute = @"AXVisibleChildren";
NSString *const NSAccessibilityVisibleColumnsAttribute = @"AXVisibleColumns";
NSString *const NSAccessibilityVisibleNameKey = @"AXVisibleName";
NSString *const NSAccessibilityVisibleRowsAttribute = @"AXVisibleRows";
NSString *const NSAccessibilityWindowAttribute = @"AXWindow";

/* The input manager of before NSTextInputContext takes no events. */
@interface NSInputManager : NSObject
@end
@implementation NSInputManager
+ (NSInputManager *)currentInputManager {
    static NSInputManager *shared;
    return shared ?: (shared = [self new]);
}
- (BOOL)wantsToHandleMouseEvents { return NO; }
- (BOOL)handleMouseEvent:(NSEvent *)event { return NO; }
- (BOOL)wantsToInterpretAllKeystrokes { return NO; }
- (BOOL)wantsToDelayTextChangeNotifications { return NO; }
- (void)markedTextAbandoned:(id)client {}
- (void)markedTextSelectionChanged:(NSRange)selection client:(id)client {}
- (NSString *)localizedInputManagerName { return nil; }
- (NSString *)language { return nil; }
@end

/* What the Dock shows of a minimized window; there is no Dock. */
static const char kMiniImageKey, kMiniTitleKey;
@implementation NSWindow (BittenMiniwindow)
- (NSImage *)miniwindowImage { return objc_getAssociatedObject(self, &kMiniImageKey); }
- (void)setMiniwindowImage:(NSImage *)image { objc_setAssociatedObject(self, &kMiniImageKey, image, OBJC_ASSOCIATION_RETAIN); }
- (NSString *)miniwindowTitle { return objc_getAssociatedObject(self, &kMiniTitleKey) ?: self.title; }
- (void)setMiniwindowTitle:(NSString *)title { objc_setAssociatedObject(self, &kMiniTitleKey, title, OBJC_ASSOCIATION_COPY); }
@end

/* The PostScript graphics states views once had. */
@implementation NSView (BittenGState)
- (void)allocateGState {}
- (void)releaseGState {}
- (NSInteger)gState { return 0; }
- (void)setUpGState {}
- (void)renewGState {}
@end
@implementation NSWindow (BittenUserSpace)
- (CGFloat)userSpaceScaleFactor { return 1; }
@end
@implementation NSScreen (BittenUserSpace)
- (CGFloat)userSpaceScaleFactor { return 1; }
@end
extern CFTypeRef CTFontCopyCharacterSet(CTFontRef);
@implementation NSFont (BittenCovered)
- (NSCharacterSet *)coveredCharacterSet { return (__bridge_transfer NSCharacterSet *)CTFontCopyCharacterSet((__bridge CTFontRef)self); }
@end

/* A status item's own view, from before it had a button: shown in place of
 * the button's contents. */
static const char kStatusViewKey;
@implementation NSStatusItem (BittenView)
- (NSView *)view { return objc_getAssociatedObject(self, &kStatusViewKey); }
- (void)setView:(NSView *)view {
    [self.view removeFromSuperview];
    objc_setAssociatedObject(self, &kStatusViewKey, view, OBJC_ASSOCIATION_RETAIN);
    if (!view) return;
    [self.button addSubview:view];
    if (view.frame.size.width > 0) self.length = view.frame.size.width;
}
@end

/* What every event answers, whatever its type; the rest are the answers of a
 * device without pressure or gestures. */
@implementation NSEvent (BittenDocumented)
- (NSGraphicsContext *)context { return nil; }
- (CGFloat)deltaZ { return 0; }
- (const void *)eventRef { return NULL; }
- (NSInteger)stage { return 0; }
- (CGFloat)stageTransition { return 0; }
- (NSEventMask)associatedEventsMask { return 0; }
- (NSInteger)pressureBehavior { return 0; }
+ (BOOL)isSwipeTrackingFromScrollEventsEnabled { return NO; }
- (NSInteger)_scrollPhase { return 0; }
@end
