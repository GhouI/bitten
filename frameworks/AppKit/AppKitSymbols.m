/* System symbol images (NSImage(systemSymbolName:), SwiftUI's
 * Image(systemName:)), drawn from their names: Apple's symbol artwork is
 * not ours to ship, so each name is read as the parts symbol names are
 * built from (a base glyph such as arrow, chevron, xmark or gearshape, a
 * direction, an enclosing circle or square, `fill`) and drawn as simple
 * strokes in the symbol's colour. Names with no known base get a small
 * outlined square. */
#import "AppKitSymbols.h"
#include <stdlib.h>
#include <stdio.h>

static void parse(struct sym *s, const char *name) {
    strncpy(s->buf, name, sizeof s->buf - 1);
    s->buf[sizeof s->buf - 1] = 0;
    s->n = 0;
    for (char *save = NULL, *t = strtok_r(s->buf, ".", &save); t && s->n < MAXTOK; t = strtok_r(NULL, ".", &save))
        s->tok[s->n++] = t;
}

static void stroke_and_fill(CGContextRef c, struct pen *p, CGFloat width) {
    CGContextSetLineWidth(c, width);
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    CGContextAddPath(c, p->stroke);
    CGContextStrokePath(c);
    CGContextAddPath(c, p->fill);
    CGContextFillPath(c);
}

/* Glyphs that sit inside a .rectangle container rather than being one. */
static int content_base(const struct sym *s) {
    static const char *const bases[] = {"plus", "minus", "xmark", "checkmark", "exclamationmark", "questionmark",
                                        "play", "pause", "stop", "person", "info", "number", "arrow", "dollarsign",
                                        "text", "character", "a"};
    for (size_t i = 0; i < sizeof bases / sizeof *bases; i++)
        if (base_is(s, bases[i])) return 1;
    return 0;
}

/* Draws the symbol `name` into (x, y, w, h) of `c` in the given colour;
 * `flipped` says whether the context's y runs down. Exported for SwiftUI. */
static void draw_symbol_plain(CGContextRef c, const char *name, double x, double y, double w, double h, double r,
                              double g, double b, double a, int flipped) {
    if (!c || !name || w <= 0 || h <= 0) return;
    struct sym s;
    parse(&s, name);
    CGFloat side = fmin(w, h), ox = x + (w - side) / 2, oy = y + (h - side) / 2;
    CGAffineTransform unit = flipped ? CGAffineTransformMake(side, 0, 0, side, ox, oy)
                                     : CGAffineTransformMake(side, 0, 0, -side, ox, oy + side);
    bool filled = has(&s, "fill");
    int circled = !base_is(&s, "circle") && has(&s, "circle");
    int squared = !base_is(&s, "square") && !base_is(&s, "rectangle") && has(&s, "square");
    /* square.and.arrow.* and square.and.pencil draw their own square */
    bool own_square = base_is(&s, "square") && (has(&s, "arrow") || has(&s, "pencil") || (has(&s, "stack") && has(&s, "3d")));
    if (base_is(&s, "arrow") && has(&s, "and") && has(&s, "square")) squared = 0;

    CGContextSaveGState(c);
    CGContextSetRGBStrokeColor(c, r, g, b, a);
    CGContextSetRGBFillColor(c, r, g, b, a);
    CGFloat lw = fmax(1, side * 0.085);

    struct pen container = {CGPathCreateMutable(), CGPathCreateMutable(), unit};
    if (circled || (base_is(&s, "circle") && !has(&s, "grid"))) {
        CGRect e = CGRectMake(0.08, 0.08, 0.84, 0.84);
        CGPathAddEllipseInRect(filled ? container.fill : container.stroke, &unit, e);
    } else if (squared || (base_is(&s, "square") && !own_square) || base_is(&s, "app")) {
        CGPathAddRoundedRect(filled ? container.fill : container.stroke, &unit, CGRectMake(0.1, 0.1, 0.8, 0.8), 0.18,
                             0.18);
    } else if (has(&s, "capsule") && !base_is(&s, "capsule")) {
        CGPathAddRoundedRect(filled ? container.fill : container.stroke, &unit, CGRectMake(0.04, 0.24, 0.92, 0.52), 0.26,
                             0.26);
    } else if ((has(&s, "rectangle") || has(&s, "terminal")) && content_base(&s)) {
        /* plus.rectangle, minus.rectangle, xmark.rectangle... (and
         * .on.rectangle: a second one behind) */
        CGMutablePathRef t = filled ? container.fill : container.stroke;
        bool two = has(&s, "on");
        CGPathAddRoundedRect(t, &unit, CGRectMake(0.06, two ? 0.28 : 0.2, two ? 0.8 : 0.88, two ? 0.6 : 0.6), 0.12, 0.12);
        if (two) {
            CGPathMoveToPoint(container.stroke, &unit, 0.2, 0.16);
            CGPathAddLineToPoint(container.stroke, &unit, 0.94, 0.16);
            CGPathAddLineToPoint(container.stroke, &unit, 0.94, 0.7);
        }
    } else if (has(&s, "octagon") && !base_is(&s, "octagon")) {
        CGMutablePathRef t = filled ? container.fill : container.stroke;
        for (int k = 0; k < 8; k++) {
            CGFloat a = M_PI / 8 + k * M_PI / 4, x = 0.5 + 0.43 * cos(a), y = 0.5 + 0.43 * sin(a);
            if (k) CGPathAddLineToPoint(t, &unit, x, y);
            else CGPathMoveToPoint(t, &unit, x, y);
        }
        CGPathCloseSubpath(t);
    } else if (has(&s, "shield") && !base_is(&s, "shield")) {
        CGMutablePathRef t = filled ? container.fill : container.stroke;
        CGPathMoveToPoint(t, &unit, 0.5, 0.06);
        CGPathAddCurveToPoint(t, &unit, 0.66, 0.16, 0.8, 0.18, 0.88, 0.18);
        CGPathAddCurveToPoint(t, &unit, 0.88, 0.62, 0.74, 0.84, 0.5, 0.95);
        CGPathAddCurveToPoint(t, &unit, 0.26, 0.84, 0.12, 0.62, 0.12, 0.18);
        CGPathAddCurveToPoint(t, &unit, 0.2, 0.18, 0.34, 0.16, 0.5, 0.06);
        CGPathCloseSubpath(t);
    }
    bool boxed = !CGPathIsEmpty(container.stroke) || !CGPathIsEmpty(container.fill);

    /* The glyph, smaller inside a container. */
    CGAffineTransform inner = unit;
    if (boxed && !((base_is(&s, "circle") && !has(&s, "grid")) || (base_is(&s, "square") && !own_square) || base_is(&s, "app")))
        inner = CGAffineTransformConcat(CGAffineTransformMake(0.56, 0, 0, 0.56, 0.22, 0.22), unit);
    struct pen glyphpen = {CGPathCreateMutable(), CGPathCreateMutable(), inner};
    int known = bn_symbol_glyph(&glyphpen, &s);
    /* .slash: struck through, top left to bottom right */
    if (known == 1 && has(&s, "slash")) seg(&glyphpen, 0.12, 0.12, 0.88, 0.88);
    if (getenv("BITTEN_SYMBOL_DEBUG")) {
        /* each name once: whether it is drawn as itself or as a stand-in */
        static NSMutableSet *seen;
        @synchronized([NSImage class]) {
            if (!seen) seen = [NSMutableSet set];
            NSString *n = @(name);
            if (![seen containsObject:n]) {
                [seen addObject:n];
                fprintf(stderr, "bitten: symbol %s%s\n", name, known || boxed ? "" : " (unknown: stand-in)");
            }
        }
    }
    if (!known && !boxed) {
        /* Unknown: a small outlined square, quieter than a filled block. */
        CGPathAddRoundedRect(glyphpen.stroke, &unit, CGRectMake(0.22, 0.22, 0.56, 0.56), 0.1, 0.1);
    }

    if (boxed && filled) {
        /* A filled container with the glyph knocked out of it (a layer
         * no bigger than the symbol's square). */
        CGRect square = CGRectMake(ox - 1, oy - 1, side + 2, side + 2);
        CGContextClipToRect(c, square);
        CGContextBeginTransparencyLayerWithRect(c, square, NULL);
        stroke_and_fill(c, &container, lw);
        CGContextSetBlendMode(c, kCGBlendModeClear);
        stroke_and_fill(c, &glyphpen, lw * 0.9);
        CGContextEndTransparencyLayer(c);
    } else {
        if (has(&s, "dashed")) {
            /* square.dashed and the like: the outline in dashes */
            CGFloat dash[2] = {side * 0.12, side * 0.1};
            CGContextSetLineDash(c, 0, dash, 2);
        }
        stroke_and_fill(c, &container, lw);
        CGContextSetLineDash(c, 0, NULL, 0);
        stroke_and_fill(c, &glyphpen, boxed ? lw * 0.9 : lw);
    }
    CGPathRelease(container.stroke);
    CGPathRelease(container.fill);
    CGPathRelease(glyphpen.stroke);
    CGPathRelease(glyphpen.fill);
    CGContextRestoreGState(c);
}

