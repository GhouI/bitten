/* HITheme (Carbon's theme drawing) and CFUserNotification alerts, with
 * AppKit's colours, fonts and panels. wxWidgets, Qt and other toolkits draw
 * their own controls through these. A normal orientation means the context
 * has its origin at the top left, an inverted one that it does not. */
#import <AppKit/AppKit.h>
#import "AppKitThemedCell.h"
#include <math.h>

@interface NSColor (AlternatingRows) /* AppKitDynamicColor.m */
+ (NSArray<NSColor *> *)alternatingContentBackgroundColors;
@end

typedef uint8_t UInt8;
typedef uint16_t UInt16;
typedef uint32_t UInt32;
typedef int16_t SInt16;

typedef int32_t OSStatus;

enum { noErr = 0, kParamErr = -50 };

void bitten_cg_set_focus_ring(CGContextRef c, int where, CGFloat width, CGColorRef color); /* CoreGraphics' context.c */

/* The draw infos keep Carbon's two-byte packing. */
#pragma pack(push, 2)
typedef struct { UInt32 version, state; UInt16 kind, value, adornment; } ButtonInfo;
typedef struct { UInt32 version, kind, state; Boolean isFocused; } FrameInfo;
typedef struct { UInt32 version, state, kind; } StateInfo;
typedef struct { UInt32 version, state; UInt16 orientation, size; } ArrowInfo;
typedef struct {
    UInt32 version;
    UInt16 kind;
    CGRect bounds;
    SInt32 min, max, value;
    UInt32 reserved;
    UInt16 attributes;
    UInt8 enableState, filler;
    union { SInt32 viewsize; UInt8 thumbDir, phase; } part;
} TrackInfo;
typedef struct {
    UInt32 version, state;
    UInt16 fontID;
    UInt8 pad[2];
    UInt32 horizontal, vertical, options, truncation, maxLines;
    Boolean truncated;
    UInt8 filler;
    const void *font;
} TextInfo;
typedef struct { UInt32 version, state; UInt16 kind, direction, size; } GrowBoxInfo;
typedef struct { UInt32 version; UInt16 style, direction; UInt32 size, adornment, kind, position; } TabInfo;
typedef struct { UInt32 version; UInt16 type, state; } MenuItemInfo;
typedef struct { UInt32 version, state; UInt16 type; UInt32 attributes; CGFloat titleHeight, titleWidth; } WindowInfo;
typedef struct { UInt32 version, state; UInt16 widget; UInt32 windowState; UInt16 windowType; UInt32 attributes; CGFloat titleHeight, titleWidth; } WidgetInfo;
#pragma pack(pop)

enum { Inactive = 0, Active = 1, Pressed = 2, PressedDown = 3, Unavailable = 7, UnavailableInactive = 8 };
NSColor *bn_control_edge(void) { return [NSColor.labelColor colorWithAlphaComponent:0.22]; }

static BOOL disabled(UInt32 state) { return state == Unavailable || state == UnavailableInactive; }

static void draw(CGContextRef cg, UInt32 orientation, void (^body)(void)) {
    if (!cg) return;
    CGContextSaveGState(cg);
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:cg flipped:orientation == 0]];
    body();
    [NSGraphicsContext restoreGraphicsState];
    CGContextRestoreGState(cg);
}
/* A point of the unit square, measured from the top left of r. */
static NSPoint spot(CGRect r, BOOL down, double x, double y) {
    return NSMakePoint(r.origin.x + x * r.size.width, r.origin.y + (down ? y : 1 - y) * r.size.height);
}
static void stroke_points(CGRect r, BOOL down, NSColor *c, CGFloat width, int n, const double (*p)[2]) {
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:spot(r, down, p[0][0], p[0][1])];
    for (int i = 1; i < n; i++) [path lineToPoint:spot(r, down, p[i][0], p[i][1])];
    path.lineWidth = width;
    [c setStroke];
    [path stroke];
}
enum { PointLeft, PointRight, PointUp, PointDown };
static void triangle(CGRect r, BOOL down, NSColor *c, int way) {
    static const double corners[4][3][2] = {
        {{1, 0}, {1, 1}, {0.1, 0.5}}, {{0, 0}, {0, 1}, {0.9, 0.5}}, {{0, 0.9}, {1, 0.9}, {0.5, 0}}, {{0, 0.1}, {1, 0.1}, {0.5, 1}}};
    NSBezierPath *path = [NSBezierPath bezierPath];
    [path moveToPoint:spot(r, down, corners[way][0][0], corners[way][0][1])];
    for (int i = 1; i < 3; i++) [path lineToPoint:spot(r, down, corners[way][i][0], corners[way][i][1])];
    [path closePath];
    [c setFill];
    [path fill];
}
static CGRect centered(CGRect r, CGFloat w, CGFloat h) {
    return CGRectMake(r.origin.x + (r.size.width - w) / 2, r.origin.y + (r.size.height - h) / 2, w, h);
}
static void rounded(CGRect r, CGFloat radius, NSColor *fill, NSColor *edge) {
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 0.5, 0.5) xRadius:radius yRadius:radius];
    [fill setFill];
    [path fill];
    [edge setStroke];
    [path stroke];
}

static void menu_arrows(CGRect r, BOOL down, BOOL single, NSColor *ink) {
    CGRect arrows = CGRectMake(NSMaxX(r) - 16, r.origin.y, 12, r.size.height);
    CGFloat up = down ? -4 : 4;
    if (single) {
        triangle(centered(arrows, 7, 5), down, ink, PointDown);
        return;
    }
    triangle(NSOffsetRect(centered(arrows, 6, 4), 0, up), down, ink, PointUp);
    triangle(NSOffsetRect(centered(arrows, 6, 4), 0, -up), down, ink, PointDown);
}
void bn_draw_menu_arrows(NSRect frame, BOOL single, NSColor *ink) {
    menu_arrows(frame, NSGraphicsContext.currentContext.isFlipped, single, ink);
}

