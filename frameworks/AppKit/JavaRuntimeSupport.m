/* JavaRuntimeSupport: the private framework Java's AWT draws text and Swing's
 * Mac look with. A control is a set of properties; drawing goes through the
 * theme (HITheme.m). Values are those of Java's apple.laf.JRSUIConstants. */
#import <AppKit/AppKit.h>
#include <CoreText/CoreText.h>
#include <math.h>
#include <objc/runtime.h>
#include <stdlib.h>

/* ---- the theme (HITheme.m) ---- */
#pragma pack(push, 2)
typedef struct { uint32_t version, state; uint16_t kind, value, adornment; } ButtonInfo;
typedef struct { uint32_t version, kind, state; Boolean isFocused; } FrameInfo;
typedef struct { uint32_t version, state, kind; } StateInfo;
typedef struct { uint32_t version; uint16_t style, direction; uint32_t size, adornment, kind, position; } TabInfo;
typedef struct {
    uint32_t version;
    uint16_t kind;
    CGRect bounds;
    int32_t min, max, value;
    uint32_t reserved;
    uint16_t attributes;
    uint8_t enableState, filler;
    union { int32_t viewsize; uint8_t thumbDir, phase; } part;
} TrackInfo;
#pragma pack(pop)
int32_t HIThemeDrawButton(const CGRect *, const ButtonInfo *, CGContextRef, uint32_t, CGRect *);
int32_t HIThemeDrawFrame(const CGRect *, const FrameInfo *, CGContextRef, uint32_t);
int32_t HIThemeDrawGroupBox(const CGRect *, const StateInfo *, CGContextRef, uint32_t);
int32_t HIThemeDrawSeparator(const CGRect *, const StateInfo *, CGContextRef, uint32_t);
int32_t HIThemeDrawTab(const CGRect *, const TabInfo *, CGContextRef, uint32_t, CGRect *);
int32_t HIThemeDrawTrack(const TrackInfo *, const CGRect *, CGContextRef, uint32_t);
enum { Upright = 1 }; /* the context's origin is at the bottom left */

/* ---- controls ---- */
enum { /* widgets */
    Background = 1, ButtonBevel, ButtonBevelInset, ButtonBevelRound, ButtonCheckBox, ButtonComboBox, ButtonComboBoxInset,
    ButtonDisclosure, ButtonListHeader, ButtonLittleArrows, ButtonPopDown, ButtonPopDownInset, ButtonPopDownSquare,
    ButtonPopUp, ButtonPopUpInset, ButtonPopUpSquare, ButtonPush, ButtonPushScope, ButtonPushScope2, ButtonPushTextured,
    ButtonPushInset, ButtonPushInset2, ButtonRadio, ButtonRound, ButtonRoundHelp, ButtonRoundInset, ButtonRoundInset2,
    ButtonSearchFieldCancel, ButtonSearchFieldFind, ButtonSegmented, ButtonSegmentedInset, ButtonSegmentedInset2,
    ButtonSegmentedSCurve, ButtonSegmentedTextured, ButtonSegmentedToolbar, Dial, DisclosureTriangle, DividerGrabber,
    DividerSeparatorBar, DividerSplitter, Focus, FrameGroupBox, FrameGroupBoxSecondary, FrameListBox, FramePlacard,
    FrameTextField, FrameTextFieldRound, FrameWell, GrowBox, GrowBoxTextured, Gradient, Menu, MenuItem, MenuBar, MenuTitle,
    ProgressBar, ProgressIndeterminateBar, ProgressRelevance, ProgressSpinner, ScrollBar, ScrollColumnSizer, Slider,
    SliderThumb, Synchronization, Tab, TitleBarCloseBox, TitleBarCollapseBox, TitleBarZoomBox, TitleBarToolbarButton,
    ToolbarItemWell, WindowFrame
};
enum { Active = 1, Inactive, Disabled, Pressed, Pulsed, Rollover, Drag };               /* states */
enum { Mini = 1, Small, Regular, Large };                                               /* sizes */
enum { None = 1, Up, Down, Left, Right, North, South, East, West };                     /* directions */
enum { Vertical = 2 };                                                                  /* orientations */
enum { NoPart = 1, Thumb };                                                             /* scroll bar parts */
enum { TrackMin = 7, TrackMax };
enum { HitNone = 0, HitAny = 1, HitThumb, HitTrackMin, HitTrackMax };                   /* answers to a click */
enum { /* values by key */
    FocusedKey = 12, IndicatorOnlyKey, NoIndicatorKey, NothingToScrollKey, ArrowsOnlyKey, FrameOnlyKey,
    MaximumValueKey = 19, ValueKey, AnimationTimeKey = 22, AnimationFrameKey, ThumbProportionKey, ThumbStartKey, KeyCount = 32
};

