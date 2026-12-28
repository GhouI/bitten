/* The glyphs of system symbols, by the first part of their name (see
 * AppKitSymbols.m), a function per family. Each returns 0 for a name it does
 * not know. */
#import "AppKitSymbols.h"
#include <stdio.h>
#include <stdlib.h>

/* Signs and files. */
static int signs(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    if (!strcmp(b, "xmark")) {
        seg(p, 0.25, 0.25, 0.75, 0.75);
        seg(p, 0.75, 0.25, 0.25, 0.75);
        return 1;
    }
    if (!strcmp(b, "plus")) {
        seg(p, 0.5, 0.18, 0.5, 0.82);
        seg(p, 0.18, 0.5, 0.82, 0.5);
        return 1;
    }
    if (!strcmp(b, "minus")) {
        seg(p, 0.18, 0.5, 0.82, 0.5);
        return 1;
    }
    if (!strcmp(b, "checkmark")) {
        mv(p, 0.2, 0.52);
        ln(p, 0.42, 0.74);
        ln(p, 0.8, 0.28);
        return 1;
    }
    if (!strcmp(b, "nosign")) {
        ring(p, 0.5, 0.5, 0.36);
        seg(p, 0.25, 0.25, 0.75, 0.75);
        return 1;
    }
    if (!strcmp(b, "ellipsis")) {
        for (int i = 0; i < 3; i++) dot(p, 0.2 + 0.3 * i, 0.5, 0.075);
        return 1;
    }
    if (!strcmp(b, "magnifyingglass")) {
        ring(p, 0.43, 0.43, 0.25);
        seg(p, 0.61, 0.61, 0.82, 0.82);
        return 1;
    }
    if (!strcmp(b, "gear") || !strcmp(b, "gearshape")) {
        ring(p, 0.5, 0.5, 0.26);
        ring(p, 0.5, 0.5, 0.1);
        for (int i = 0; i < 8; i++) {
            CGFloat t = i * M_PI / 4;
            seg(p, 0.5 + 0.26 * cos(t), 0.5 + 0.26 * sin(t), 0.5 + 0.38 * cos(t), 0.5 + 0.38 * sin(t));
        }
        return 1;
    }
    if (!strcmp(b, "trash")) {
        seg(p, 0.2, 0.25, 0.8, 0.25);
        seg(p, 0.4, 0.25, 0.42, 0.15);
        seg(p, 0.6, 0.25, 0.58, 0.15);
        seg(p, 0.42, 0.15, 0.58, 0.15);
        mv(p, 0.27, 0.25);
        ln(p, 0.32, 0.85);
        ln(p, 0.68, 0.85);
        ln(p, 0.73, 0.25);
        return 1;
    }
    if ((!strcmp(b, "doc") || !strcmp(b, "document")) && has(s, "clipboard")) {
        /* doc.on.clipboard: a clipboard, its clip, the page's lines */
        box(p, 0.2, 0.16, 0.6, 0.74, 0.07);
        box(p, 0.36, 0.08, 0.28, 0.14, 0.04);
        for (int i = 0; i < 3; i++) seg(p, 0.32, 0.4 + 0.14 * i, 0.68, 0.4 + 0.14 * i);
        return 1;
    }
    if (!strcmp(b, "doc") || !strcmp(b, "document")) {
        mv(p, 0.25, 0.12);
        ln(p, 0.58, 0.12);
        ln(p, 0.75, 0.3);
        ln(p, 0.75, 0.88);
        ln(p, 0.25, 0.88);
        CGPathCloseSubpath(p->stroke);
        if (has(s, "text") || has(s, "plaintext"))
            for (int i = 0; i < 3; i++) seg(p, 0.35, 0.45 + 0.13 * i, 0.65, 0.45 + 0.13 * i);
        if (has(s, "on")) box(p, 0.15, 0.22, 0.5, 0.7, 0.05);
        return 1;
    }
    if (!strcmp(b, "folder")) {
        mv(p, 0.12, 0.28);
        ln(p, 0.4, 0.28);
        ln(p, 0.47, 0.36);
        ln(p, 0.88, 0.36);
        ln(p, 0.88, 0.8);
        ln(p, 0.12, 0.8);
        CGPathCloseSubpath(p->stroke);
        return 1;
    }
    return 0;
}