/* ---- buttons ---- */

enum {
    PushButton = 0, CheckBox, RadioButton, BevelButton, ArrowButton, PopupButton, DisclosureTriangle, IncDecButton, SmallBevel,
    LargeBevel, HeaderButton, RoundButton, LargeRound, SmallCheckBox, SmallRadio, RoundedBevel, ComboBox, SmallComboBox, MiniComboBox,
    MiniCheckBox, MiniRadio, SmallIncDec, MiniIncDec, SmallArrow, MiniArrow, NormalPush, SmallPush, MiniPush, NormalPopup, SmallPopup,
    MiniPopup, InsetBevel, TexturedPush, SmallTexturedPush, HelpButton
};
static BOOL is_check(int k) { return k == CheckBox || k == SmallCheckBox || k == MiniCheckBox; }
static BOOL is_radio(int k) { return k == RadioButton || k == SmallRadio || k == MiniRadio; }
static CGRect indicator(int kind, CGRect r) {
    CGFloat side = kind == CheckBox || kind == RadioButton ? 14 : kind == SmallCheckBox || kind == SmallRadio ? 12 : 10;
    return CGRectMake(r.origin.x + 1, r.origin.y + (r.size.height - side) / 2, side, side);
}

OSStatus HIThemeDrawButton(const CGRect *bounds, const ButtonInfo *info, CGContextRef cg, UInt32 orientation, CGRect *label) {
    if (!bounds || !info) return kParamErr;
    CGRect r = *bounds;
    BOOL down = orientation == 0, off = disabled(info->state), pressed = info->state == Pressed;
    int kind = info->kind;
    if (label) {
        *label = NSInsetRect(r, 4, 1);
        if (is_check(kind) || is_radio(kind)) {
            CGFloat gone = NSMaxX(indicator(kind, r)) + 4 - r.origin.x;
            *label = CGRectMake(r.origin.x + gone, r.origin.y, MAX(0, r.size.width - gone), r.size.height);
        }
    }
    draw(cg, orientation, ^{
        NSColor *ink = off ? NSColor.disabledControlTextColor : NSColor.controlTextColor, *edge = bn_control_edge();
        NSColor *face = pressed ? NSColor.selectedControlColor : NSColor.controlColor, *accent = NSColor.controlAccentColor;
        if (is_check(kind) || is_radio(kind)) {
            CGRect box = indicator(kind, r);
            BOOL lit = info->value && !off;
            rounded(box, is_radio(kind) ? box.size.width / 2 : 3, lit ? accent : NSColor.controlBackgroundColor, edge);
            NSColor *mark = lit ? NSColor.whiteColor : ink;
            if (info->value == 2) {
                stroke_points(box, down, mark, 2, 2, (const double[][2]){{0.25, 0.5}, {0.75, 0.5}});
            } else if (info->value && is_radio(kind)) {
                [mark setFill];
                [[NSBezierPath bezierPathWithOvalInRect:centered(box, box.size.width * 0.4, box.size.height * 0.4)] fill];
            } else if (info->value) {
                stroke_points(box, down, mark, 1.75, 3, (const double[][2]){{0.24, 0.52}, {0.43, 0.72}, {0.77, 0.27}});
            }
        } else if (kind == DisclosureTriangle) {
            triangle(centered(r, 9, 9), down, NSColor.secondaryLabelColor,
                     info->value ? PointDown : info->adornment & 1 << 4 ? PointLeft : PointRight);
        } else if (kind == HeaderButton) {
            [(info->value ? NSColor.unemphasizedSelectedContentBackgroundColor : NSColor.controlBackgroundColor) setFill];
            NSRectFill(r);
            [edge setFill];
            NSRectFill(CGRectMake(r.origin.x, down ? NSMaxY(r) - 1 : r.origin.y, r.size.width, 1));
            NSRectFill(CGRectMake(NSMaxX(r) - 1, r.origin.y + 3, 1, MAX(0, r.size.height - 6)));
            if (info->value && !(info->adornment & 1 << 12))
                triangle(CGRectMake(NSMaxX(r) - 14, NSMidY(r) - 2.5, 7, 5), down, NSColor.secondaryLabelColor,
                         info->adornment & 1 << 8 ? PointUp : PointDown);
        } else if (kind == IncDecButton || kind == SmallIncDec || kind == MiniIncDec) {
            rounded(r, 4, NSColor.controlColor, edge);
            CGRect half = CGRectMake(r.origin.x, r.origin.y, r.size.width, r.size.height / 2);
            CGRect other = NSOffsetRect(half, 0, half.size.height);
            if (pressed || info->state == PressedDown) {
                [NSColor.selectedControlColor setFill];
                [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(pressed == down ? half : other, 1, 1) xRadius:3 yRadius:3] fill];
            }
            triangle(centered(down ? half : other, 6, 4), down, ink, PointUp);
            triangle(centered(down ? other : half, 6, 4), down, ink, PointDown);
        } else {
            BOOL menu = kind == PopupButton || (kind >= NormalPopup && kind <= MiniPopup) || (kind >= ComboBox && kind <= MiniComboBox);
            BOOL square = kind == BevelButton || kind == SmallBevel || kind == LargeBevel || kind == InsetBevel;
            CGFloat radius = square ? 0 : kind == RoundButton || kind == LargeRound || kind == HelpButton ? MIN(r.size.width, r.size.height) / 2 : 5;
            BOOL primary = (kind == PushButton || (kind >= NormalPush && kind <= MiniPush)) && info->adornment & 1 && !off;
            rounded(r, radius, primary ? accent : info->value && square ? NSColor.selectedControlColor : face, edge);
            if (menu) {
                menu_arrows(r, down, kind >= ComboBox && kind <= MiniComboBox, ink);
            } else if (kind == ArrowButton || kind == SmallArrow || kind == MiniArrow) {
                int way = info->adornment & 1 << 6 ? PointLeft : info->adornment & 1 << 10 ? PointRight
                        : info->adornment & 1 << 9 ? PointUp : PointDown;
                triangle(centered(r, 7, 5), down, ink, way);
            }
        }
        if (info->adornment & 1 << 2) {
            [[NSColor.keyboardFocusIndicatorColor colorWithAlphaComponent:0.6] setStroke];
            NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, -1, -1) xRadius:6 yRadius:6];
            ring.lineWidth = 3;
            [ring stroke];
        }
    });
    return noErr;
}
/* The same button for a cell, in the current context. */
BOOL bn_draw_themed_cell(NSRect frame, BNThemedCell what, NSControlSize size, NSInteger state, BOOL enabled, BOOL pressed) {
    static const UInt16 kinds[][3] = {
        [BNThemedCheckBox] = {CheckBox, SmallCheckBox, MiniCheckBox}, [BNThemedRadio] = {RadioButton, SmallRadio, MiniRadio},
        [BNThemedDisclosure] = {DisclosureTriangle, DisclosureTriangle, DisclosureTriangle},
        [BNThemedStepper] = {IncDecButton, SmallIncDec, MiniIncDec},
        [BNThemedPopUp] = {NormalPopup, SmallPopup, MiniPopup}, [BNThemedPullDown] = {ComboBox, SmallComboBox, MiniComboBox}};
    NSGraphicsContext *context = NSGraphicsContext.currentContext;
    if (what == BNThemedNone || !context.CGContext) return NO;
    ButtonInfo info = {.state = !enabled ? Unavailable : pressed ? Pressed : Active,
                       .kind = kinds[what][size == NSControlSizeSmall ? 1 : size == NSControlSizeMini ? 2 : 0],
                       .value = state == NSControlStateValueMixed ? 2 : state == NSControlStateValueOn};
    if (what == BNThemedStepper && enabled && state) info.state = state == 1 ? Pressed : PressedDown;
    CGRect r = frame;
    HIThemeDrawButton(&r, &info, context.CGContext, context.isFlipped ? 0 : 1, NULL);
    return YES;
}
OSStatus HIThemeGetButtonContentBounds(const CGRect *bounds, const ButtonInfo *info, CGRect *out) {
    return bounds && info && out ? HIThemeDrawButton(bounds, info, NULL, 0, out) : kParamErr;
}
OSStatus HIThemeGetButtonBackgroundBounds(const CGRect *bounds, const ButtonInfo *info, CGRect *out) {
    if (!bounds || !info || !out) return kParamErr;
    *out = info->adornment & 1 << 2 ? NSInsetRect(*bounds, -3, -3) : *bounds;
    return noErr;
}
OSStatus HIThemeDrawPopupArrow(const CGRect *bounds, const ArrowInfo *info, CGContextRef cg, UInt32 orientation) {
    if (!bounds || !info) return kParamErr;
    static const int ways[] = {PointLeft, PointDown, PointRight, PointUp};
    CGRect r = *bounds;
    draw(cg, orientation, ^{
        triangle(centered(r, 7, 5), orientation == 0, disabled(info->state) ? NSColor.disabledControlTextColor : NSColor.controlTextColor,
                 ways[info->orientation & 3]);
    });
    return noErr;
}