struct control {
    int widget, state, size, direction, orientation, horizontal, vertical, segment, part, variant, window;
    BOOL arrows, animating;
    double values[KeyCount];
};
static NSString *const keys[KeyCount] = {
    [1] = @"widget", @"state", @"size", @"direction", @"orientation", @"vertical alignment",
    @"horizontal alignment", @"position", @"pressed part", @"variant", @"window type",
    @"focused", @"indicator only", @"no indicator", @"nothing to scroll", @"arrows only",
    @"frame only", @"trailing separator", @"maximum value", @"value", @"animation start time",
    @"animation time", @"animation frame", @"thumb proportion", @"thumb start",
    @"frame drawn clipped", @"title separator", @"title bar height", @"leading separator",
};
CFStringRef JRSUIGetKey(int key) { return key > 0 && key < KeyCount ? (__bridge CFStringRef)keys[key] : NULL; }
void *JRSUIRendererCreate(void) { return calloc(1, 1); }
void JRSUIRendererRelease(void *renderer) { free(renderer); }
struct control *JRSUIControlCreate(Boolean flipped) {
    struct control *c = calloc(1, sizeof *c);
    if (c) c->state = Active, c->size = Regular;
    return c;
}
void JRSUIControlRelease(struct control *c) { free(c); }
#define SETTER(name, field) void JRSUIControlSet##name(struct control *c, int value) { c->field = value; }
SETTER(Widget, widget)
SETTER(State, state)
SETTER(Size, size)
SETTER(Direction, direction)
SETTER(Orientation, orientation)
SETTER(AlignmentHorizontal, horizontal)
SETTER(AlignmentVertical, vertical)
SETTER(SegmentPosition, segment)
SETTER(ScrollBarPart, part)
SETTER(Variant, variant)
SETTER(WindowType, window)
void JRSUIControlSetShowArrows(struct control *c, Boolean flag) { c->arrows = flag; }
void JRSUIControlSetAnimating(struct control *c, Boolean flag) { c->animating = flag; }
void JRSUIControlSetValueByKey(struct control *c, CFStringRef key, CFTypeRef value) {
    for (int i = 1; key && i < KeyCount; i++) {
        if (![keys[i] isEqualToString:(__bridge NSString *)key]) continue;
        c->values[i] = value ? [(__bridge NSNumber *)value doubleValue] : 0;
        return;
    }
}