/* Windows, layouts and editing tools. */
static int layouts(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    if (!strcmp(b, "terminal") || !strcmp(b, "apple") && has(s, "terminal")) {
        box(p, 0.1, 0.18, 0.8, 0.64, 0.1);
        chevron(p, 0, 0.3, 0.45, 0.25);
        seg(p, 0.45, 0.62, 0.65, 0.62);
        return 1;
    }
    if (!strcmp(b, "pip")) {
        /* a screen with a small one in its corner, and an arrow to or from it */
        bool leaves = has(s, "exit");
        box(p, 0.06, 0.18, 0.88, 0.64, 0.1);
        CGPathAddRoundedRect(p->fill, &p->m, CGRectMake(0.54, 0.52, 0.32, 0.22), 0.04, 0.04);
        if (has(s, "enter") || leaves) {
            CGFloat tip = leaves ? 0.2 : 0.44, end = leaves ? 0.44 : 0.2, head = leaves ? 0.14 : -0.14;
            seg(p, end, end + 0.1, tip, tip + 0.1);
            mv(p, tip + head, tip + 0.1);
            ln(p, tip, tip + 0.1);
            ln(p, tip, tip + 0.1 + head);
        }
        return 1;
    }
    if (!strcmp(b, "puzzlepiece")) {
        /* a piece with a knob on top and one on the right, and a hole in
         * each of the other sides */
        CGMutablePathRef t = has(s, "fill") ? p->fill : p->stroke;
        const CGFloat l = 0.12, r = 0.76, top = 0.28, bottom = 0.9, k = 0.1, mx = (l + r) / 2, my = (top + bottom) / 2;
        CGPathMoveToPoint(t, &p->m, l, top);
        CGPathAddArc(t, &p->m, mx, top - 0.05, k, M_PI * 0.83, M_PI * 0.17, false);
        CGPathAddLineToPoint(t, &p->m, r, top);
        CGPathAddArc(t, &p->m, r + 0.05, my, k, -M_PI * 0.67, M_PI * 0.67, false);
        CGPathAddLineToPoint(t, &p->m, r, bottom);
        CGPathAddArc(t, &p->m, mx, bottom - 0.05, k, M_PI * 0.17, M_PI * 0.83, true);
        CGPathAddLineToPoint(t, &p->m, l, bottom);
        CGPathAddArc(t, &p->m, l + 0.05, my, k, M_PI * 0.67, -M_PI * 0.67, true);
        CGPathCloseSubpath(t);
        return 1;
    }
    if (!strcmp(b, "aspectratio")) {
        /* a frame with the corners of a smaller one inside */
        box(p, 0.06, 0.18, 0.88, 0.64, 0.1);
        mv(p, 0.22, 0.5), ln(p, 0.22, 0.34), ln(p, 0.38, 0.34);
        mv(p, 0.78, 0.5), ln(p, 0.78, 0.66), ln(p, 0.62, 0.66);
        return 1;
    }
    if (!strcmp(b, "crop") && s->n == 1) {
        mv(p, 0.26, 0.06), ln(p, 0.26, 0.74), ln(p, 0.94, 0.74);
        mv(p, 0.06, 0.26), ln(p, 0.74, 0.26), ln(p, 0.74, 0.94);
        return 1;
    }
    if (!strcmp(b, "rotate")) {
        /* a square with an arrow round its corner */
        bool right = has(s, "right");
        box(p, right ? 0.1 : 0.34, 0.42, 0.56, 0.5, 0.08);
        CGFloat x = right ? 0.86 : 0.14;
        mv(p, 0.5, 0.18);
        CGPathAddQuadCurveToPoint(p->stroke, &p->m, x, 0.16, x, 0.42);
        mv(p, x - 0.12, 0.3), ln(p, x, 0.43), ln(p, x + 0.12, 0.3);
        return 1;
    }
    if (!strcmp(b, "paintbrush")) {
        /* a handle from the top right, bristles at the bottom left */
        seg(p, 0.9, 0.1, 0.48, 0.56);
        CGMutablePathRef t = has(s, "fill") ? p->fill : p->stroke;
        CGPathMoveToPoint(t, &p->m, 0.5, 0.62);
        CGPathAddQuadCurveToPoint(t, &p->m, 0.36, 0.46, 0.26, 0.62);
        CGPathAddQuadCurveToPoint(t, &p->m, 0.24, 0.8, 0.08, 0.86);
        CGPathAddQuadCurveToPoint(t, &p->m, 0.46, 0.96, 0.5, 0.62);
        CGPathCloseSubpath(t);
        return 1;
    }
    if (!strcmp(b, "captions")) {
        /* a speech bubble with two lines of text */
        mv(p, 0.3, 0.76);
        ln(p, 0.3, 0.94), ln(p, 0.48, 0.76);
        box(p, 0.06, 0.14, 0.88, 0.62, 0.14);
        seg(p, 0.22, 0.42, 0.5, 0.42), seg(p, 0.6, 0.42, 0.78, 0.42);
        seg(p, 0.22, 0.58, 0.36, 0.58), seg(p, 0.46, 0.58, 0.78, 0.58);
        return 1;
    }
    if (!strcmp(b, "computermouse") || !strcmp(b, "magicmouse")) {
        box(p, 0.24, 0.08, 0.52, 0.84, 0.26);
        if (b[0] == 'c') seg(p, 0.5, 0.22, 0.5, 0.38);
        return 1;
    }
    if (!strcmp(b, "circlebadge")) {
        if (has(s, "fill")) dot(p, 0.5, 0.5, 0.24);
        else ring(p, 0.5, 0.5, 0.24);
        return 1;
    }
    if (!strcmp(b, "sidebar")) {
        box(p, 0.1, 0.2, 0.8, 0.6, 0.08);
        CGFloat x = has(s, "right") || has(s, "trailing") ? 0.65 : 0.35;
        seg(p, x, 0.2, x, 0.8);
        return 1;
    }
    if (!strcmp(b, "rectangle") && has(s, "grid")) {
        /* grid.CxR: C columns of R small rounded boxes */
        int cols = 2, rows = 2;
        for (int i = 0; i < s->n; i++) {
            int cc, rr;
            char tail;
            if (sscanf(s->tok[i], "%dx%d%c", &cc, &rr, &tail) == 2 && cc >= 1 && rr >= 1 && cc <= 4 && rr <= 4)
                cols = cc, rows = rr;
        }
        const CGFloat gap = 0.12, w = (0.8 - gap * (cols - 1)) / cols, h = (0.8 - gap * (rows - 1)) / rows;
        for (int c = 0; c < cols; c++)
            for (int r = 0; r < rows; r++) box(p, 0.1 + c * (w + gap), 0.1 + r * (h + gap), w, h, 0.06);
        return 1;
    }
    if (!strcmp(b, "rectangle") && has(s, "stack")) {
        /* a card with the edges of two more behind it */
        box(p, 0.1, 0.36, 0.8, 0.5, 0.08);
        seg(p, 0.2, 0.25, 0.8, 0.25);
        seg(p, 0.3, 0.14, 0.7, 0.14);
        return 1;
    }
    if (!strcmp(b, "rectangle") || !strcmp(b, "macwindow") || !strcmp(b, "uiwindow") || !strcmp(b, "menubar")) {
        box(p, 0.1, 0.22, 0.8, 0.56, 0.08);
        if (has(s, "split")) {
            /* split.CxR: C columns, R rows (2x1 side by side, 1x2 stacked) */
            int cols = 2, rows = 1;
            for (int i = 0; i < s->n; i++) {
                int cc, rr;
                char tail;
                if (sscanf(s->tok[i], "%dx%d%c", &cc, &rr, &tail) == 2 && cc >= 1 && rr >= 1 && cc <= 4 && rr <= 4)
                    cols = cc, rows = rr;
            }
            for (int k = 1; k < cols; k++) seg(p, 0.1 + 0.8 * k / cols, 0.22, 0.1 + 0.8 * k / cols, 0.78);
            for (int k = 1; k < rows; k++) seg(p, 0.1, 0.22 + 0.56 * k / rows, 0.9, 0.22 + 0.56 * k / rows);
        }
        if (!strcmp(b, "macwindow") || !strcmp(b, "menubar")) seg(p, 0.1, 0.36, 0.9, 0.36);
        if (has(s, "stack") || has(s, "on")) box(p, 0.18, 0.12, 0.8, 0.56, 0.08);
        /* rectangle.inset.filled: a filled rectangle inset in the outline */
        if (has(s, "inset")) CGPathAddRoundedRect(p->fill, &p->m, CGRectMake(0.2, 0.32, 0.6, 0.36), 0.04, 0.04);
        return 1;
    }
    if (!strcmp(b, "square") && has(s, "stack") && has(s, "3d")) {
        /* square.stack.3d.up: three layers seen from above, stacked */
        /* the front layer whole, the two behind it showing their tops */
        for (int k = 0; k < 3; k++) {
            CGFloat cy = 0.66 - 0.15 * k;
            mv(p, 0.12, cy);
            ln(p, 0.5, cy - 0.17);
            ln(p, 0.88, cy);
            if (k == 0) {
                ln(p, 0.5, cy + 0.17);
                CGPathCloseSubpath(p->stroke);
            }
        }
        return 1;
    }
    if (!strcmp(b, "square") && (has(s, "and") && has(s, "arrow"))) {
        /* square.and.arrow.up (share) and .down (save) */
        mv(p, 0.35, 0.4);
        ln(p, 0.25, 0.4);
        ln(p, 0.25, 0.88);
        ln(p, 0.75, 0.88);
        ln(p, 0.75, 0.4);
        ln(p, 0.65, 0.4);
        bool upw = has(s, "up");
        seg(p, 0.5, 0.1, 0.5, 0.62);
        chevron(p, upw ? -M_PI / 2 : M_PI / 2, 0.5, upw ? 0.18 : 0.55, 0.32);
        return 1;
    }
    return 0;
}