/* ---- frames, separators, backgrounds ---- */

OSStatus HIThemeDrawFocusRect(const CGRect *bounds, Boolean focused, CGContextRef cg, UInt32 orientation) {
    if (!bounds) return kParamErr;
    CGRect r = *bounds;
    if (focused) draw(cg, orientation, ^{
        NSBezierPath *ring = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, -1.5, -1.5) xRadius:3 yRadius:3];
        ring.lineWidth = 3;
        [[NSColor.keyboardFocusIndicatorColor colorWithAlphaComponent:0.6] setStroke];
        [ring stroke];
    });
    return noErr;
}
/* Between these two calls the program draws the outline to be ringed. */
OSStatus HIThemeBeginFocus(CGContextRef cg, UInt32 ring, void *reserved) {
    if (!cg) return kParamErr;
    CGContextSaveGState(cg);
    static const int placements[] = {1, 3, 2}; /* alone, over the outline, under it */
    bitten_cg_set_focus_ring(cg, placements[ring <= 2 ? ring : 0], 3, NSColor.keyboardFocusIndicatorColor.CGColor);
    CGContextBeginTransparencyLayer(cg, NULL);
    return noErr;
}
OSStatus HIThemeEndFocus(CGContextRef cg) {
    if (!cg) return kParamErr;
    CGContextEndTransparencyLayer(cg);
    CGContextRestoreGState(cg);
    return noErr;
}
OSStatus HIThemeDrawFrame(const CGRect *bounds, const FrameInfo *info, CGContextRef cg, UInt32 orientation) {
    if (!bounds || !info) return kParamErr;
    CGRect r = *bounds;
    draw(cg, orientation, ^{
        CGFloat radius = info->kind >= 1000 ? r.size.height / 2 : 0;
        [NSColor.separatorColor setStroke];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(r, 0.5, 0.5) xRadius:radius yRadius:radius] stroke];
    });
    return info->isFocused ? HIThemeDrawFocusRect(bounds, 1, cg, orientation) : noErr;
}
OSStatus HIThemeDrawGroupBox(const CGRect *bounds, const StateInfo *info, CGContextRef cg, UInt32 orientation) {
    if (!bounds || !info) return kParamErr;
    CGRect r = *bounds;
    draw(cg, orientation, ^{ rounded(r, 5, [NSColor.labelColor colorWithAlphaComponent:0.04], NSColor.separatorColor); });
    return noErr;
}
static OSStatus line(const CGRect *bounds, const void *info, CGContextRef cg, UInt32 orientation) {
    if (!bounds || !info) return kParamErr;
    CGRect r = *bounds;
    draw(cg, orientation, ^{
        [NSColor.separatorColor setFill];
        NSRectFillUsingOperation(r.size.width > r.size.height ? CGRectMake(r.origin.x, floor(NSMidY(r)), r.size.width, 1)
                                                              : CGRectMake(floor(NSMidX(r)), r.origin.y, 1, r.size.height),
                                 NSCompositingOperationSourceOver);
    });
    return noErr;
}
OSStatus HIThemeDrawSeparator(const CGRect *r, const StateInfo *info, CGContextRef cg, UInt32 orientation) { return line(r, info, cg, orientation); }
OSStatus HIThemeDrawPaneSplitter(const CGRect *r, const StateInfo *info, CGContextRef cg, UInt32 orientation) { return line(r, info, cg, orientation); }
static OSStatus panel(const CGRect *bounds, const void *info, CGContextRef cg, UInt32 orientation) {
    if (!bounds || !info) return kParamErr;
    CGRect r = *bounds;
    draw(cg, orientation, ^{
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(r);
    });
    return noErr;
}
OSStatus HIThemeDrawBackground(const CGRect *r, const StateInfo *info, CGContextRef cg, UInt32 orientation) { return panel(r, info, cg, orientation); }
OSStatus HIThemeDrawHeader(const CGRect *r, const StateInfo *info, CGContextRef cg, UInt32 orientation) { return panel(r, info, cg, orientation); }
OSStatus HIThemeDrawPlacard(const CGRect *r, const StateInfo *info, CGContextRef cg, UInt32 orientation) { return panel(r, info, cg, orientation); }