/* "base.badge.mark" (person.badge.clock, folder.badge.questionmark,
 * macwindow.badge.plus): the base symbol with a small mark at its bottom
 * right, cut out of it with a gap, as SF Symbols draws badges. The cut is
 * made in a transparency layer, so it never shows what is behind the
 * symbol through the view under it. */
__attribute__((visibility("default"))) void bn_draw_symbol(CGContextRef c, const char *name, double x, double y,
                                                         double w, double h, double r, double g, double b, double a,
                                                         int flipped) {
    const char *badge = name ? strstr(name, ".badge.") : NULL;
    if (!c || !badge || w <= 0 || h <= 0 || badge == name) {
        draw_symbol_plain(c, name, x, y, w, h, r, g, b, a, flipped);
        return;
    }
    char base[96];
    size_t n = (size_t)(badge - name);
    if (n >= sizeof base) n = sizeof base - 1;
    memcpy(base, name, n);
    base[n] = 0;
    const char *mark = badge + strlen(".badge.");
    CGFloat side = fmin(w, h), ox = x + (w - side) / 2, oy = y + (h - side) / 2;
    /* the mark's centre and size, in the unit square (y down) */
    const CGFloat cx = 0.76, cy = 0.76, cut = 0.3, ms = 0.42;
    CGFloat dx = ox + cx * side, dy = flipped ? oy + cy * side : oy + side - cy * side;
    CGRect square = CGRectMake(ox - 1, oy - 1, side + 2, side + 2);
    CGContextSaveGState(c);
    CGContextBeginTransparencyLayerWithRect(c, square, NULL);
    draw_symbol_plain(c, base, x, y, w, h, r, g, b, a, flipped);
    CGContextSetBlendMode(c, kCGBlendModeClear);
    CGContextFillEllipseInRect(c, CGRectMake(dx - cut * side, dy - cut * side, 2 * cut * side, 2 * cut * side));
    CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
    draw_symbol_plain(c, mark, dx - ms * side / 2, dy - ms * side / 2, ms * side, ms * side, r, g, b, a, flipped);
}