/* Marks, lists and playback. */
static int marks(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    if (!strcmp(b, "exclamationmark")) {
        if (has(s, "triangle")) {
            tri(p, 0.5, 0.12, 0.9, 0.85, 0.1, 0.85, false);
            seg(p, 0.5, 0.38, 0.5, 0.6);
            dot(p, 0.5, 0.72, 0.045);
        } else {
            seg(p, 0.5, 0.2, 0.5, 0.6);
            dot(p, 0.5, 0.78, 0.06);
        }
        return 1;
    }
    if (!strcmp(b, "questionmark")) {
        arc(p, 0.5, 0.36, 0.17, M_PI, M_PI * 2.35, false);
        ln(p, 0.5, 0.6);
        dot(p, 0.5, 0.8, 0.06);
        return 1;
    }
    if (!strcmp(b, "info")) {
        dot(p, 0.5, 0.25, 0.06);
        seg(p, 0.5, 0.42, 0.5, 0.8);
        return 1;
    }
    if (!strcmp(b, "line") && has(s, "horizontal")) {
        int k = has(s, "3") ? 3 : 2;
        for (int i = 0; i < k; i++) seg(p, 0.2, 0.3 + 0.4 * i / (k - 1), 0.8, 0.3 + 0.4 * i / (k - 1));
        return 1;
    }
    if (!strcmp(b, "list")) {
        for (int i = 0; i < 3; i++) {
            dot(p, 0.2, 0.3 + 0.2 * i, 0.05);
            seg(p, 0.35, 0.3 + 0.2 * i, 0.82, 0.3 + 0.2 * i);
        }
        return 1;
    }
    if (!strcmp(b, "play")) {
        tri(p, 0.3, 0.2, 0.8, 0.5, 0.3, 0.8, has(s, "fill"));
        return 1;
    }
    if (!strcmp(b, "pause")) {
        seg(p, 0.38, 0.22, 0.38, 0.78);
        seg(p, 0.62, 0.22, 0.62, 0.78);
        return 1;
    }
    if (!strcmp(b, "stop")) {
        box(p, 0.25, 0.25, 0.5, 0.5, 0.05);
        return 1;
    }
    if (!strcmp(b, "record")) {
        dot(p, 0.5, 0.5, 0.17);
        return 1;
    }
    if (!strcmp(b, "key")) {
        /* a bow, a shaft and two teeth */
        ring(p, 0.3, 0.5, 0.15);
        seg(p, 0.45, 0.5, 0.88, 0.5);
        seg(p, 0.72, 0.5, 0.72, 0.64);
        seg(p, 0.84, 0.5, 0.84, 0.6);
        return 1;
    }
    return 0;
}

