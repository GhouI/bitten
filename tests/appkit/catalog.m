// Images in a bundle's own compiled asset catalog: a hand-made Assets.car
// (a BOM store with the key format, two facets and their renditions) in a
// non-main bundle is found by -[NSBundle imageForResource:] with its pixels
// and point size, and is not found through +imageNamed:, which looks in
// the main bundle. One rendition is a stored 2x2 BGRA bitmap; the other a
// deepmap2 bitmap in two KCBC bands, whose MLEC header counts the bands
// where an unbanded one gives its length.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static uint8_t buf[4096];
static size_t used;
static uint32_t blocks[32][2], nblocks = 1; /* block 0 is the null block */

static void be32(uint8_t *p, uint32_t v) { p[0] = v >> 24; p[1] = v >> 16; p[2] = v >> 8; p[3] = v; }
static void be16(uint8_t *p, uint16_t v) { p[0] = v >> 8; p[1] = v; }
static void le32(uint8_t *p, uint32_t v) { p[0] = v; p[1] = v >> 8; p[2] = v >> 16; p[3] = v >> 24; }
static void le16(uint8_t *p, uint16_t v) { p[0] = v; p[1] = v >> 8; }

/* A block holding n bytes (returned zeroed for the caller to fill). */
static uint32_t block(size_t n, uint8_t **out) {
    blocks[nblocks][0] = (uint32_t)used;
    blocks[nblocks][1] = (uint32_t)n;
    *out = buf + used;
    used += (n + 15) & ~(size_t)15;
    return nblocks++;
}
/* A one-leaf B+ tree mapping key blocks to value blocks. */
static uint32_t tree(const uint32_t *keys, const uint32_t *values, int n) {
    uint8_t *leaf, *t;
    uint32_t l = block(12 + 8 * (size_t)n, &leaf);
    be16(leaf, 1); /* a leaf */
    be16(leaf + 2, (uint16_t)n);
    for (int i = 0; i < n; i++) {
        be32(leaf + 12 + 8 * i, values[i]);
        be32(leaf + 16 + 8 * i, keys[i]);
    }
    uint32_t b = block(21, &t);
    memcpy(t, "tree", 4);
    be32(t + 4, 1);
    be32(t + 8, l);
    be32(t + 12, 4096);
    return b;
}
/* A facet named `name` for identifier `ident`. */
static void facet(const char *name, uint16_t ident, uint32_t *key, uint32_t *value) {
    uint8_t *k, *v;
    *key = block(strlen(name) + 1, &k);
    memcpy(k, name, strlen(name) + 1);
    *value = block(10, &v);
    le16(v + 4, 1);
    le16(v + 6, 17);
    le16(v + 8, ident);
}
/* A rendition header (2x2 pixels at @2x, an image) and its key; returns
 * the start of the MLEC wrapper (dlen bytes of payload follow it). */
static uint8_t *rendition(uint16_t ident, size_t dlen, uint32_t *key, uint32_t *value) {
    uint8_t *k, *v;
    *key = block(4, &k);
    le16(k, ident);
    le16(k + 2, 2);
    *value = block(184 + 16 + dlen, &v);
    memcpy(v, "ISTC", 4);
    le32(v + 12, 2);
    le32(v + 16, 2);
    le32(v + 20, 200); /* @2x: one point square */
    le16(v + 36, 12);  /* an image */
    memcpy(v + 184, "MLEC", 4);
    return v + 184;
}