/* ---- tracks: progress bars, sliders and scroll bars ---- */

enum { Horizontal = 1 << 0, RightToLeft = 1 << 1, ShowThumb = 1 << 2, HideTrack = 1 << 6 }; /* attributes */
/* Track kinds: scroll bars 0, 1, 9; sliders 2, 6, 10; progress bars 3, 7,
 * 11; indeterminate bars 4, 8, 12. */
static BOOL is_scroller(const TrackInfo *t) { return t->kind == 0 || t->kind == 1 || t->kind == 9; }
static BOOL is_slider(const TrackInfo *t) { return t->kind == 2 || t->kind == 6 || t->kind == 10; }
static CGFloat track_length(const TrackInfo *t) { return t->attributes & Horizontal ? t->bounds.size.width : t->bounds.size.height; }
static CGFloat track_thickness(const TrackInfo *t) { return t->attributes & Horizontal ? t->bounds.size.height : t->bounds.size.width; }
static double track_part(const TrackInfo *t) {
    double range = (double)t->max - t->min, part = range > 0 ? MIN(1, MAX(0, (t->value - t->min) / range)) : 0;
    return t->attributes & RightToLeft ? 1 - part : part;
}
/* The piece of a track from `at` on, width wide and centred across it. */
static CGRect track_piece(const TrackInfo *t, BOOL down, CGFloat at, CGFloat size, CGFloat width) {
    CGRect r = t->bounds;
    CGFloat side = (track_thickness(t) - width) / 2;
    if (t->attributes & Horizontal) return CGRectMake(r.origin.x + at, r.origin.y + side, size, width);
    /* vertical tracks start at the bottom, scroll bars at the top */
    if (down != is_scroller(t)) at = track_length(t) - at - size;
    return CGRectMake(r.origin.x + side, r.origin.y + at, width, size);
}
static CGRect track_thumb(const TrackInfo *t, BOOL down) {
    CGFloat length = track_length(t), thick = track_thickness(t);
    if (is_slider(t)) {
        CGFloat knob = MIN(thick, 16);
        return track_piece(t, down, (length - knob) * track_part(t), knob, knob);
    }
    double range = (double)t->max - t->min;
    if (!is_scroller(t) || range <= 0) return CGRectNull;
    double shown = t->part.viewsize > 0 ? t->part.viewsize / (range + t->part.viewsize) : 0.2;
    CGFloat size = MIN(length, MAX(20, length * shown));
    return track_piece(t, down, (length - size) * track_part(t), size, MAX(4, thick - 6));
}