/* Everyday things. */
static int things(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    if (!strcmp(b, "bolt")) {
        /* bolt.horizontal lies on its side */
        const CGFloat pts[6][2] = {{0.58, 0.1}, {0.28, 0.55}, {0.5, 0.55}, {0.42, 0.9}, {0.72, 0.45}, {0.5, 0.45}};
        bool side = has(s, "horizontal");
        for (int k = 0; k < 6; k++) {
            CGFloat x = side ? pts[k][1] : pts[k][0], y = side ? 1 - pts[k][0] : pts[k][1];
            if (k) ln(p, x, y);
            else mv(p, x, y);
        }
        CGPathCloseSubpath(p->stroke);
        return 1;
    }
    if (!strcmp(b, "clock")) {
        ring(p, 0.5, 0.5, 0.36);
        mv(p, 0.5, 0.28);
        ln(p, 0.5, 0.5);
        ln(p, 0.66, 0.6);
        return 1;
    }
    if (!strcmp(b, "globe") || !strcmp(b, "network")) {
        ring(p, 0.5, 0.5, 0.36);
        CGPathAddEllipseInRect(p->stroke, &p->m, CGRectMake(0.34, 0.14, 0.32, 0.72));
        seg(p, 0.14, 0.5, 0.86, 0.5);
        return 1;
    }
    if (!strcmp(b, "lock")) {
        box(p, 0.25, 0.45, 0.5, 0.4, 0.06);
        mv(p, 0.35, 0.45);
        ln(p, 0.35, 0.32);
        CGPathAddArc(p->stroke, &p->m, 0.5, 0.32, 0.15, M_PI, 2 * M_PI, false);
        if (!has(s, "open")) ln(p, 0.65, 0.45);
        return 1;
    }
    if (!strcmp(b, "link")) {
        box(p, 0.12, 0.38, 0.42, 0.24, 0.12);
        box(p, 0.46, 0.38, 0.42, 0.24, 0.12);
        return 1;
    }
    if (!strcmp(b, "bell")) {
        mv(p, 0.2, 0.72);
        ln(p, 0.8, 0.72);
        mv(p, 0.27, 0.72);
        CGPathAddCurveToPoint(p->stroke, &p->m, 0.3, 0.2, 0.7, 0.2, 0.73, 0.72);
        dot(p, 0.5, 0.82, 0.06);
        return 1;
    }
    if (!strcmp(b, "person")) {
        ring(p, 0.5, 0.33, 0.15);
        arc(p, 0.5, 0.85, 0.3, M_PI, 2 * M_PI, false);
        return 1;
    }
    if (!strcmp(b, "house")) {
        mv(p, 0.15, 0.5);
        ln(p, 0.5, 0.18);
        ln(p, 0.85, 0.5);
        mv(p, 0.25, 0.42);
        ln(p, 0.25, 0.85);
        ln(p, 0.75, 0.85);
        ln(p, 0.75, 0.42);
        return 1;
    }
    if (!strcmp(b, "pencil") || !strcmp(b, "square") && has(s, "pencil")) {
        mv(p, 0.25, 0.75);
        ln(p, 0.3, 0.58);
        ln(p, 0.66, 0.22);
        ln(p, 0.78, 0.34);
        ln(p, 0.42, 0.7);
        CGPathCloseSubpath(p->stroke);
        return 1;
    }
    if (!strcmp(b, "star")) {
        mv(p, 0.5, 0.12);
        for (int i = 1; i <= 10; i++) {
            CGFloat t = -M_PI / 2 + i * M_PI / 5, r = i % 2 ? 0.17 : 0.38;
            ln(p, 0.5 + r * cos(t), 0.53 + r * sin(t));
        }
        return 1;
    }
    return 0;
}

/* Writing. */
static int writing(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    if (!strcmp(b, "power")) {
        arc(p, 0.5, 0.52, 0.3, -M_PI / 2 + 0.6, 3 * M_PI / 2 - 0.6, false);
        seg(p, 0.5, 0.12, 0.5, 0.48);
        return 1;
    }
    if (!strcmp(b, "textformat") && has(s, "size")) {
        /* a small A beside a large one */
        mv(p, 0.06, 0.82); ln(p, 0.2, 0.46); ln(p, 0.34, 0.82);
        seg(p, 0.11, 0.69, 0.29, 0.69);
        mv(p, 0.4, 0.82); ln(p, 0.66, 0.16); ln(p, 0.92, 0.82);
        seg(p, 0.49, 0.6, 0.83, 0.6);
        return 1;
    }
    if (!strcmp(b, "text") && (has(s, "alignleft") || has(s, "aligncenter") || has(s, "alignright") || has(s, "justify"))) {
        /* lines of alternating length, aligned as named */
        for (int i = 0; i < 4; i++) {
            CGFloat len = has(s, "justify") || i % 2 == 0 ? 0.76 : 0.5, y = 0.22 + 0.19 * i;
            CGFloat x0 = has(s, "alignright") ? 0.88 - len : has(s, "aligncenter") ? 0.5 - len / 2 : 0.12;
            seg(p, x0, y, x0 + len, y);
        }
        return 1;
    }
    if (!strcmp(b, "text") && has(s, "insert")) {
        /* lines of text and a caret after them */
        seg(p, 0.1, 0.32, 0.62, 0.32);
        seg(p, 0.1, 0.5, 0.62, 0.5);
        seg(p, 0.1, 0.68, 0.4, 0.68);
        seg(p, 0.78, 0.2, 0.78, 0.8);
        seg(p, 0.7, 0.2, 0.86, 0.2);
        seg(p, 0.7, 0.8, 0.86, 0.8);
        return 1;
    }
    if (!strcmp(b, "character") || !strcmp(b, "textformat") || !strcmp(b, "text")) {
        seg(p, 0.5, 0.2, 0.5, 0.8);
        seg(p, 0.38, 0.2, 0.62, 0.2);
        seg(p, 0.38, 0.8, 0.62, 0.8);
        return 1;
    }
    if (!strcmp(b, "command")) {
        /* the place-of-interest sign: a square with a loop at each corner */
        const CGFloat lo = 0.38, hi = 0.62, r = 0.11;
        seg(p, lo, lo - r, lo, hi + r);
        seg(p, hi, lo - r, hi, hi + r);
        seg(p, lo - r, lo, hi + r, lo);
        seg(p, lo - r, hi, hi + r, hi);
        ring(p, lo - r, lo - r, r);
        ring(p, hi + r, lo - r, r);
        ring(p, lo - r, hi + r, r);
        ring(p, hi + r, hi + r, r);
        return 1;
    }
    return 0;
}

