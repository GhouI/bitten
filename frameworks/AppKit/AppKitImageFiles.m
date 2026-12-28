/* Image files that CoreGraphics' ImageIO does not read or write for us: icon
 * files (.icns) and simple PDF drawings read, PNG written. */
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <unistd.h>
#import "AppKitImagePrivate.h"

/* One channel of an icon's older entries: a byte below 128 is followed by
 * that many and one more bytes, one from 128 by a byte that comes 125 times
 * less. Every fourth byte of `to`; NULL when `from` ends early. */
static const uint8_t *icns_channel(const uint8_t *from, const uint8_t *end, uint8_t *to, size_t count) {
    for (size_t i = 0; i < count;) {
        if (end - from < 2) return NULL;
        const uint8_t head = *from++;
        const size_t run = head < 128 ? head + 1u : head - 125u;
        if (run > count - i || (head < 128 && (size_t)(end - from) < run)) return NULL;
        for (size_t k = 0; k < run; k++, i++) to[i * 4] = head < 128 ? *from++ : *from;
        if (head >= 128) from++;
    }
    return from;
}
/* An entry of `side` x `side` pixels kept as channels: red, green and blue
 * with the alpha in a mask of its own, or all four with the alpha first. */
static NSBitmapImageRep *icns_channels_rep(const uint8_t *from, const uint8_t *end, const uint8_t *mask, NSInteger side) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:side pixelsHigh:side bitsPerSample:8
                                                                samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                                 colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:side * 4
                                                                   bitsPerPixel:32];
    uint8_t *p = rep.bitmapData;
    const size_t count = (size_t)(side * side);
    if (!p) return nil;
    if (mask)
        for (size_t i = 0; i < count; i++) p[i * 4 + 3] = mask[i];
    else if (!(from = icns_channel(from, end, p + 3, count))) return nil;
    for (int c = 0; c < 3; c++)
        if (!(from = icns_channel(from, end, p + c, count))) return nil;
    for (size_t i = 0; i < count * 4; i++)
        if (i % 4 != 3) p[i] = (uint8_t)((p[i] * p[i | 3] + 127) / 255);
    return rep;
}

/* Icon files (.icns): a big-endian "icns" header and (type, length,
 * data) entries. The PNG and JPEG 2000 entries become one representation
 * each, sized in points (types ic11..ic14 and ic10 are @2x), the largest
 * first; the older entries of plain channels do where there is no other of
 * their size. */