OSStatus HIThemeGetTrackBounds(const TrackInfo *info, CGRect *out) {
    if (!info || !out) return kParamErr;
    *out = info->bounds;
    return noErr;
}
OSStatus HIThemeDrawTrack(const TrackInfo *info, const CGRect *ghost, CGContextRef cg, UInt32 orientation) {
    if (!info) return kParamErr;
    BOOL down = orientation == 0, off = info->enableState == 1, scroller = is_scroller(info), slider = is_slider(info);
    BOOL endless = info->kind == 4 || info->kind == 8 || info->kind == 12;
    double part = track_part(info);
    draw(cg, orientation, ^{
        CGFloat length = track_length(info), thick = track_thickness(info), bar = scroller ? thick : MIN(thick, slider ? 4 : 6);
        CGRect thumb = info->attributes & ShowThumb ? track_thumb(info, down) : CGRectNull;
        NSColor *groove = [NSColor.labelColor colorWithAlphaComponent:0.12], *accent = off ? NSColor.disabledControlTextColor : NSColor.controlAccentColor;
        void (^fill)(CGRect, NSColor *, CGFloat) = ^(CGRect at, NSColor *c, CGFloat radius) {
            [c setFill];
            [[NSBezierPath bezierPathWithRoundedRect:at xRadius:radius yRadius:radius] fill];
        };
        if (!(info->attributes & HideTrack)) fill(track_piece(info, down, 0, length, bar), groove, scroller ? 0 : bar / 2);
        if (scroller) {
            if (!CGRectIsNull(thumb)) fill(thumb, [NSColor.labelColor colorWithAlphaComponent:0.4], MAX(4, thick - 6) / 2);
        } else if (slider) {
            CGFloat knob = MIN(thick, 16);
            fill(track_piece(info, down, 0, (length - knob) * part + knob / 2, bar), accent, bar / 2);
            if (!CGRectIsNull(thumb)) rounded(thumb, knob / 2, NSColor.whiteColor, NSColor.separatorColor);
        } else if (endless) {
            double phase = (info->part.phase % 32) / 32.0;
            CGFloat size = length * 0.3, at = (length + size) * phase - size;
            CGFloat start = MAX(0, at), end = MIN(length, at + size);
            if (end > start) fill(track_piece(info, down, start, end - start, bar), accent, bar / 2);
        } else if (part > 0) {
            fill(track_piece(info, down, 0, length * part, bar), accent, bar / 2);
        }
    });
    return noErr;
}
OSStatus HIThemeDrawTrackTickMarks(const TrackInfo *info, unsigned long count, CGContextRef cg, UInt32 orientation) {
    if (!info) return kParamErr;
    draw(cg, orientation, ^{
        CGFloat knob = MIN(track_thickness(info), 16), length = track_length(info) - knob;
        [NSColor.tertiaryLabelColor setFill];
        for (unsigned long i = 0; i < count; i++) {
            CGRect mark = track_piece(info, orientation == 0, knob / 2 + (count > 1 ? length * i / (count - 1) : length / 2) - 0.5, 1, 6);
            /* along the side the thumb does not cover */
            if (info->attributes & Horizontal) mark.origin.y = orientation == 0 ? CGRectGetMaxY(info->bounds) - 6 : info->bounds.origin.y;
            else mark.origin.x = CGRectGetMaxX(info->bounds) - 6;
            NSRectFill(mark);
        }
    });
    return noErr;
}

/* The parts of a track. Those that ask where they are count from the top
 * left, and macOS 10.7 and later has no arrows at the ends of scroll bars. */
enum { PageUpPart = 22, PageDownPart = 23, IndicatorPart = 129 };
typedef const struct shape *HIShapeRef;
extern HIShapeRef HIShapeCreateWithRect(const CGRect *);

OSStatus HIThemeGetTrackDragRect(const TrackInfo *info, CGRect *out) { return HIThemeGetTrackBounds(info, out); }
OSStatus HIThemeGetTrackPartBounds(const TrackInfo *info, SInt16 part, CGRect *out) {
    if (!info || !out) return kParamErr;
    CGRect thumb = track_thumb(info, YES), r = info->bounds;
    *out = CGRectZero;
    if (CGRectIsNull(thumb)) return part == IndicatorPart ? kParamErr : noErr;
    if (part == IndicatorPart) *out = thumb;
    else if (part == PageUpPart || part == PageDownPart) {
        /* page up is the side of the lower values */
        BOOL across = info->attributes & Horizontal, first = (part == PageUpPart) == (is_scroller(info) || across);
        if (across && info->attributes & RightToLeft) first = !first;
        CGRect before, after;
        CGRectDivide(r, &before, &after, across ? CGRectGetMinX(thumb) - r.origin.x : CGRectGetMinY(thumb) - r.origin.y, across ? CGRectMinXEdge : CGRectMinYEdge);
        if (first) *out = before;
        else CGRectDivide(after, &before, out, across ? thumb.size.width : thumb.size.height, across ? CGRectMinXEdge : CGRectMinYEdge);
    }
    return noErr;
}
Boolean HIThemeHitTestTrack(const TrackInfo *info, const CGPoint *point, SInt16 *out) {
    static const SInt16 parts[] = {IndicatorPart, PageUpPart, PageDownPart};
    if (out) *out = 0;
    if (!info || !point || !CGRectContainsPoint(info->bounds, *point)) return false;
    for (int i = 0; i < 3; i++) {
        CGRect r;
        if (HIThemeGetTrackPartBounds(info, parts[i], &r) || !CGRectContainsPoint(r, *point)) continue;
        if (out) *out = parts[i];
        return true;
    }
    return false;
}
Boolean HIThemeHitTestScrollBarArrows(const CGRect *bounds, const void *info, Boolean across, const CGPoint *point, CGRect *track, SInt16 *out) {
    if (track && bounds) *track = *bounds;
    if (out) *out = 0;
    return false;
}
OSStatus HIThemeGetTrackThumbShape(const TrackInfo *info, HIShapeRef *out) {
    if (!info || !out) return kParamErr;
    CGRect thumb = track_thumb(info, YES);
    if (CGRectIsNull(thumb)) return kParamErr;
    *out = HIShapeCreateWithRect(&thumb);
    return noErr;
}
OSStatus HIThemeGetButtonShape(const CGRect *bounds, const ButtonInfo *info, HIShapeRef *out) {
    if (!bounds || !info || !out) return kParamErr;
    *out = HIShapeCreateWithRect(bounds);
    return noErr;
}