static BOOL off(const struct control *c) { return c->state == Disabled; }
static uint32_t theme_state(const struct control *c) {
    return c->state == Disabled ? 7 : c->state == Pressed ? 2 : c->state == Inactive ? 0 : 1;
}
static int sized(const struct control *c, int regular, int small, int mini) {
    return c->size == Mini ? mini : c->size == Small ? small : regular;
}
static void button(const struct control *c, CGContextRef cg, CGRect r, int kind, int adornment) {
    ButtonInfo info = {.state = theme_state(c), .kind = (uint16_t)kind, .value = (uint16_t)c->values[ValueKey],
                       .adornment = (uint16_t)(adornment | (c->values[FocusedKey] ? 1 << 2 : 0))};
    HIThemeDrawButton(&r, &info, cg, Upright, NULL);
}
static void frame(const struct control *c, CGContextRef cg, CGRect r, int kind) {
    FrameInfo info = {.kind = (uint32_t)kind, .state = theme_state(c), .isFocused = c->values[FocusedKey] != 0};
    if (!c->values[FrameOnlyKey]) {
        [NSColor.textBackgroundColor setFill];
        NSRectFillUsingOperation(CGRectInset(r, 1, 1), NSCompositingOperationSourceOver);
    }
    HIThemeDrawFrame(&r, &info, cg, Upright);
}
static void rounded(CGRect r, CGFloat radius, NSColor *fill, NSColor *edge) {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:edge ? CGRectInset(r, 0.5, 0.5) : r xRadius:radius yRadius:radius];
    [fill setFill];
    if (fill) [path fill];
    [edge setStroke];
    if (edge) [path stroke];
}
static void track(const struct control *c, CGContextRef cg, CGRect r, int kind) {
    double max = c->values[MaximumValueKey] > 0 ? c->values[MaximumValueKey] : 1;
    TrackInfo info = {.kind = (uint16_t)kind, .bounds = r, .max = 10000, .value = (int32_t)(10000 * c->values[ValueKey] / max),
                      .attributes = c->orientation == Vertical ? 0 : 1, .enableState = off(c)};
    if (c->direction == Left || c->direction == West) info.attributes |= 1 << 1;
    if (kind == 4) info.part.phase = (uint8_t)((int)c->values[AnimationFrameKey] % 32);
    HIThemeDrawTrack(&info, NULL, cg, Upright);
}

/* A scroll bar's thumb, measured along the bar from its start. The start
 * and the proportion are parts of everything that scrolls. */
static void thumb_span(const struct control *c, CGFloat length, CGFloat *at, CGFloat *size) {
    double shown = fmin(1, fmax(0, c->values[ThumbProportionKey])), start = fmax(0, c->values[ThumbStartKey]);
    *size = fmin(length, fmax(20, length * shown));
    *at = shown < 1 ? (length - *size) * fmin(1, start / (1 - shown)) : 0;
}
static CGRect scroll_part(const struct control *c, CGRect r, int part) {
    CGFloat length = c->orientation == Vertical ? r.size.height : r.size.width, at, size;
    if (c->values[NothingToScrollKey]) return CGRectZero;
    thumb_span(c, length, &at, &size);
    if (part == TrackMin) size = at, at = 0;
    else if (part == TrackMax) at += size, size = length - at;
    else if (part != Thumb) return CGRectZero; /* no arrows since macOS 10.7 */
    return c->orientation == Vertical ? CGRectMake(r.origin.x, r.origin.y + at, r.size.width, size)
                                      : CGRectMake(r.origin.x + at, r.origin.y, size, r.size.height);
}
static void scroll_bar(const struct control *c, CGRect r) {
    [[NSColor.labelColor colorWithAlphaComponent:0.06] setFill];
    NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
    if (c->values[NothingToScrollKey] || off(c)) return;
    CGRect thumb = scroll_part(c, r, Thumb);
    if (c->orientation == Vertical) thumb.origin.y = 2 * r.origin.y + r.size.height - CGRectGetMaxY(thumb); /* from the top */
    thumb = CGRectInset(thumb, 3, 3);
    rounded(thumb, fmin(thumb.size.width, thumb.size.height) / 2,
            [NSColor.labelColor colorWithAlphaComponent:c->state == Pressed || c->part == Thumb ? 0.55 : 0.4], nil);
}

