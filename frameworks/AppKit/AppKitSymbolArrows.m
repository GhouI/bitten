/* System symbols that point: chevrons and arrows. */
#import "AppKitSymbols.h"

/* Direction: angle of travel in the y-down square (0 = right). */
static int direction(const struct sym *s, CGFloat *angle) {
    int up = has(s, "up"), down = has(s, "down");
    int left = has(s, "left") || has(s, "backward"), right = has(s, "right") || has(s, "forward");
    if (up && right) *angle = -M_PI / 4;
    else if (up && left) *angle = -3 * M_PI / 4;
    else if (down && right) *angle = M_PI / 4;
    else if (down && left) *angle = 3 * M_PI / 4;
    else if (up) *angle = -M_PI / 2;
    else if (down) *angle = M_PI / 2;
    else if (left) *angle = M_PI;
    else if (right) *angle = 0;
    else return 0;
    return 1;
}
/* A segment through the centre along `a`, with an arrowhead at its end. */
static void arrow(struct pen *p, CGFloat a, CGFloat len) {
    CGFloat dx = cos(a), dy = sin(a);
    CGFloat x0 = 0.5 - dx * len / 2, y0 = 0.5 - dy * len / 2, x1 = 0.5 + dx * len / 2, y1 = 0.5 + dy * len / 2;
    seg(p, x0, y0, x1, y1);
    CGFloat h = len * 0.4;
    mv(p, x1 - h * cos(a - M_PI / 4), y1 - h * sin(a - M_PI / 4));
    ln(p, x1, y1);
    ln(p, x1 - h * cos(a + M_PI / 4), y1 - h * sin(a + M_PI / 4));
}
/* A circular arrow: most of a circle, with a head at its end. */
static void circular(struct pen *p, bool clockwise, CGFloat r) {
    CGFloat a0 = clockwise ? -M_PI / 2 + 0.5 : -M_PI / 2 - 0.5, a1 = clockwise ? a0 + 5.2 : a0 - 5.2;
    arc(p, 0.5, 0.5, r, a0, a1, !clockwise);
    CGFloat ex = 0.5 + r * cos(a1), ey = 0.5 + r * sin(a1);
    CGFloat t = a1 + (clockwise ? M_PI / 2 : -M_PI / 2); /* direction of travel */
    CGFloat h = r * 0.55;
    mv(p, ex - h * cos(t - M_PI / 4), ey - h * sin(t - M_PI / 4));
    ln(p, ex, ey);
    ln(p, ex - h * cos(t + M_PI / 4), ey - h * sin(t + M_PI / 4));
}

/* arrow.up.left.and.arrow.down.right and its kin: two diagonal arrows,
 * pointing out to the corners when the name starts "up" (expand) and in
 * towards the middle otherwise (arrow.down.right.and.arrow.up.left,
 * contract). Returns 0 unless both halves name a diagonal. */
static int diagonal_pair(struct pen *p, const struct sym *s) {
    int split = -1;
    for (int i = 0; i < s->n; i++)
        if (!strcmp(s->tok[i], "and")) split = i;
    if (split < 2) return 0;
    struct sym half[2];
    memset(half, 0, sizeof half);
    for (int i = 1; i < split && half[0].n < MAXTOK; i++) half[0].tok[half[0].n++] = s->tok[i];
    for (int i = split + 1; i < s->n && half[1].n < MAXTOK; i++)
        if (strcmp(s->tok[i], "arrow")) half[1].tok[half[1].n++] = s->tok[i];
    CGFloat a[2];
    for (int k = 0; k < 2; k++) {
        int vertical = has(&half[k], "up") || has(&half[k], "down");
        int sideways = has(&half[k], "left") || has(&half[k], "right");
        if (!vertical || !sideways || !direction(&half[k], &a[k])) return 0;
    }
    bool out = has(&half[0], "up");
    for (int k = 0; k < 2; k++) {
        CGFloat dx = cos(a[k]), dy = sin(a[k]);
        /* the arrow sits in the quadrant it points to (out) or the opposite one (in) */
        CGFloat near = 0.1, far = 0.42, sx = out ? 1 : -1;
        CGFloat x0 = 0.5 + sx * dx * (out ? near : far), y0 = 0.5 + sx * dy * (out ? near : far);
        CGFloat x1 = 0.5 + sx * dx * (out ? far : near), y1 = 0.5 + sx * dy * (out ? far : near);
        seg(p, x0, y0, x1, y1);
        CGFloat h = 0.17;
        mv(p, x1 - h * cos(a[k] - M_PI / 4), y1 - h * sin(a[k] - M_PI / 4));
        ln(p, x1, y1);
        ln(p, x1 - h * cos(a[k] + M_PI / 4), y1 - h * sin(a[k] + M_PI / 4));
    }
    return 1;
}