/* ---- tabs, menus and windows ---- */

OSStatus HIThemeDrawTab(const CGRect *bounds, const TabInfo *info, CGContextRef cg, UInt32 orientation, CGRect *label) {
    if (!bounds || !info) return kParamErr;
    CGRect r = *bounds;
    if (label) *label = CGRectInset(r, 8, 2);
    BOOL front = info->style == 3 || info->style == 4 || info->style == 6, off = info->style == 5 || info->style == 6;
    draw(cg, orientation, ^{
        NSColor *fill = front ? off ? NSColor.disabledControlTextColor : NSColor.controlAccentColor : NSColor.controlColor;
        if (info->style == 1) fill = [NSColor.labelColor colorWithAlphaComponent:0.2];
        rounded(CGRectInset(r, 0.5, 0.5), 4, fill, NSColor.separatorColor);
    });
    return noErr;
}
OSStatus HIThemeDrawTabPane(const CGRect *bounds, const void *info, CGContextRef cg, UInt32 orientation) {
    if (!bounds || !info) return kParamErr;
    CGRect r = *bounds;
    draw(cg, orientation, ^{ rounded(CGRectInset(r, 0.5, 0.5), 4, [NSColor.labelColor colorWithAlphaComponent:0.04], NSColor.separatorColor); });
    return noErr;
}
OSStatus HIThemeDrawMenuBackground(const CGRect *bounds, const void *info, CGContextRef cg, UInt32 orientation) {
    if (!bounds) return kParamErr;
    CGRect r = *bounds;
    draw(cg, orientation, ^{
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(r);
    });
    return noErr;
}
OSStatus HIThemeDrawMenuBarBackground(const CGRect *bounds, const void *info, CGContextRef cg, UInt32 orientation) {
    return HIThemeDrawMenuBackground(bounds, info, cg, orientation);
}
OSStatus HIThemeGetMenuBackgroundShape(const CGRect *bounds, const void *info, HIShapeRef *out) {
    if (!bounds || !out) return kParamErr;
    *out = HIShapeCreateWithRect(bounds);
    return noErr;
}
OSStatus HIThemeDrawMenuItem(const CGRect *menu, const CGRect *item, const MenuItemInfo *info, CGContextRef cg, UInt32 orientation, CGRect *content) {
    if (!item || !info) return kParamErr;
    CGRect r = *item;
    if (content) *content = r;
    if (info->state == 1)
        draw(cg, orientation, ^{
            [NSColor.selectedContentBackgroundColor setFill];
            NSRectFill(r);
        });
    return noErr;
}
OSStatus HIThemeDrawMenuSeparator(const CGRect *menu, const CGRect *item, const MenuItemInfo *info, CGContextRef cg, UInt32 orientation) {
    if (!item) return kParamErr;
    CGRect r = CGRectMake(item->origin.x, floor(CGRectGetMidY(*item)), item->size.width, 1);
    draw(cg, orientation, ^{
        [NSColor.separatorColor setFill];
        NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
    });
    return noErr;
}
OSStatus GetThemeMenuSeparatorHeight(SInt16 *out) {
    if (!out) return kParamErr;
    *out = 12;
    return noErr;
}

static CGFloat title_height(const WindowInfo *info) { return info->titleHeight > 0 ? info->titleHeight : 22; }
/* The frame goes around the content: a title bar above and an edge. */
OSStatus HIThemeDrawWindowFrame(const CGRect *content, const WindowInfo *info, CGContextRef cg, UInt32 orientation, CGRect *title) {
    if (!content || !info) return kParamErr;
    CGFloat height = title_height(info);
    CGRect bar = CGRectMake(content->origin.x, orientation == 0 ? content->origin.y - height : CGRectGetMaxY(*content), content->size.width, height);
    CGRect all = CGRectUnion(*content, bar);
    if (title) *title = CGRectInset(bar, MIN(70, bar.size.width / 2), 0);
    draw(cg, orientation, ^{
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(bar);
        [NSColor.separatorColor setFill];
        NSFrameRect(all);
    });
    return noErr;
}
/* Widgets, in this order: close, zoom, minimise, tool bar, document icon. */
OSStatus HIThemeDrawTitleBarWidget(const CGRect *content, const WidgetInfo *info, CGContextRef cg, UInt32 orientation) {
    if (!content || !info) return kParamErr;
    if (info->widget > 2) return noErr;
    static const int place[] = {0, 2, 1};
    CGFloat height = info->titleHeight > 0 ? info->titleHeight : 22, side = 12;
    CGRect r = CGRectMake(content->origin.x + 8 + 20 * place[info->widget],
                          orientation == 0 ? content->origin.y - (height + side) / 2 : CGRectGetMaxY(*content) + (height - side) / 2, side, side);
    UInt16 widget = info->widget;
    BOOL lit = info->state == Active || info->state == Pressed;
    draw(cg, orientation, ^{
        NSColor *c = !lit ? NSColor.tertiaryLabelColor : widget == 0 ? NSColor.systemRedColor : widget == 1 ? NSColor.systemGreenColor : NSColor.systemYellowColor;
        rounded(CGRectInset(r, 0.5, 0.5), side / 2, c, NSColor.separatorColor);
    });
    return noErr;
}
OSStatus HIThemeGetWindowShape(const CGRect *content, const WindowInfo *info, UInt16 region, HIShapeRef *out) {
    if (!content || !info || !out) return kParamErr;
    CGRect r = *content;
    r.origin.y -= title_height(info);
    enum { TitleBar = 0, Content = 33 };
    if (region == Content) r = *content;
    else if (region == TitleBar) r.size.height = title_height(info);
    else r.size.height += title_height(info);
    *out = HIShapeCreateWithRect(&r);
    return noErr;
}
OSStatus HIThemeGetGrowBoxBounds(const CGPoint *origin, const GrowBoxInfo *info, CGRect *out) {
    if (!origin || !info || !out) return kParamErr;
    CGFloat side = info->size ? 11 : 15;
    *out = CGRectMake(origin->x, origin->y, side, side);
    return noErr;
}
OSStatus HIThemeDrawGrowBox(const CGPoint *origin, const GrowBoxInfo *info, CGContextRef cg, UInt32 orientation) {
    CGRect r;
    if (HIThemeGetGrowBoxBounds(origin, info, &r)) return kParamErr;
    draw(cg, orientation, ^{
        for (int i = 1; i <= 3; i++) {
            const double p[2][2] = {{1 - i * 0.27, 0.95}, {0.95, 1 - i * 0.27}};
            stroke_points(r, orientation == 0, NSColor.tertiaryLabelColor, 1, 2, p);
        }
    });
    return noErr;
}