static void spinner(const struct control *c, CGRect r) {
    CGFloat side = fmin(r.size.width, r.size.height) / 2;
    int frame = (int)c->values[AnimationFrameKey];
    for (int i = 0; i < 12; i++) {
        double angle = M_PI / 2 - i * M_PI / 6;
        NSBezierPath *spoke = [NSBezierPath bezierPath];
        [spoke moveToPoint:NSMakePoint(CGRectGetMidX(r) + cos(angle) * side * 0.5, CGRectGetMidY(r) + sin(angle) * side * 0.5)];
        [spoke lineToPoint:NSMakePoint(CGRectGetMidX(r) + cos(angle) * side * 0.9, CGRectGetMidY(r) + sin(angle) * side * 0.9)];
        spoke.lineWidth = side / 6;
        [[NSColor.labelColor colorWithAlphaComponent:0.15 + 0.6 * ((i - frame % 12 + 12) % 12) / 11] setStroke];
        [spoke stroke];
    }
}
static void window_button(const struct control *c, CGRect r) {
    NSColor *colour = c->state == Inactive || off(c) ? [NSColor.labelColor colorWithAlphaComponent:0.2]
                    : c->widget == TitleBarCloseBox ? NSColor.systemRedColor
                    : c->widget == TitleBarZoomBox ? NSColor.systemGreenColor : NSColor.systemYellowColor;
    CGFloat side = fmin(12, fmin(r.size.width, r.size.height));
    rounded(CGRectMake(CGRectGetMidX(r) - side / 2, CGRectGetMidY(r) - side / 2, side, side), side / 2, colour, NSColor.separatorColor);
}
static void combo_box(const struct control *c, CGContextRef cg, CGRect r) {
    CGRect arrow = r;
    if (!c->values[ArrowsOnlyKey]) {
        frame(c, cg, r, 0);
        arrow.origin.x = CGRectGetMaxX(r) - fmin(r.size.width, r.size.height);
        arrow.size.width = fmin(r.size.width, r.size.height);
    }
    ButtonInfo info = {.state = theme_state(c), .kind = 4, .adornment = 0};
    HIThemeDrawButton(&arrow, &info, cg, Upright, NULL);
}