NSImage *bn_icns_image(NSImage *img, NSData *data) {
    const uint8_t *b = data.bytes;
    NSUInteger n = data.length;
    if (n < 8 || memcmp(b, "icns", 4) != 0) return nil;
    struct { char type[5]; CGFloat points; } kinds[] = {
        {"icp4", 16}, {"icp5", 32}, {"icp6", 64}, {"ic07", 128}, {"ic08", 256}, {"ic09", 512},
        {"ic11", 16}, {"ic12", 32}, {"ic13", 128}, {"ic14", 256}, {"ic10", 512},
    };
    struct { char type[5], mask[5]; NSInteger side; const uint8_t *from, *end, *alpha; } plain[] = {
        {"is32", "s8mk", 16}, {"il32", "l8mk", 32}, {"ih32", "h8mk", 48}, {"it32", "t8mk", 128}, {"ic04", "", 16}, {"ic05", "", 32},
    };
    NSMutableArray<NSBitmapImageRep *> *reps = [NSMutableArray array];
    CGFloat largest = 0;
    for (NSUInteger i = 8; i + 8 <= n;) {
        uint32_t len = (uint32_t)b[i + 4] << 24 | (uint32_t)b[i + 5] << 16 | (uint32_t)b[i + 6] << 8 | b[i + 7];
        if (len < 8 || i + len > n) break;
        for (size_t k = 0; k < sizeof kinds / sizeof kinds[0]; k++) {
            if (memcmp(b + i, kinds[k].type, 4) != 0) continue;
            NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:[data subdataWithRange:NSMakeRange(i + 8, len - 8)]];
            if (!rep) break;
            rep.size = NSMakeSize(kinds[k].points, kinds[k].points);
            [reps addObject:rep];
            largest = MAX(largest, kinds[k].points);
            break;
        }
        const uint8_t *from = b + i + 8, *end = b + i + len;
        for (size_t k = 0; k < sizeof plain / sizeof plain[0]; k++) {
            if (!memcmp(b + i, plain[k].mask, 4) && end - from == plain[k].side * plain[k].side) plain[k].alpha = from;
            if (memcmp(b + i, plain[k].type, 4) != 0) continue;
            if (end - from >= 4 && (!plain[k].mask[0] ? !memcmp(from, "ARGB", 4) : plain[k].side == 128)) from += 4;
            else if (!plain[k].mask[0]) continue;
            plain[k].from = from;
            plain[k].end = end;
        }
        i += len;
    }
    for (size_t k = 0; k < sizeof plain / sizeof plain[0]; k++) {
        BOOL have = !plain[k].from || (plain[k].mask[0] && !plain[k].alpha);
        for (NSBitmapImageRep *rep in reps) have |= rep.pixelsWide == plain[k].side;
        NSBitmapImageRep *rep = have ? nil : icns_channels_rep(plain[k].from, plain[k].end, plain[k].alpha, plain[k].side);
        if (!rep) continue;
        [reps addObject:rep];
        largest = MAX(largest, plain[k].side);
    }
    if (!reps.count) return nil;
    [reps sortUsingComparator:^NSComparisonResult(NSBitmapImageRep *x, NSBitmapImageRep *y) {
        return x.pixelsWide > y.pixelsWide ? NSOrderedAscending : x.pixelsWide < y.pixelsWide ? NSOrderedDescending : NSOrderedSame;
    }];
    if (!(img = [img initWithSize:NSMakeSize(largest, largest)])) return nil;
    for (NSBitmapImageRep *rep in reps) [img addRepresentation:rep];
    return img;
}

extern int uncompress(unsigned char *dest, unsigned long *destLen, const unsigned char *source, unsigned long sourceLen);