/* Instruments and packages. */
static int instruments(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    if (!strcmp(b, "sun")) {
        /* a disc and its rays (eight for sun.max, short ones for sun.min) */
        bool small = has(s, "min");
        ring(p, 0.5, 0.5, small ? 0.13 : 0.16);
        CGFloat r0 = small ? 0.24 : 0.27, r1 = small ? 0.3 : 0.42;
        for (int k = 0; k < 8; k++) {
            CGFloat t = k * M_PI / 4;
            seg(p, 0.5 + r0 * cos(t), 0.5 + r0 * sin(t), 0.5 + r1 * cos(t), 0.5 + r1 * sin(t));
        }
        return 1;
    }
    if (!strcmp(b, "pin")) {
        /* a drawing pin: its head, a collar and the point */
        seg(p, 0.34, 0.12, 0.66, 0.12);
        seg(p, 0.4, 0.12, 0.36, 0.44);
        seg(p, 0.6, 0.12, 0.64, 0.44);
        mv(p, 0.24, 0.58);
        CGPathAddQuadCurveToPoint(p->stroke, &p->m, 0.5, 0.34, 0.76, 0.58);
        CGPathCloseSubpath(p->stroke);
        seg(p, 0.5, 0.58, 0.5, 0.9);
        return 1;
    }
    if (!strncmp(b, "antenna", 7)) {
        /* a transmitter with two waves on each side */
        dot(p, 0.5, 0.42, 0.07);
        seg(p, 0.5, 0.42, 0.5, 0.88);
        for (int k = 0; k < 2; k++) {
            CGFloat r = 0.2 + 0.17 * k;
            arc(p, 0.5, 0.42, r, -M_PI / 4, M_PI / 4, false);
            arc(p, 0.5, 0.42, r, M_PI * 0.75, M_PI * 1.25, false);
        }
        return 1;
    }
    if (!strcmp(b, "gauge") || !strcmp(b, "speedometer")) {
        /* a dial: most of a circle, tick dots and a needle */
        arc(p, 0.5, 0.56, 0.38, M_PI * 0.8, M_PI * 2.2, false);
        for (int k = 0; k < 5; k++) {
            CGFloat t = M_PI * (0.9 + 0.3 * k);
            dot(p, 0.5 + 0.27 * cos(t), 0.56 + 0.27 * sin(t), 0.025);
        }
        CGFloat t = M_PI * 1.25; /* a third of the way round */
        for (int i = 0; i < s->n; i++)
            if (strstr(s->tok[i], "percent")) t = M_PI * (0.8 + 1.4 * atoi(s->tok[i]) / 100.0);
        seg(p, 0.5, 0.56, 0.5 + 0.24 * cos(t), 0.56 + 0.24 * sin(t));
        dot(p, 0.5, 0.56, 0.05);
        return 1;
    }
    if (!strcmp(b, "hand") && has(s, "raised")) {
        /* an open palm: four fingers, a thumb and the heel of the hand */
        for (int k = 0; k < 4; k++) {
            CGFloat x = 0.3 + 0.12 * k, top = k == 0 || k == 3 ? 0.22 : 0.12;
            mv(p, x, 0.55);
            ln(p, x, top);
        }
        mv(p, 0.3, 0.55);
        CGPathAddQuadCurveToPoint(p->stroke, &p->m, 0.3, 0.9, 0.55, 0.9);
        CGPathAddQuadCurveToPoint(p->stroke, &p->m, 0.72, 0.9, 0.84, 0.66);
        ln(p, 0.92, 0.48);
        mv(p, 0.66, 0.55);
        ln(p, 0.66, 0.4);
        return 1;
    }
    if (!strcmp(b, "shippingbox") || !strcmp(b, "cube")) {
        /* a box seen from above a corner */
        CGMutablePathRef t = has(s, "fill") ? p->fill : p->stroke;
        CGPathMoveToPoint(t, &p->m, 0.5, 0.1);
        CGPathAddLineToPoint(t, &p->m, 0.88, 0.28);
        CGPathAddLineToPoint(t, &p->m, 0.88, 0.72);
        CGPathAddLineToPoint(t, &p->m, 0.5, 0.9);
        CGPathAddLineToPoint(t, &p->m, 0.12, 0.72);
        CGPathAddLineToPoint(t, &p->m, 0.12, 0.28);
        CGPathCloseSubpath(t);
        if (!has(s, "fill")) {
            mv(p, 0.12, 0.28);
            ln(p, 0.5, 0.46);
            ln(p, 0.88, 0.28);
            seg(p, 0.5, 0.46, 0.5, 0.9);
        }
        return 1;
    }
    if (!strcmp(b, "waveform")) {
        /* a trace with a spike (waveform.path.ecg) or bars of differing height */
        if (has(s, "ecg") || has(s, "path")) {
            mv(p, 0.06, 0.55);
            ln(p, 0.3, 0.55);
            ln(p, 0.38, 0.4);
            ln(p, 0.48, 0.82);
            ln(p, 0.58, 0.18);
            ln(p, 0.66, 0.55);
            ln(p, 0.94, 0.55);
        } else {
            const CGFloat h[7] = {0.16, 0.34, 0.24, 0.5, 0.3, 0.4, 0.16};
            for (int k = 0; k < 7; k++) seg(p, 0.14 + 0.12 * k, 0.5 - h[k] / 2 * 1.4, 0.14 + 0.12 * k, 0.5 + h[k] / 2 * 1.4);
        }
        return 1;
    }
    if (!strcmp(b, "point") && has(s, "connected")) {
        /* three points joined in a triangle (dotted: in dashes) */
        const CGFloat pt[3][2] = {{0.22, 0.25}, {0.8, 0.4}, {0.32, 0.8}};
        bool dotted = has(s, "dotted");
        for (int k = 0; k < 3; k++) {
            const CGFloat *a = pt[k], *c = pt[(k + 1) % 3];
            int pieces = dotted ? 4 : 1;
            for (int d = 0; d < pieces; d++) {
                CGFloat t0 = 0.2 + 0.6 * d / pieces, t1 = 0.2 + 0.6 * (d + (dotted ? 0.5 : 1)) / pieces;
                seg(p, a[0] + (c[0] - a[0]) * t0, a[1] + (c[1] - a[1]) * t0, a[0] + (c[0] - a[0]) * t1, a[1] + (c[1] - a[1]) * t1);
            }
        }
        for (int k = 0; k < 3; k++) ring(p, pt[k][0], pt[k][1], 0.08);
        return 1;
    }
    return 0;
}