static void draw(const struct control *c, CGContextRef cg, CGRect r) {
    StateInfo state = {.state = theme_state(c)};
    NSColor *edge = NSColor.separatorColor;
    switch (c->widget) {
    case ButtonCheckBox: button(c, cg, r, sized(c, 1, 13, 19), 0); break;
    case ButtonRadio: button(c, cg, r, sized(c, 2, 14, 20), 0); break;
    case ButtonPush: case ButtonPushScope: case ButtonPushScope2: case ButtonPushTextured: case ButtonPushInset: case ButtonPushInset2:
        button(c, cg, r, sized(c, 25, 26, 27), c->state == Pulsed);
        break;
    case ButtonPopUp: case ButtonPopUpInset: case ButtonPopUpSquare: button(c, cg, r, sized(c, 28, 29, 30), 0); break;
    case ButtonPopDown: case ButtonPopDownInset: case ButtonPopDownSquare: button(c, cg, r, sized(c, 16, 17, 18), 0); break;
    case ButtonComboBox: case ButtonComboBoxInset: combo_box(c, cg, r); break;
    case ButtonDisclosure: case DisclosureTriangle: {
        struct control open = *c;
        open.values[ValueKey] = c->direction == Down || c->direction == South;
        button(&open, cg, r, 6, c->direction == Left || c->direction == West ? 1 << 4 : 0);
        break;
    }
    case ButtonListHeader:
        button(c, cg, r, 10, c->direction == Up || c->direction == North ? 1 << 8 : c->direction == Down || c->direction == South ? 0 : 1 << 12);
        break;
    case ButtonLittleArrows: button(c, cg, r, sized(c, 7, 21, 22), 0); break;
    case ButtonBevel: case ButtonBevelInset: button(c, cg, r, 3, 0); break;
    case ButtonBevelRound: button(c, cg, r, 15, 0); break;
    case ButtonRound: case ButtonRoundInset: case ButtonRoundInset2: button(c, cg, r, 11, 0); break;
    case ButtonRoundHelp: {
        button(c, cg, r, 11, 0);
        NSDictionary *a = @{NSFontAttributeName: [NSFont boldSystemFontOfSize:12],
                            NSForegroundColorAttributeName: off(c) ? NSColor.disabledControlTextColor : NSColor.controlTextColor};
        NSSize s = [@"?" sizeWithAttributes:a];
        [@"?" drawAtPoint:NSMakePoint(CGRectGetMidX(r) - s.width / 2, CGRectGetMidY(r) - s.height / 2) withAttributes:a];
        break;
    }
    case ButtonSearchFieldFind: case ButtonSearchFieldCancel: {
        CGFloat side = fmin(12, fmin(r.size.width, r.size.height)), x = CGRectGetMidX(r) - side / 2, y = CGRectGetMidY(r) - side / 2;
        NSBezierPath *p = [NSBezierPath bezierPath];
        if (c->widget == ButtonSearchFieldFind) {
            [p appendBezierPathWithOvalInRect:NSMakeRect(x + 1, y + side * 0.35, side * 0.6, side * 0.6)];
            [p moveToPoint:NSMakePoint(x + side * 0.6, y + side * 0.42)];
            [p lineToPoint:NSMakePoint(x + side * 0.95, y + side * 0.05)];
        } else {
            [p moveToPoint:NSMakePoint(x + side * 0.25, y + side * 0.25)];
            [p lineToPoint:NSMakePoint(x + side * 0.75, y + side * 0.75)];
            [p moveToPoint:NSMakePoint(x + side * 0.25, y + side * 0.75)];
            [p lineToPoint:NSMakePoint(x + side * 0.75, y + side * 0.25)];
        }
        p.lineWidth = 1.5;
        [NSColor.secondaryLabelColor setStroke];
        [p stroke];
        break;
    }
    case ButtonSegmented: case ButtonSegmentedInset: case ButtonSegmentedInset2: case ButtonSegmentedSCurve:
    case ButtonSegmentedTextured: case ButtonSegmentedToolbar: case Tab: {
        BOOL chosen = c->values[ValueKey] || (c->widget == Tab && c->state == Pressed);
        TabInfo info = {.style = chosen ? off(c) ? 6 : 3 : off(c) ? 5 : c->state == Pressed ? 1 : 0};
        HIThemeDrawTab(&r, &info, cg, Upright, NULL);
        break;
    }
    case DividerSeparatorBar: case DividerSplitter: case DividerGrabber: HIThemeDrawSeparator(&r, &state, cg, Upright); break;
    case FrameGroupBox: case FrameGroupBoxSecondary: case FrameWell: HIThemeDrawGroupBox(&r, &state, cg, Upright); break;
    case FrameTextField: frame(c, cg, r, 0); break;
    case FrameListBox: frame(c, cg, r, 1); break;
    case FrameTextFieldRound:
        rounded(r, r.size.height / 2, c->values[FrameOnlyKey] ? nil : NSColor.textBackgroundColor,
                c->values[FocusedKey] ? NSColor.keyboardFocusIndicatorColor : edge);
        break;
    case FramePlacard: case ToolbarItemWell: rounded(r, 0, NSColor.controlColor, edge); break;
    case ProgressBar: case ProgressRelevance: track(c, cg, r, 3); break;
    case ProgressIndeterminateBar: track(c, cg, r, 4); break;
    case ProgressSpinner: case Synchronization: spinner(c, r); break;
    case Slider: { /* its thumb is another control, and it is not told the value */
        BOOL vertical = c->orientation == Vertical;
        CGRect groove = vertical ? CGRectMake(CGRectGetMidX(r) - 2, r.origin.y, 4, r.size.height)
                                 : CGRectMake(r.origin.x, CGRectGetMidY(r) - 2, r.size.width, 4);
        rounded(groove, 2, [NSColor.labelColor colorWithAlphaComponent:0.15], nil);
        break;
    }
    case SliderThumb: case Dial: {
        CGFloat side = fmin(16, fmin(r.size.width, r.size.height));
        rounded(CGRectMake(CGRectGetMidX(r) - side / 2, CGRectGetMidY(r) - side / 2, side, side), side / 2,
                off(c) ? NSColor.controlColor : c->state == Pressed ? [NSColor colorWithWhite:0.9 alpha:1] : NSColor.whiteColor, edge);
        break;
    }
    case ScrollBar: scroll_bar(c, r); break;
    case Gradient:
    case MenuItem:
    case MenuTitle: {
        BOOL side = c->widget == Gradient, picked = side ? c->variant >= 8 : c->state == Pressed || c->state == Rollover;
        NSColor *fill = picked ? NSColor.selectedContentBackgroundColor : side ? NSColor.controlBackgroundColor : nil;
        [fill setFill];
        if (fill) NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
        break;
    }
    case Menu: rounded(r, 5, NSColor.windowBackgroundColor, edge); break;
    case Background: case MenuBar:
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(r);
        break;
    case TitleBarCloseBox: case TitleBarCollapseBox: case TitleBarZoomBox: case TitleBarToolbarButton: window_button(c, r); break;
    case WindowFrame: {
        CGFloat bar = c->values[28] > 0 ? c->values[28] : 22;
        rounded(r, 6, nil, edge);
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(CGRectMake(r.origin.x + 1, CGRectGetMaxY(r) - bar, r.size.width - 2, bar - 1));
        break;
    }
    }
}
void JRSUIControlDraw(void *renderer, struct control *c, CGContextRef cg, CGRect bounds) {
    if (!c || !cg) return;
    CGContextSaveGState(cg);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO]];
    draw(c, cg, bounds);
    [NSGraphicsContext restoreGraphicsState];
    CGContextRestoreGState(cg);
}