/* ---- metrics and colours ---- */

OSStatus CopyThemeIdentifier(CFStringRef *out) {
    if (!out) return kParamErr;
    *out = (__bridge CFStringRef)@"com.apple.theme.appearance.aqua";
    return noErr;
}
OSStatus GetThemeMetric(UInt32 metric, SInt32 *out) {
    static const struct { UInt16 metric, value; } metrics[] = {
        {0, 15}, {1, 11}, {2, 18}, {3, 18}, {4, 1}, {5, 1}, {6, 1}, {7, 3}, {8, 2}, {9, 1}, {10, 22}, {11, 7}, {12, 11}, {13, 12}, {14, 1},
        {15, 19}, {16, 6}, {17, 22}, {18, 20}, {19, 20}, {20, 17}, {21, 16}, {22, 21}, {23, 19}, {24, 18}, {25, 12}, {26, 12}, {27, 22}, {28, 13},
        {29, 9}, {30, 20}, {31, 17}, {32, 16}, {33, 20}, {34, 17}, {35, 17}, {36, 15}, {37, 15}, {38, 15}, {39, 11}, {40, 25}, {41, 18}, {42, 18},
        {43, 15}, {44, 15}, {45, 18}, {46, 18}, {47, 15}, {48, 15}, {49, 16}, {50, 18}, {51, 14}, {52, 16}, {53, 14}, {58, 12}, {59, 4}, {60, 2},
        {61, 10}, {62, 7}, {84, 15}, {85, 11}, {86, 19}, {87, 13}, {88, 10}, {89, 10}, {92, 12}, {96, 15}, {97, 15}, {98, 15}, {99, 10}, {100, 10},
        {108, 11}, {127, 1}, {138, 1}};
    if (!out) return kParamErr;
    for (size_t i = 0; i < sizeof metrics / sizeof *metrics; i++)
        if (metrics[i].metric == metric) {
            *out = metrics[i].value;
            return noErr;
        }
    *out = 0;
    return kParamErr;
}

static NSColor *brush(SInt16 b) {
    switch (b) {
    case -1: return NSColor.blackColor;
    case -2: return NSColor.whiteColor;
    case -3: return NSColor.selectedTextBackgroundColor;
    case -4: return NSColor.unemphasizedSelectedContentBackgroundColor;
    case -5: case 14: case 55: return NSColor.selectedContentBackgroundColor;
    case 9: case 10: case 11: case 15: case 16: case 26: case 57: return NSColor.controlBackgroundColor;
    case 56: return NSColor.alternatingContentBackgroundColors.lastObject;
    case 12: case 17: case 18: case 27: case 28: case 58: return NSColor.separatorColor;
    case 13: return NSColor.secondaryLabelColor;
    case 19: return NSColor.keyboardFocusIndicatorColor;
    case 20: case 21: return NSColor.controlTextColor;
    case 22: return NSColor.disabledControlTextColor;
    case 24: return NSColor.selectedContentBackgroundColor;
    case 29: case 30: return NSColor.controlColor;
    case 31: return NSColor.selectedControlColor;
    case 32: case 34: case 36: case 38: case 40: case 42: case 45: case 47: return [NSColor.blackColor colorWithAlphaComponent:0.33];
    case 33: case 35: case 37: case 39: case 41: case 43: case 44: case 46: return [NSColor.whiteColor colorWithAlphaComponent:0.6];
    }
    return b >= 1 && b <= 54 ? NSColor.windowBackgroundColor : nil;
}
OSStatus HIThemeBrushCreateCGColor(SInt16 which, CGColorRef *out) {
    if (!out) return kParamErr;
    NSColor *c = brush(which);
    *out = c ? CGColorRetain(c.CGColor) : NULL;
    return c ? noErr : -30560; /* themeInvalidBrushErr */
}
OSStatus HIThemeSetFill(SInt16 which, void *info, CGContextRef cg, UInt32 orientation) {
    NSColor *c = brush(which);
    if (!c || !cg) return c ? kParamErr : -30560;
    CGContextSetFillColorWithColor(cg, c.CGColor);
    return noErr;
}
OSStatus HIThemeSetStroke(SInt16 which, void *info, CGContextRef cg, UInt32 orientation) {
    NSColor *c = brush(which);
    if (!c || !cg) return c ? kParamErr : -30560;
    CGContextSetStrokeColorWithColor(cg, c.CGColor);
    return noErr;
}