int bn_symbol_directions(struct pen *p, const struct sym *s) {
    CGFloat a;
    const char *b = s->n ? s->tok[0] : "";
    if (!strcmp(b, "chevron")) {
        if (has(s, "up") && has(s, "down")) {
            chevron(p, -M_PI / 2, 0.5, 0.3, 0.5);
            chevron(p, M_PI / 2, 0.5, 0.7, 0.5);
        } else if (has(s, "forwardslash")) {
            chevron(p, M_PI, 0.22, 0.5, 0.5);
            chevron(p, 0, 0.78, 0.5, 0.5);
            seg(p, 0.58, 0.25, 0.42, 0.75);
        } else {
            if (!direction(s, &a)) a = 0;
            chevron(p, a, 0.5, 0.5, 0.75);
        }
        return 1;
    }
    if (!strcmp(b, "arrowshape") && s->n == 2 + has(s, "fill") && direction(s, &a)) {
        /* a block arrow: a shaft and a broad head, outlined or filled */
        const CGFloat pts[7][2] = {{0.12, 0.4}, {0.52, 0.4}, {0.52, 0.2}, {0.9, 0.5}, {0.52, 0.8}, {0.52, 0.6}, {0.12, 0.6}};
        CGMutablePathRef t = has(s, "fill") ? p->fill : p->stroke;
        for (int k = 0; k < 7; k++) {
            CGFloat x = pts[k][0] - 0.5, y = pts[k][1] - 0.5;
            CGFloat rx = 0.5 + x * cos(a) - y * sin(a), ry = 0.5 + x * sin(a) + y * cos(a);
            if (k) CGPathAddLineToPoint(t, &p->m, rx, ry);
            else CGPathMoveToPoint(t, &p->m, rx, ry);
        }
        CGPathCloseSubpath(t);
        return 1;
    }
    if (!strcmp(b, "arrow") || !strcmp(b, "arrowshape")) {
        if (has(s, "2") || has(s, "circlepath")) {
            /* two arrows round a circle (arrow.triangle.2.circlepath,
             * arrow.trianglehead.2.clockwise) */
            arc(p, 0.5, 0.5, 0.3, M_PI + 0.3, 2 * M_PI - 0.3, false);
            arc(p, 0.5, 0.5, 0.3, 0.3, M_PI - 0.3, false);
            chevron(p, M_PI / 2 + 0.2, 0.5 + 0.3 * cos(-0.3), 0.5 + 0.3 * sin(-0.3), 0.3);
            chevron(p, -M_PI / 2 + 0.2, 0.5 + 0.3 * cos(M_PI - 0.3), 0.5 + 0.3 * sin(M_PI - 0.3), 0.3);
        } else if (has(s, "clockwise") || has(s, "counterclockwise")) {
            circular(p, has(s, "clockwise"), 0.3);
        } else if (has(s, "uturn")) {
            /* Out along the top, round the far side, back along the bottom. */
            bool back = has(s, "backward") || has(s, "left");
            CGFloat d = back ? 1 : -1; /* the turn's side: right when heading back */
            mv(p, 0.5 - d * 0.28, 0.35);
            ln(p, 0.5 + d * 0.1, 0.35);
            CGPathAddArc(p->stroke, &p->m, 0.5 + d * 0.1, 0.52, 0.17, -M_PI / 2, M_PI / 2, !back);
            ln(p, 0.5 - d * 0.1, 0.69);
            chevron(p, back ? M_PI : 0, 0.5 - d * 0.28, 0.35, 0.3);
        } else if (has(s, "and") && diagonal_pair(p, s)) {
            /* drawn by diagonal_pair */
        } else if (has(s, "and") && has(s, "text") && (has(s, "up") || has(s, "down"))) {
            /* arrow.up.and.down.text.horizontal: the arrow beside lines */
            seg(p, 0.22, 0.14, 0.22, 0.86);
            chevron(p, -M_PI / 2, 0.22, 0.2, 0.3);
            chevron(p, M_PI / 2, 0.22, 0.8, 0.3);
            for (int i = 0; i < 3; i++) seg(p, 0.46, 0.3 + 0.2 * i, 0.9, 0.3 + 0.2 * i);
        } else if (has(s, "and")) {
            /* arrow.up.and.down, arrow.left.and.right and the like: both ways. */
            if (has(s, "up") || has(s, "down")) {
                arrow(p, -M_PI / 2, 0.75);
                chevron(p, M_PI / 2, 0.5, 0.82, 0.32);
            }
            if (has(s, "left") || has(s, "right")) {
                arrow(p, 0, 0.75);
                chevron(p, M_PI, 0.18, 0.5, 0.32);
            }
        } else if (has(s, "branch")) {
            /* a stem with an arrow up, and a branch curving off to the
             * upper right with its own arrow */
            seg(p, 0.34, 0.9, 0.34, 0.14);
            chevron(p, -M_PI / 2, 0.34, 0.2, 0.32);
            mv(p, 0.34, 0.66);
            CGPathAddQuadCurveToPoint(p->stroke, &p->m, 0.34, 0.42, 0.74, 0.3);
            chevron(p, -0.3, 0.72, 0.31, 0.3);
        } else {
            if (!direction(s, &a)) a = 0;
            arrow(p, a, 0.7);
            if (has(s, "line")) {
                CGFloat x = 0.5 + cos(a) * 0.4, y = 0.5 + sin(a) * 0.4;
                seg(p, x - sin(a) * 0.3, y + cos(a) * 0.3, x + sin(a) * 0.3, y - cos(a) * 0.3);
            }
        }
        return 1;
    }
    return 0;
}