/* Points and parts are measured from the top left. */
int JRSUIControlGetHitPart(void *renderer, struct control *c, CGRect bounds, CGPoint point) {
    if (!CGRectContainsPoint(bounds, point)) return HitNone;
    if (c->widget != ScrollBar) return HitAny;
    if (CGRectContainsPoint(scroll_part(c, bounds, Thumb), point)) return HitThumb;
    if (CGRectContainsPoint(scroll_part(c, bounds, TrackMin), point)) return HitTrackMin;
    return CGRectContainsPoint(scroll_part(c, bounds, TrackMax), point) ? HitTrackMax : HitNone;
}
CGRect JRSUIControlGetScrollBarPartBounds(struct control *c, CGRect bounds, int part) { return scroll_part(c, bounds, part); }
/* How far a drag of the thumb scrolls: length is all there is, shown what
 * the bar shows of it. */
CGFloat JRSUIControlGetScrollBarOffsetFor(struct control *c, CGRect bounds, CGFloat offset, CGFloat shown, CGFloat length) {
    CGFloat along = c->orientation == Vertical ? bounds.size.height : bounds.size.width, at, size;
    thumb_span(c, along, &at, &size);
    return along > size ? offset * (length - shown) / (along - size) : 0;
}
Boolean JRSUIControlShouldScrollToClick(void) { return false; }

/* ---- text ---- */

/* A rendering style is Java's two hints: SunHints' values for antialiasing
 * (1 is off) and for fractional metrics (2 is on). */
int JRSFontGetRenderingStyleForHints(int fractional, int antialias) { return (fractional & 0xf) << 4 | (antialias & 0xf); }
int JRSFontAlignStyleForFractionalMeasurement(int style) { return style; }
bool JRSFontStyleUsesFractionalMetrics(int style) { return style >> 4 == 2; }
void JRSFontSetRenderingStyleOnContext(CGContextRef cg, int style) {
    CGContextSetShouldAntialias(cg, (style & 0xf) != 1);
    CGContextSetShouldSubpixelPositionFonts(cg, JRSFontStyleUsesFractionalMetrics(style));
}
/* Each glyph's box, and the box of them all. */
CGRect JRSFontGetBoundingBoxesForGlyphsAndStyle(CTFontRef font, const CGAffineTransform *transform, int style,
                                                const CGGlyph *glyphs, size_t count, CGRect *boxes) {
    CGRect all = CTFontGetBoundingRectsForGlyphs(font, kCTFontOrientationDefault, glyphs, boxes, (CFIndex)count);
    if (!transform) return all;
    for (size_t i = 0; boxes && i < count; i++) boxes[i] = CGRectApplyAffineTransform(boxes[i], *transform);
    return CGRectApplyAffineTransform(all, *transform);
}
/* A font that has the first character font lacks, and its glyphs. */
CTFontRef JRSFontCreateFallbackFontForCharacters(CTFontRef font, const UniChar *characters, CGGlyph *glyphs, CFIndex count) {
    CFStringRef text = CFStringCreateWithCharacters(NULL, characters, count);
    CTFontRef other = CTFontCreateForString(font, text, CFRangeMake(0, count));
    CFRelease(text);
    if (other && CTFontGetGlyphsForCharacters(other, characters, glyphs, count)) return other;
    if (other) CFRelease(other);
    return NULL;
}