/* Screens, sound and pictures. */
static int media(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    if (!strcmp(b, "desktopcomputer") || !strcmp(b, "display") || !strcmp(b, "laptopcomputer")) {
        bool laptop = !strcmp(b, "laptopcomputer"), both = has(s, "macbook");
        if (laptop) {
            box(p, 0.2, 0.25, 0.6, 0.4, 0.04);
            seg(p, 0.08, 0.72, 0.92, 0.72);
        } else {
            CGFloat w = both ? 0.62 : 0.8;
            box(p, 0.1, 0.16, w, 0.48, 0.05);
            seg(p, 0.1 + w / 2, 0.64, 0.1 + w / 2, 0.76);
            seg(p, 0.1 + w / 2 - 0.12, 0.78, 0.1 + w / 2 + 0.12, 0.78);
            if (both) {
                /* the laptop in front, at the lower right */
                CGPathAddRect(p->fill, &p->m, CGRectMake(0.52, 0.5, 0.36, 0.28));
                box(p, 0.55, 0.53, 0.3, 0.22, 0.02);
                seg(p, 0.46, 0.84, 0.94, 0.84);
            }
        }
        return 1;
    }
    if (!strcmp(b, "speaker")) {
        /* a box and its cone, then wave.N sound arcs */
        bool fill = has(s, "fill");
        CGMutablePathRef body = fill ? p->fill : p->stroke;
        CGPathMoveToPoint(body, &p->m, 0.1, 0.38);
        CGPathAddLineToPoint(body, &p->m, 0.26, 0.38);
        CGPathAddLineToPoint(body, &p->m, 0.48, 0.18);
        CGPathAddLineToPoint(body, &p->m, 0.48, 0.82);
        CGPathAddLineToPoint(body, &p->m, 0.26, 0.62);
        CGPathAddLineToPoint(body, &p->m, 0.1, 0.62);
        CGPathCloseSubpath(body);
        int waves = 0;
        for (int i = 0; i + 1 < s->n; i++)
            if (!strcmp(s->tok[i], "wave")) waves = atoi(s->tok[i + 1]);
        for (int k = 0; k < waves && k < 3; k++) arc(p, 0.44, 0.5, 0.16 + 0.13 * k, -0.75, 0.75, false);
        return 1;
    }
    if (!strcmp(b, "film")) {
        box(p, 0.08, 0.18, 0.84, 0.64, 0.06);
        seg(p, 0.26, 0.18, 0.26, 0.82);
        seg(p, 0.74, 0.18, 0.74, 0.82);
        seg(p, 0.26, 0.5, 0.74, 0.5);
        for (int k = 1; k < 4; k++) {
            seg(p, 0.08, 0.18 + 0.16 * k, 0.26, 0.18 + 0.16 * k);
            seg(p, 0.74, 0.18 + 0.16 * k, 0.92, 0.18 + 0.16 * k);
        }
        return 1;
    }
    if (!strcmp(b, "photo") || !strcmp(b, "photo.stack") || !strcmp(b, "photo.badge.plus")) {
        BOOL stack = !strcmp(b, "photo.stack");
        CGFloat top = stack ? 0.34 : 0.2;
        if (stack) {
            seg(p, 0.22, 0.1, 0.78, 0.1);
            seg(p, 0.15, 0.22, 0.85, 0.22);
        }
        box(p, 0.08, top, 0.84, 0.84 - top, 0.08);
        dot(p, 0.3, top + 0.16, 0.06);
        mv(p, 0.12, 0.76);
        ln(p, 0.36, 0.56);
        ln(p, 0.5, 0.68);
        ln(p, 0.66, 0.48);
        ln(p, 0.88, 0.7);
        if (!strcmp(b, "photo.badge.plus")) {
            seg(p, 0.82, 0.02, 0.82, 0.3);
            seg(p, 0.68, 0.16, 0.96, 0.16);
        }
        return 1;
    }
    if (!strcmp(b, "text.viewfinder")) {
        for (int k = 0; k < 4; k++) {
            CGFloat x = k & 1 ? 0.9 : 0.1, y = k & 2 ? 0.9 : 0.1, dx = k & 1 ? -0.18 : 0.18, dy = k & 2 ? -0.18 : 0.18;
            mv(p, x + dx, y);
            ln(p, x, y);
            ln(p, x, y + dy);
        }
        seg(p, 0.28, 0.36, 0.72, 0.36);
        seg(p, 0.28, 0.5, 0.72, 0.5);
        seg(p, 0.28, 0.64, 0.56, 0.64);
        return 1;
    }
    if (!strcmp(b, "slider")) {
        const CGFloat at[3] = {0.66, 0.34, 0.58};
        for (int k = 0; k < 3; k++) {
            CGFloat y = 0.22 + 0.28 * k;
            seg(p, 0.1, y, at[k] - 0.08, y);
            seg(p, at[k] + 0.08, y, 0.9, y);
            ring(p, at[k], y, 0.08);
        }
        return 1;
    }
    if (!strcmp(b, "eye")) {
        mv(p, 0.06, 0.5);
        CGPathAddQuadCurveToPoint(p->stroke, &p->m, 0.5, 0.1, 0.94, 0.5);
        CGPathAddQuadCurveToPoint(p->stroke, &p->m, 0.5, 0.9, 0.06, 0.5);
        CGPathCloseSubpath(p->stroke);
        ring(p, 0.5, 0.5, 0.15);
        dot(p, 0.5, 0.5, 0.06);
        return 1;
    }
    if (!strcmp(b, "lineweight")) {
        /* three rules, thin to thick */
        CGPathAddRect(p->fill, &p->m, CGRectMake(0.14, 0.22, 0.72, 0.05));
        CGPathAddRect(p->fill, &p->m, CGRectMake(0.14, 0.44, 0.72, 0.09));
        CGPathAddRect(p->fill, &p->m, CGRectMake(0.14, 0.68, 0.72, 0.14));
        return 1;
    }
    if (!strcmp(b, "keyboard")) {
        box(p, 0.1, 0.28, 0.8, 0.44, 0.06);
        for (int i = 0; i < 4; i++) dot(p, 0.25 + 0.17 * i, 0.42, 0.035);
        seg(p, 0.3, 0.58, 0.7, 0.58);
        return 1;
    }
    if (!strcmp(b, "circle") && has(s, "lefthalf")) {
        ring(p, 0.5, 0.5, 0.36);
        CGPathAddArc(p->fill, &p->m, 0.5, 0.5, 0.36, M_PI / 2, 3 * M_PI / 2, false);
        CGPathCloseSubpath(p->fill);
        return 1;
    }
    return 0;
}