/* The image's pixels as premultiplied RGBA, rows top first. */
static void pixels(NSImage *image, uint8_t px[16]) {
    CGImageRef cg = [image CGImageForProposedRect:NULL context:nil hints:nil];
    CHECK(cg && CGImageGetWidth(cg) == 2 && CGImageGetHeight(cg) == 2);
    memset(px, 0, 16);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(px, 2, 2, 8, 8, cs, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(c, CGRectMake(0, 0, 2, 2), cg);
    CGContextRelease(c);
    CGColorSpaceRelease(cs);
}

int main(void) {
    @autoreleasepool {
        used = 512; /* the header */
        uint8_t *p;
        /* key format: identifier (17), scale (12) */
        uint32_t keyformat = block(20, &p);
        memcpy(p, "tmfk", 4);
        le32(p + 8, 2);
        le32(p + 12, 17);
        le32(p + 16, 12);
        uint32_t fkeys[2], fvalues[2], rkeys[2], rvalues[2];
        facet("swatch", 7, &fkeys[0], &fvalues[0]);
        facet("banded", 8, &fkeys[1], &fvalues[1]);
        uint32_t facets = tree(fkeys, fvalues, 2);
        /* swatch: premultiplied BGRA, stored */
        const uint8_t bgra[16] = {0, 0, 255, 255,   0, 255, 0, 255,   255, 0, 0, 255,   0, 0, 64, 128};
        uint8_t *m = rendition(7, sizeof bgra, &rkeys[0], &rvalues[0]);
        le32(m + 8, 0); /* stored */
        le32(m + 12, sizeof bgra);
        memcpy(m + 16, bgra, sizeof bgra);
        /* banded: two KCBC bands of one row, each a raw (method 1) RGBA dmp2 */
        enum { BAND = 20 + 12 + 8 };
        m = rendition(8, 2 * BAND, &rkeys[1], &rvalues[1]);
        le32(m + 4, 1);
        le32(m + 8, 11); /* deepmap2 */
        le32(m + 12, 2); /* two bands */
        const uint8_t rows[2][8] = {{10, 20, 30, 255, 40, 50, 60, 255}, {70, 80, 90, 255, 200, 100, 0, 255}};
        for (int b = 0; b < 2; b++) {
            uint8_t *k = m + 16 + BAND * b;
            memcpy(k, "KCBC", 4);
            le32(k + 12, 1);  /* rows */
            le32(k + 16, 20); /* bytes */
            uint8_t *d = k + 20;
            memcpy(d, "dmp2", 4);
            d[4] = 1; /* raw */
            d[7] = 4; /* RGB with alpha */
            le16(d + 8, 2);
            le16(d + 10, 1);
            memcpy(d + 12, rows[b], 8);
        }
        uint32_t renditions = tree(rkeys, rvalues, 2);
        /* the block index and the named variables */
        uint8_t *index;
        block(4 + 8 * 32, &index);
        size_t io = (size_t)(index - buf);
        be32(index, nblocks);
        for (uint32_t i = 0; i < nblocks; i++) {
            be32(index + 4 + 8 * i, blocks[i][0]);
            be32(index + 8 + 8 * i, blocks[i][1]);
        }
        size_t vo = used;
        uint8_t *v = buf + vo;
        be32(v, 3);
        v += 4;
        const char *names[3] = {"KEYFORMAT", "FACETKEYS", "RENDITIONS"};
        uint32_t ids[3] = {keyformat, facets, renditions};
        for (int i = 0; i < 3; i++) {
            be32(v, ids[i]);
            v[4] = (uint8_t)strlen(names[i]);
            memcpy(v + 5, names[i], strlen(names[i]));
            v += 5 + strlen(names[i]);
        }
        used = (size_t)(v - buf);
        memcpy(buf, "BOMStore", 8);
        be32(buf + 8, 1);
        be32(buf + 12, nblocks);
        be32(buf + 16, (uint32_t)io);
        be32(buf + 20, 4 + 8 * 32);
        be32(buf + 24, (uint32_t)vo);
        be32(buf + 28, (uint32_t)(used - vo));

        char dir[] = "/tmp/bitten-catalog-XXXXXX";
        CHECK(mkdtemp(dir));
        NSString *root = [NSString stringWithFormat:@"%s/Icons.bundle", dir];
        NSString *res = [root stringByAppendingPathComponent:@"Contents/Resources"];
        CHECK([[NSFileManager defaultManager] createDirectoryAtPath:res withIntermediateDirectories:YES attributes:nil error:NULL]);
        CHECK([[NSData dataWithBytes:buf length:used] writeToFile:[res stringByAppendingPathComponent:@"Assets.car"] atomically:NO]);

        NSBundle *bundle = [NSBundle bundleWithPath:root];
        CHECK(bundle != nil);
        NSImage *image = [bundle imageForResource:@"swatch"];
        CHECK(image != nil);
        CHECK(image.size.width == 1 && image.size.height == 1);
        uint8_t px[16];
        pixels(image, px);
        /* red, green / blue, half-transparent half red */
        CHECK(px[0] == 255 && px[1] == 0 && px[2] == 0 && px[3] == 255);
        CHECK(px[4] == 0 && px[5] == 255 && px[6] == 0 && px[7] == 255);
        CHECK(px[8] == 0 && px[9] == 0 && px[10] == 255 && px[11] == 255);
        CHECK(px[15] == 128 && px[12] >= 62 && px[12] <= 66 && px[13] == 0 && px[14] == 0);
        NSImage *banded = [bundle imageForResource:@"banded"];
        CHECK(banded != nil);
        CHECK(banded.size.width == 1 && banded.size.height == 1);
        pixels(banded, px);
        CHECK(!memcmp(px, rows[0], 8) && !memcmp(px + 8, rows[1], 8));
        CHECK([bundle imageForResource:@"absent"] == nil);
        CHECK([NSImage imageNamed:@"swatch"] == nil); /* not the main bundle's */
        [[NSFileManager defaultManager] removeItemAtPath:@(dir) error:NULL];
        printf("ok\n");
    }
    return 0;
}