/* ---- what it adds to AppKit's classes ---- */

/* A menu whose items Java draws tells its delegate where they are. */
static const char kJavaMenuKey, kJavaMenuDelegateKey;
@implementation NSMenu (JavaRuntimeSupport)
+ (NSMenu *)javaMenuWithTitle:(NSString *)title {
    NSMenu *menu = [[self alloc] initWithTitle:title ?: @""];
    objc_setAssociatedObject(menu, &kJavaMenuKey, @YES, OBJC_ASSOCIATION_RETAIN);
    return menu;
}
- (BOOL)isJavaMenu { return objc_getAssociatedObject(self, &kJavaMenuKey) != nil; }
- (id)javaMenuDelegate { return objc_getAssociatedObject(self, &kJavaMenuDelegateKey); }
- (void)setJavaMenuDelegate:(id)delegate { objc_setAssociatedObject(self, &kJavaMenuDelegateKey, delegate, OBJC_ASSOCIATION_ASSIGN); }
@end

@interface NSCursor (BittenDiagonals)
+ (NSCursor *)_windowResizeNorthEastSouthWestCursor;
+ (NSCursor *)_windowResizeNorthWestSouthEastCursor;
@end
@implementation NSCursor (JavaRuntimeSupport)
+ (void)javaSetAllowsCursorSetInBackground:(BOOL)flag {}
+ (NSCursor *)javaBusyButClickableCursor { return [self arrowCursor]; }
+ (NSCursor *)javaMoveCursor { return [self openHandCursor]; }
+ (NSCursor *)javaResizeNECursor { return [self _windowResizeNorthEastSouthWestCursor]; }
+ (NSCursor *)javaResizeSWCursor { return [self _windowResizeNorthEastSouthWestCursor]; }
+ (NSCursor *)javaResizeNWCursor { return [self _windowResizeNorthWestSouthEastCursor]; }
+ (NSCursor *)javaResizeSECursor { return [self _windowResizeNorthWestSouthEastCursor]; }
@end

@interface JRSAppKitAWT : NSObject
@end
@implementation JRSAppKitAWT
+ (void)registerAWTAppWithOptions:(NSDictionary *)options {}
+ (void)markAppIsDaemon {}
+ (id)awtAppDelegate { return nil; }
@end

/* No input method composes text here, so keys always reach Java as they are. */
@interface NSEvent (JavaRuntimeSupport)
- (BOOL)willBeHandledByComplexInputMethod;
@end
@implementation NSEvent (JavaRuntimeSupport)
- (BOOL)willBeHandledByComplexInputMethod { return NO; }
@end

/* The input methods, by locale: the user's own, and no other to change to. */
@interface JRSInputMethodController : NSObject
@end
@implementation JRSInputMethodController
+ (instancetype)controller {
    static JRSInputMethodController *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
- (NSString *)currentInputMethodLocale { return NSLocale.currentLocale.localeIdentifier; }
- (NSArray *)availableInputMethodLocales { return @[self.currentInputMethodLocale]; }
- (NSString *)currentInputMethodName { return nil; }
- (void)setCurrentInputMethodForLocale:(NSString *)locale {}
@end

@implementation NSCursor (JavaDrag)
+ (NSCursor *)_genericDragCursor { return [self closedHandCursor]; }
@end
@implementation NSApplication (JavaRuntimeSupport)
- (void)showHelp:(id)sender {}
@end
@implementation NSRunningApplication (JavaRuntimeSupport)
- (NSInteger)executableArchitecture { return 0x01000007; /* NSBundleExecutableArchitectureX86_64 */ }
@end
