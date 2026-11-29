// Images in a bundle's own compiled asset catalog: a hand-made Assets.car
// (a BOM store with the key format, a facet and one stored 2x2 BGRA
// rendition) in a non-main bundle is found by -[NSBundle imageForResource:]
// with its pixels and point size, and is not found through +imageNamed:,
// which looks in the main bundle.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static uint8_t buf[4096];
static size_t used;
static uint32_t blocks[16][2], nblocks = 1; /* block 0 is the null block */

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
/* A one-leaf B+ tree mapping key block -> value block. */
static uint32_t tree(uint32_t key, uint32_t value) {
    uint8_t *leaf, *t;
    uint32_t l = block(20, &leaf);
    be16(leaf, 1);     /* a leaf */
    be16(leaf + 2, 1); /* one entry */
    be32(leaf + 12, value);
    be32(leaf + 16, key);
    uint32_t b = block(21, &t);
    memcpy(t, "tree", 4);
    be32(t + 4, 1);
    be32(t + 8, l);
    be32(t + 12, 4096);
    return b;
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
        /* facet "swatch" -> identifier 7 */
        uint8_t *fk, *fv;
        uint32_t facetKey = block(7, &fk), facetValue = block(10, &fv);
        memcpy(fk, "swatch", 7);
        le16(fv + 4, 1);
        le16(fv + 6, 17);
        le16(fv + 8, 7);
        uint32_t facets = tree(facetKey, facetValue);
        /* rendition (identifier 7, scale 2): 2x2 premultiplied BGRA, stored */
        uint8_t *rk, *rv;
        uint32_t renKey = block(4, &rk);
        le16(rk, 7);
        le16(rk + 2, 2);
        const uint8_t bgra[16] = {0, 0, 255, 255,   0, 255, 0, 255,   255, 0, 0, 255,   0, 0, 64, 128};
        uint32_t renValue = block(184 + 16 + sizeof bgra, &rv);
        memcpy(rv, "ISTC", 4);
        le32(rv + 12, 2);
        le32(rv + 16, 2);
        le32(rv + 20, 200); /* @2x: one point square */
        le16(rv + 36, 12);  /* an image */
        memcpy(rv + 184, "MLEC", 4);
        le32(rv + 184 + 8, 0); /* stored */
        le32(rv + 184 + 12, sizeof bgra);
        memcpy(rv + 184 + 16, bgra, sizeof bgra);
        uint32_t renditions = tree(renKey, renValue);
        /* the block index and the named variables */
        uint8_t *index;
        uint32_t indexBlock = block(4 + 8 * 16, &index);
        (void)indexBlock;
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
        be32(buf + 20, 4 + 8 * 16);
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
        CGImageRef cg = [image CGImageForProposedRect:NULL context:nil hints:nil];
        CHECK(cg && CGImageGetWidth(cg) == 2 && CGImageGetHeight(cg) == 2);
        uint8_t px[16] = {0};
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef c = CGBitmapContextCreate(px, 2, 2, 8, 8, cs, kCGImageAlphaPremultipliedLast);
        CGContextDrawImage(c, CGRectMake(0, 0, 2, 2), cg);
        /* rows top first: red, green / blue, half-transparent half red */
        CHECK(px[0] == 255 && px[1] == 0 && px[2] == 0 && px[3] == 255);
        CHECK(px[4] == 0 && px[5] == 255 && px[6] == 0 && px[7] == 255);
        CHECK(px[8] == 0 && px[9] == 0 && px[10] == 255 && px[11] == 255);
        CHECK(px[15] == 128 && px[12] >= 62 && px[12] <= 66 && px[13] == 0 && px[14] == 0);
        CGContextRelease(c);
        CGColorSpaceRelease(cs);
        CHECK([bundle imageForResource:@"absent"] == nil);
        CHECK([NSImage imageNamed:@"swatch"] == nil); /* not the main bundle's */
        [[NSFileManager defaultManager] removeItemAtPath:@(dir) error:NULL];
        printf("ok\n");
    }
    return 0;
}