static BOOL bn_pdf_parse_box(const char *buf, size_t len, double *x0, double *y0, double *x1, double *y1) {
    const char *p = buf, *end = buf + len;
    while (p < end) {
        const char *m = memmem(p, (size_t)(end - p), "/MediaBox", 9);
        if (!m) break;
        const char *q = m + 9;
        while (q < end && (*q == ' ' || *q == '\t' || *q == '\r' || *q == '\n')) q++;
        if (q < end && *q == '[') {
            q++;
            double v[4];
            int n = 0;
            while (n < 4 && q < end) {
                while (q < end && (*q == ' ' || *q == '\t' || *q == '\r' || *q == '\n')) q++;
                char *nxt = NULL;
                v[n] = strtod(q, &nxt);
                if (nxt == q) break;
                q = nxt;
                n++;
            }
            if (n == 4 && v[2] > v[0] && v[3] > v[1]) {
                *x0 = v[0]; *y0 = v[1]; *x1 = v[2]; *y1 = v[3];
                return YES;
            }
        }
        p = m + 9;
    }
    /* Fallback: look for indirect MediaBox array "[ 0 0 W H ]" right after "/MediaBox N 0 R" */
    if (memmem(buf, len, "/MediaBox", 9)) {
        const char *q = buf;
        while (q < end) {
            const char *br = memchr(q, '[', (size_t)(end - q));
            if (!br) break;
            const char *r = br + 1;
            double v[4];
            int n = 0;
            while (n < 4 && r < end) {
                while (r < end && (*r == ' ' || *r == '\t' || *r == '\r' || *r == '\n')) r++;
                char *nxt = NULL;
                v[n] = strtod(r, &nxt);
                if (nxt == r) break;
                r = nxt;
                n++;
            }
            while (r < end && (*r == ' ' || *r == '\t' || *r == '\r' || *r == '\n')) r++;
            if (n == 4 && r < end && *r == ']' && v[0] == 0 && v[1] == 0 && v[2] > 0 && v[3] > 0 && v[2] <= 4096 && v[3] <= 4096) {
                *x0 = v[0]; *y0 = v[1]; *x1 = v[2]; *y1 = v[3];
                return YES;
            }
            q = br + 1;
        }
    }
    return NO;
}
static void bn_pdf_collect_extgstate(const char *buf, size_t len, NSMutableDictionary<NSString *, NSNumber *> *gsAlpha) {
    const char *p = buf, *end = buf + len;
    const char *eg = memmem(p, len, "/ExtGState", 10);
    if (!eg) return;
    p = eg + 10;
    while (p < end) {
        if (p + 2 <= end && p[0] == '>' && p[1] == '>') break;
        if (*p == '/') {
            const char *ns = p + 1;
            const char *ne = ns;
            while (ne < end && !isspace((unsigned char)*ne) && *ne != '<' && *ne != '>' && *ne != '/' && *ne != '[') ne++;
            const char *q = ne;
            while (q < end && isspace((unsigned char)*q)) q++;
            if (q + 2 <= end && q[0] == '<' && q[1] == '<') {
                const char *close = memmem(q + 2, (size_t)(end - (q + 2)), ">>", 2);
                if (close) {
                    const char *ca = memmem(q + 2, (size_t)(close - (q + 2)), "/ca", 3);
                    if (!ca) ca = memmem(q + 2, (size_t)(close - (q + 2)), "/CA", 3);
                    if (ca) {
                        double a = strtod(ca + 3, NULL);
                        if (a >= 0.0 && a <= 1.0 && ne > ns) {
                            NSString *k = [[NSString alloc] initWithBytes:ns length:(NSUInteger)(ne - ns) encoding:NSUTF8StringEncoding];
                            if (k) gsAlpha[k] = @(a);
                        }
                    }
                    p = close + 2;
                    continue;
                }
            }
        }
        p++;
    }
}
static void bn_pdf_exec_stream(CGContextRef ctx, const char *s, size_t len, NSDictionary<NSString *, NSNumber *> *gsAlpha) {
    double stk[32];
    int sp = 0;
    char lastName[64] = {0};
    double curX = 0, curY = 0;
    const char *p = s, *end = s + len;
    while (p < end) {
        while (p < end && (isspace((unsigned char)*p) || *p == '[' || *p == ']')) p++;
        if (p >= end) break;
        if (*p == '%') {
            while (p < end && *p != '\n' && *p != '\r') p++;
            continue;
        }
        if (*p == '<' || *p == '>' || *p == '(' || *p == ')') { p++; continue; }
        if (*p == '/') {
            p++;
            size_t n = 0;
            while (p < end && !isspace((unsigned char)*p) && *p != '/' && *p != '[' && *p != ']' && *p != '<' && *p != '>') {
                if (n + 1 < sizeof lastName) lastName[n++] = *p;
                p++;
            }
            lastName[n] = '\0';
            continue;
        }
        if ((*p >= '0' && *p <= '9') || *p == '-' || *p == '+' || *p == '.') {
            char *nxt = NULL;
            double v = strtod(p, &nxt);
            if (nxt > p) {
                if (sp < 32) stk[sp++] = v;
                p = nxt;
                continue;
            }
        }
        const char *os = p;
        while (p < end && !isspace((unsigned char)*p) && *p != '/' && *p != '[' && *p != ']' && *p != '<' && *p != '>' && *p != '%') p++;
        size_t olen = (size_t)(p - os);
        if (olen == 0) { p++; continue; }
        if (olen == 1 && os[0] == 'q') {
            CGContextSaveGState(ctx);
        } else if (olen == 1 && os[0] == 'Q') {
            CGContextRestoreGState(ctx);
        } else if (olen == 2 && memcmp(os, "cm", 2) == 0 && sp >= 6) {
            CGContextConcatCTM(ctx, CGAffineTransformMake(stk[sp-6], stk[sp-5], stk[sp-4], stk[sp-3], stk[sp-2], stk[sp-1]));
        } else if (olen == 1 && os[0] == 'm' && sp >= 2) {
            curX = stk[sp-2]; curY = stk[sp-1];
            CGContextMoveToPoint(ctx, curX, curY);
        } else if (olen == 1 && os[0] == 'l' && sp >= 2) {
            curX = stk[sp-2]; curY = stk[sp-1];
            CGContextAddLineToPoint(ctx, curX, curY);
        } else if (olen == 1 && os[0] == 'c' && sp >= 6) {
            curX = stk[sp-2]; curY = stk[sp-1];
            CGContextAddCurveToPoint(ctx, stk[sp-6], stk[sp-5], stk[sp-4], stk[sp-3], curX, curY);
        } else if (olen == 1 && os[0] == 'v' && sp >= 4) {
            double nx = stk[sp-2], ny = stk[sp-1];
            CGContextAddCurveToPoint(ctx, curX, curY, stk[sp-4], stk[sp-3], nx, ny);
            curX = nx; curY = ny;
        } else if (olen == 1 && os[0] == 'y' && sp >= 4) {
            curX = stk[sp-2]; curY = stk[sp-1];
            CGContextAddCurveToPoint(ctx, stk[sp-4], stk[sp-3], curX, curY, curX, curY);
        } else if (olen == 1 && os[0] == 'h') {
            CGContextClosePath(ctx);
        } else if (olen == 2 && memcmp(os, "re", 2) == 0 && sp >= 4) {
            CGContextAddRect(ctx, CGRectMake(stk[sp-4], stk[sp-3], stk[sp-2], stk[sp-1]));
        } else if ((olen == 1 && (os[0] == 'f' || os[0] == 'F'))) {
            CGContextFillPath(ctx);
        } else if (olen == 2 && memcmp(os, "f*", 2) == 0) {
            CGContextEOFillPath(ctx);
        } else if (olen == 1 && os[0] == 'S') {
            CGContextStrokePath(ctx);
        } else if (olen == 1 && os[0] == 's') {
            CGContextClosePath(ctx); CGContextStrokePath(ctx);
        } else if (olen == 1 && os[0] == 'B') {
            CGContextDrawPath(ctx, kCGPathFillStroke);
        } else if (olen == 2 && memcmp(os, "B*", 2) == 0) {
            CGContextDrawPath(ctx, kCGPathEOFillStroke);
        } else if (olen == 1 && os[0] == 'b') {
            CGContextClosePath(ctx); CGContextDrawPath(ctx, kCGPathFillStroke);
        } else if (olen == 2 && memcmp(os, "b*", 2) == 0) {
            CGContextClosePath(ctx); CGContextDrawPath(ctx, kCGPathEOFillStroke);
        } else if (olen == 1 && os[0] == 'n') {
            CGContextBeginPath(ctx);
        } else if (olen == 1 && os[0] == 'W') {
            CGContextClip(ctx);
        } else if (olen == 2 && memcmp(os, "W*", 2) == 0) {
            CGContextEOClip(ctx);
        } else if (olen == 1 && os[0] == 'g' && sp >= 1) {
            double g = stk[sp-1];
            CGContextSetRGBFillColor(ctx, g, g, g, 1.0);
        } else if (olen == 1 && os[0] == 'G' && sp >= 1) {
            double g = stk[sp-1];
            CGContextSetRGBStrokeColor(ctx, g, g, g, 1.0);
        } else if (olen == 2 && memcmp(os, "rg", 2) == 0 && sp >= 3) {
            CGContextSetRGBFillColor(ctx, stk[sp-3], stk[sp-2], stk[sp-1], 1.0);
        } else if (olen == 2 && memcmp(os, "RG", 2) == 0 && sp >= 3) {
            CGContextSetRGBStrokeColor(ctx, stk[sp-3], stk[sp-2], stk[sp-1], 1.0);
        } else if ((olen == 2 && memcmp(os, "sc", 2) == 0) || (olen == 3 && memcmp(os, "scn", 3) == 0)) {
            if (sp >= 3) CGContextSetRGBFillColor(ctx, stk[sp-3], stk[sp-2], stk[sp-1], 1.0);
            else if (sp >= 1) CGContextSetRGBFillColor(ctx, stk[sp-1], stk[sp-1], stk[sp-1], 1.0);
        } else if ((olen == 2 && memcmp(os, "SC", 2) == 0) || (olen == 3 && memcmp(os, "SCN", 3) == 0)) {
            if (sp >= 3) CGContextSetRGBStrokeColor(ctx, stk[sp-3], stk[sp-2], stk[sp-1], 1.0);
            else if (sp >= 1) CGContextSetRGBStrokeColor(ctx, stk[sp-1], stk[sp-1], stk[sp-1], 1.0);
        } else if (olen == 1 && os[0] == 'w' && sp >= 1) {
            CGContextSetLineWidth(ctx, stk[sp-1]);
        } else if (olen == 2 && memcmp(os, "gs", 2) == 0 && lastName[0]) {
            NSNumber *a = gsAlpha[[NSString stringWithUTF8String:lastName]];
            if (a) CGContextSetAlpha(ctx, a.doubleValue);
        }
        sp = 0;
    }
}
NSImage *bn_pdf_image(NSImage *img, NSData *data) {
    const char *bytes = data.bytes;
    size_t len = data.length;
    double x0 = 0, y0 = 0, x1 = 0, y1 = 0;
    BOOL haveBox = bn_pdf_parse_box(bytes, len, &x0, &y0, &x1, &y1);
    NSMutableDictionary<NSString *, NSNumber *> *gsAlpha = [NSMutableDictionary dictionary];
    bn_pdf_collect_extgstate(bytes, len, gsAlpha);

    NSMutableArray<NSData *> *drawStreams = [NSMutableArray array];
    const char *p = bytes, *end = bytes + len;
    while (p < end) {
        const char *st = memmem(p, (size_t)(end - p), "stream", 6);
        if (!st) break;
        const char *s0 = st + 6;
        if (s0 < end && *s0 == '\r') s0++;
        if (s0 < end && *s0 == '\n') s0++;
        else { p = st + 6; continue; }
        const char *es = memmem(s0, (size_t)(end - s0), "endstream", 9);
        if (!es) break;
        size_t slen = (size_t)(es - s0);
        while (slen > 0 && (s0[slen - 1] == '\n' || s0[slen - 1] == '\r')) slen--;

        const char *dec = s0;
        size_t dlen = slen;
        unsigned char *allocBuf = NULL;
        if (slen >= 2 && (unsigned char)s0[0] == 0x78) {
            unsigned long cap = slen * 8 + 4096;
            if (cap > 524288) cap = 524288;
            for (int tries = 0; tries < 3; tries++) {
                allocBuf = malloc(cap);
                if (!allocBuf) break;
                unsigned long outLen = cap;
                if (uncompress(allocBuf, &outLen, (const unsigned char *)s0, (unsigned long)slen) == 0) {
                    dec = (const char *)allocBuf;
                    dlen = (size_t)outLen;
                    break;
                }
                free(allocBuf);
                allocBuf = NULL;
                if (cap >= 524288) break;
                cap *= 4;
                if (cap > 524288) cap = 524288;
            }
        }
        if (!haveBox) haveBox = bn_pdf_parse_box(dec, dlen, &x0, &y0, &x1, &y1);
        bn_pdf_collect_extgstate(dec, dlen, gsAlpha);
        if (dlen > 4 && !memmem(dec, dlen < 256 ? dlen : 256, "/Type", 5) &&
            (memmem(dec, dlen, " m\n", 3) || memmem(dec, dlen, " m ", 3) ||
             memmem(dec, dlen, " re", 3) || memmem(dec, dlen, " c\n", 3))) {
            [drawStreams addObject:[NSData dataWithBytes:dec length:dlen]];
        }
        free(allocBuf);
        p = es + 9;
    }

    double mw = haveBox ? (x1 - x0) : 22.0;
    double mh = haveBox ? (y1 - y0) : 22.0;
    if (mw < 1) mw = 22.0;
    if (mh < 1) mh = 22.0;
    if (mw > 1024) mw = 1024;
    if (mh > 1024) mh = 1024;

    double scale = (mw <= 64 && mh <= 64) ? 2.0 : 1.0;
    size_t pw = (size_t)ceil(mw * scale);
    size_t ph = (size_t)ceil(mh * scale);
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, pw, ph, 8, pw * 4, rgb,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(rgb);
    if (!ctx) return [img initWithSize:NSMakeSize(mw, mh)];
    CGContextScaleCTM(ctx, scale, scale);
    CGContextTranslateCTM(ctx, -x0, -y0);
    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
    CGContextSetRGBStrokeColor(ctx, 0, 0, 0, 1);
    for (NSData *st in drawStreams)
        bn_pdf_exec_stream(ctx, st.bytes, st.length, gsAlpha);
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    if (!(img = [img initWithSize:NSMakeSize(mw, mh)])) {
        if (cg) CGImageRelease(cg);
        return nil;
    }
    if (cg) {
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cg];
        CGImageRelease(cg);
        if (rep) {
            rep.size = NSMakeSize(mw, mh);
            [img addRepresentation:rep];
        }
    }
    return img;
}