/* Computers and their parts. */
static int hardware(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    bool filled = has(s, "fill");
    if (!strcmp(b, "cpu")) {
        /* Processor die with pins on all four sides */
        box(p, 0.24, 0.24, 0.52, 0.52, 0.08);
        if (filled) CGPathAddRoundedRect(p->fill, &p->m, CGRectMake(0.36, 0.36, 0.28, 0.28), 0.04, 0.04);
        else box(p, 0.36, 0.36, 0.28, 0.28, 0.04);
        for (int i = 0; i < 3; i++) {
            CGFloat t = 0.34 + i * 0.16;
            seg(p, t, 0.10, t, 0.24);
            seg(p, t, 0.76, t, 0.90);
            seg(p, 0.10, t, 0.24, t);
            seg(p, 0.76, t, 0.90, t);
        }
        return 1;
    }
    if (!strcmp(b, "memorychip")) {
        /* RAM chip with horizontal pins on left and right */
        box(p, 0.24, 0.16, 0.52, 0.68, 0.08);
        if (filled) CGPathAddRoundedRect(p->fill, &p->m, CGRectMake(0.35, 0.28, 0.30, 0.44), 0.04, 0.04);
        for (int i = 0; i < 4; i++) {
            CGFloat y = 0.26 + i * 0.16;
            seg(p, 0.10, y, 0.24, y);
            seg(p, 0.76, y, 0.90, y);
        }
        return 1;
    }
    if (!strcmp(b, "tv") || !strcmp(b, "display")) {
        /* Monitor screen with stand */
        if (filled) CGPathAddRoundedRect(p->fill, &p->m, CGRectMake(0.10, 0.16, 0.80, 0.54), 0.08, 0.08);
        else box(p, 0.10, 0.16, 0.80, 0.54, 0.08);
        seg(p, 0.50, 0.70, 0.50, 0.84);
        seg(p, 0.30, 0.84, 0.70, 0.84);
        return 1;
    }
    if (!strcmp(b, "opticaldiscdrive") || !strcmp(b, "internaldrive") || !strcmp(b, "externaldrive")) {
        /* Drive enclosure with slot / activity LED */
        box(p, 0.10, 0.24, 0.80, 0.52, 0.10);
        seg(p, 0.10, 0.56, 0.90, 0.56);
        dot(p, 0.76, 0.66, 0.045);
        seg(p, 0.22, 0.66, 0.56, 0.66);
        return 1;
    }
    if (!strcmp(b, "fanblades") || !strcmp(b, "fan")) {
        /* 4-blade cooling fan */
        dot(p, 0.50, 0.50, 0.10);
        for (int k = 0; k < 4; k++) {
            CGFloat a = k * M_PI / 2 + 0.35;
            CGFloat cx = 0.50 + 0.23 * cos(a), cy = 0.50 + 0.23 * sin(a);
            if (filled) CGPathAddEllipseInRect(p->fill, &p->m, CGRectMake(cx - 0.14, cy - 0.14, 0.28, 0.28));
            else ring(p, cx, cy, 0.14);
        }
        return 1;
    }
    if (!strcmp(b, "server")) {
        /* Stacked 3U server rack */
        for (int i = 0; i < 3; i++) {
            CGFloat y = 0.12 + i * 0.28;
            box(p, 0.12, y, 0.76, 0.20, 0.05);
            dot(p, 0.24, y + 0.10, 0.035);
            seg(p, 0.36, y + 0.10, 0.78, y + 0.10);
        }
        return 1;
    }
    return 0;
}