/* ---- text ---- */

static NSDictionary *text_look(const TextInfo *info) {
    NSFont *font = info->version >= 1 && info->font ? (__bridge NSFont *)info->font : nil;
    BOOL bold = info->fontID == 2 || info->fontID == 4 || info->fontID == 107;
    BOOL small = info->fontID == 1 || info->fontID == 2;
    if (!font) font = bold ? [NSFont boldSystemFontOfSize:small ? 11 : 13] : [NSFont systemFontOfSize:small ? 11 : 13];
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = info->horizontal == 1 ? NSTextAlignmentCenter : info->horizontal == 2 ? NSTextAlignmentRight : NSTextAlignmentLeft;
    if (info->truncation)
        style.lineBreakMode = info->truncation == 1 ? NSLineBreakByTruncatingMiddle : info->truncation == 2 ? NSLineBreakByTruncatingTail
                                                                                                         : NSLineBreakByTruncatingHead;
    return @{NSFontAttributeName : font, NSParagraphStyleAttributeName : style,
             NSForegroundColorAttributeName : disabled(info->state) ? NSColor.disabledControlTextColor : NSColor.controlTextColor};
}
static NSSize text_size(CFTypeRef string, CGFloat width, NSDictionary *look) {
    NSString *s = (__bridge NSString *)string;
    if (width <= 0) return [s sizeWithAttributes:look];
    return [[[NSAttributedString alloc] initWithString:s attributes:look] boundingRectWithSize:NSMakeSize(width, 1e7)
                                                                                       options:NSStringDrawingUsesLineFragmentOrigin
                                                                                       context:nil].size;
}
OSStatus HIThemeGetTextDimensions(CFTypeRef string, CGFloat width, TextInfo *info, CGFloat *w, CGFloat *h, CGFloat *baseline) {
    if (!string || !info) return kParamErr;
    NSDictionary *look = text_look(info);
    NSSize size = text_size(string, width, look);
    if (w) *w = ceil(size.width);
    if (h) *h = ceil(size.height);
    if (baseline) *baseline = [look[NSFontAttributeName] descender];
    return noErr;
}
OSStatus HIThemeDrawTextBox(CFTypeRef string, const CGRect *bounds, TextInfo *info, CGContextRef cg, UInt32 orientation) {
    if (!string || !bounds || !info) return kParamErr;
    CGRect r = *bounds;
    NSDictionary *look = text_look(info);
    CGFloat height = MIN(r.size.height, ceil(text_size(string, info->truncation ? 0 : r.size.width, look).height));
    CGFloat above = info->vertical == 1 ? (r.size.height - height) / 2 : info->vertical == 2 ? r.size.height - height : 0;
    r.origin.y += orientation == 0 ? above : r.size.height - height - above;
    r.size.height = height;
    draw(cg, orientation, ^{ [(__bridge NSString *)string drawInRect:r withAttributes:look]; });
    return noErr;
}

/* ---- CFUserNotification alerts ---- */

/* Blocks until a button is pressed. Response flags: 0 default, 1 alternate, 2 other. */
SInt32 CFUserNotificationDisplayAlert(CFTimeInterval timeout, CFOptionFlags flags, CFURLRef icon, CFURLRef sound, CFURLRef strings,
                                      CFStringRef header, CFStringRef message, CFStringRef button, CFStringRef alternate, CFStringRef other,
                                      CFOptionFlags *response) {
    __block CFOptionFlags answer = 3; /* cancelled: nobody answered */
    NSString *title = (__bridge NSString *)header, *text = (__bridge NSString *)message;
    NSArray *names = @[ (__bridge NSString *)button ?: @"OK", (__bridge NSString *)alternate ?: @"", (__bridge NSString *)other ?: @"" ];
    void (^ask)(void) = ^{
        [NSApplication sharedApplication];
        NSAlert *alert = [NSAlert new];
        alert.messageText = title ?: @"";
        alert.informativeText = text ?: @"";
        alert.alertStyle = (flags & 3) == 0 ? NSAlertStyleCritical : (flags & 3) == 2 ? NSAlertStyleInformational : NSAlertStyleWarning;
        int choice[3], shown = 0;
        for (int i = 0; i < 3; i++)
            if ([names[i] length]) {
                [alert addButtonWithTitle:names[i]];
                choice[shown++] = i;
            }
        /* Time is up once the alert is the one being run: a dialog opened over it is left alone until it closes. */
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
        NSTimer *expiry = timeout > 0 ? [NSTimer timerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *t) {
            if (deadline.timeIntervalSinceNow <= 0 && NSApp.modalWindow == alert.window) [NSApp abortModal];
        }] : nil;
        if (expiry) [[NSRunLoop mainRunLoop] addTimer:expiry forMode:NSRunLoopCommonModes];
        NSInteger picked = [alert runModal] - NSAlertFirstButtonReturn;
        [expiry invalidate];
        [alert.window orderOut:nil];
        if (picked >= 0 && picked < shown) answer = (CFOptionFlags)choice[picked];
    };
    if ([NSThread isMainThread]) ask();
    else dispatch_sync(dispatch_get_main_queue(), ask);
    if (response) *response = answer;
    return 0;
}

/* ---- the mouse ---- */

UInt32 GetCurrentEventButtonState(void) { return (UInt32)NSEvent.pressedMouseButtons; }