static void png_put32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = {(uint8_t)(v >> 24), (uint8_t)(v >> 16), (uint8_t)(v >> 8), (uint8_t)v};
    [d appendBytes:b length:4];
}
static uint32_t png_crc(const uint8_t *p, size_t n, uint32_t c) {
    static uint32_t table[256];
    if (!table[1]) {
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t v = i;
            for (int k = 0; k < 8; k++) v = v & 1 ? 0xedb88320u ^ (v >> 1) : v >> 1;
            table[i] = v;
        }
    }
    for (size_t i = 0; i < n; i++) c = table[(c ^ p[i]) & 0xff] ^ (c >> 8);
    return c;
}
static void png_chunk(NSMutableData *out, const char *type, NSData *body) {
    png_put32(out, (uint32_t)body.length);
    NSUInteger start = out.length;
    [out appendBytes:type length:4];
    [out appendData:body];
    uint32_t crc = png_crc((const uint8_t *)out.bytes + start, out.length - start, 0xffffffffu) ^ 0xffffffffu;
    png_put32(out, crc);
}
/* A PNG of 8-bit RGBA rows (straight alpha), its pixels stored uncompressed
 * in deflate's stored blocks. */
NSData *bn_png_encode(const uint8_t *rgba, size_t w, size_t h) {
    NSMutableData *raw = [NSMutableData dataWithCapacity:h * (w * 4 + 1)];
    for (size_t y = 0; y < h; y++) {
        uint8_t filter = 0;
        [raw appendBytes:&filter length:1];
        [raw appendBytes:rgba + y * w * 4 length:w * 4];
    }
    NSMutableData *z = [NSMutableData data];
    uint8_t head[2] = {0x78, 0x01};
    [z appendBytes:head length:2];
    const uint8_t *r = raw.bytes;
    size_t n = raw.length, at = 0;
    uint32_t s1 = 1, s2 = 0;
    for (size_t i = 0; i < n; i++) {
        s1 = (s1 + r[i]) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    do {
        size_t len = n - at > 65535 ? 65535 : n - at;
        uint8_t b[5] = {at + len == n, (uint8_t)len, (uint8_t)(len >> 8), (uint8_t)~len, (uint8_t)(~len >> 8)};
        [z appendBytes:b length:5];
        [z appendBytes:r + at length:len];
        at += len;
    } while (at < n);
    png_put32(z, s2 << 16 | s1);
    NSMutableData *out = [NSMutableData data];
    static const uint8_t sig[8] = {0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'};
    [out appendBytes:sig length:8];
    NSMutableData *ihdr = [NSMutableData data];
    png_put32(ihdr, (uint32_t)w);
    png_put32(ihdr, (uint32_t)h);
    uint8_t rest[5] = {8, 6, 0, 0, 0};
    [ihdr appendBytes:rest length:5];
    png_chunk(out, "IHDR", ihdr);
    png_chunk(out, "IDAT", z);
    png_chunk(out, "IEND", [NSData data]);
    return out;
}