/* Hearts, charts and bare shapes. */
static int shapes(struct pen *p, const struct sym *s) {
    const char *b = s->n ? s->tok[0] : "";
    bool filled = has(s, "fill");
    if (!strcmp(b, "chart") && has(s, "bar")) {
        /* Three ascending bar chart columns */
        CGMutablePathRef t = filled ? p->fill : p->stroke;
        CGPathAddRoundedRect(t, &p->m, CGRectMake(0.14, 0.54, 0.18, 0.32), 0.03, 0.03);
        CGPathAddRoundedRect(t, &p->m, CGRectMake(0.41, 0.34, 0.18, 0.52), 0.03, 0.03);
        CGPathAddRoundedRect(t, &p->m, CGRectMake(0.68, 0.16, 0.18, 0.70), 0.03, 0.03);
        return 1;
    }
    if (!strcmp(b, "heart")) {
        CGMutablePathRef t = filled ? p->fill : p->stroke;
        CGPathMoveToPoint(t, &p->m, 0.50, 0.84);
        CGPathAddCurveToPoint(t, &p->m, 0.18, 0.62, 0.10, 0.42, 0.14, 0.28);
        CGPathAddCurveToPoint(t, &p->m, 0.18, 0.14, 0.38, 0.14, 0.50, 0.30);
        CGPathAddCurveToPoint(t, &p->m, 0.62, 0.14, 0.82, 0.14, 0.86, 0.28);
        CGPathAddCurveToPoint(t, &p->m, 0.90, 0.42, 0.82, 0.62, 0.50, 0.84);
        CGPathCloseSubpath(t);
        return 1;
    }
    if (!strcmp(b, "ladybug")) {
        /* Ladybug body, head, center wing line, and legs */
        ring(p, 0.50, 0.56, 0.26);
        dot(p, 0.50, 0.26, 0.10);
        seg(p, 0.50, 0.32, 0.50, 0.82);
        dot(p, 0.38, 0.50, 0.04);
        dot(p, 0.62, 0.50, 0.04);
        dot(p, 0.40, 0.66, 0.04);
        dot(p, 0.60, 0.66, 0.04);
        seg(p, 0.14, 0.44, 0.26, 0.48);
        seg(p, 0.74, 0.48, 0.86, 0.44);
        seg(p, 0.12, 0.60, 0.24, 0.60);
        seg(p, 0.76, 0.60, 0.88, 0.60);
        seg(p, 0.16, 0.74, 0.28, 0.70);
        seg(p, 0.72, 0.70, 0.84, 0.74);
        return 1;
    }
    if (!strcmp(b, "thermometer")) {
        /* Thermometer bulb + stem + mercury column */
        box(p, 0.40, 0.10, 0.20, 0.56, 0.10);
        if (filled) dot(p, 0.50, 0.74, 0.18);
        else ring(p, 0.50, 0.74, 0.18);
        seg(p, 0.50, 0.34, 0.50, 0.74);
        dot(p, 0.50, 0.74, 0.09);
        return 1;
    }
    if (!strcmp(b, "circle") && has(s, "grid")) {
        /* circle.grid.3x3(.fill): 3x3 matrix of dots */
        for (int r = 0; r < 3; r++)
            for (int c = 0; c < 3; c++) {
                CGFloat cx = 0.22 + c * 0.28, cy = 0.22 + r * 0.28;
                if (filled) dot(p, cx, cy, 0.09);
                else ring(p, cx, cy, 0.085);
            }
        return 1;
    }
    if (!strcmp(b, "circle") || !strcmp(b, "square") || !strcmp(b, "app")) {
        /* The bare shape; its fill comes from draw_symbol. */
        return 2;
    }
    return 0;
}

/* The families in order: a name that fits several is drawn by the first. */
int bn_symbol_glyph(struct pen *p, const struct sym *s) {
    static int (*const families[])(struct pen *, const struct sym *) = {
        bn_symbol_directions, signs, layouts, marks, things,
        writing, instruments, media, hardware, shapes,
    };
    for (size_t i = 0; i < sizeof families / sizeof *families; i++) {
        int known = families[i](p, s);
        if (known) return known;
    }
    return 0;
}
