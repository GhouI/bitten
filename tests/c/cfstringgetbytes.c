/* CoreFoundation CFStringGetBytes: UTF-16 ranges, preflight, BOM, and lossy conversion. */
#include "darwin.h"

typedef long CFIndex;
typedef struct { CFIndex location, length; } CFRange;
typedef const void *CFRef;

CFRef CFStringCreateWithCString(CFRef, const char *, unsigned);
CFIndex CFStringGetBytes(CFRef, CFRange, unsigned, uint8_t, uint8_t, uint8_t *, CFIndex, CFIndex *);
void CFRelease(CFRef);

int main(void) {
    enum {
        UTF8 = 0x08000100,
        UTF16 = 0x00000100,
        UTF16BE = 0x10000100,
        ASCII = 0x00000600,
        LATIN1 = 0x00000201,
    };
    CFRef s = CFStringCreateWithCString(0, "A\xc3\xa9\xf0\x9f\x99\x82" "B", UTF8);
    CHECK(s != 0);

    CFIndex used = -1;
    uint8_t buf[16];
    memset(buf, 0xee, sizeof buf);

    /* Preflight via NULL buffer and via maxBufLen == 0 with non-NULL buffer. */
    CHECK(CFStringGetBytes(s, (CFRange){0, 5}, UTF8, 0, 0, 0, 0, &used) == 5 && used == 8);
    CHECK(CFStringGetBytes(s, (CFRange){0, 5}, UTF8, 0, 0, 0, 3, &used) == 5 && used == 8);
    CHECK(CFStringGetBytes(s, (CFRange){0, 5}, UTF8, 0, 0, buf, 0, &used) == 5 && used == 8);
    CHECK(buf[0] == 0xee);

    /* Empty range writes nothing (no spurious BOM). */
    CHECK(CFStringGetBytes(s, (CFRange){0, 0}, UTF16, 0, 1, buf, sizeof buf, &used) == 0 &&
          used == 0 && buf[0] == 0xee);

    /* Partial UTF-8 conversion stops on complete scalar boundaries without overrun. */
    CHECK(CFStringGetBytes(s, (CFRange){0, 5}, UTF8, 0, 0, buf, 5, &used) == 2 && used == 3);
    CHECK(!memcmp(buf, "A\xc3\xa9", 3) && buf[3] == 0xee);
    CHECK(CFStringGetBytes(s, (CFRange){2, 2}, UTF8, 0, 0, buf, 4, &used) == 2 && used == 4);
    CHECK(!memcmp(buf, "\xf0\x9f\x99\x82", 4));

    /* Split surrogate: rejected for UTF-8 (even with lossByte), allowed for UTF-16 / lossy 8-bit. */
    CHECK(CFStringGetBytes(s, (CFRange){3, 1}, UTF8, 0, 0, buf, 4, &used) == 0 && used == 0);
    CHECK(CFStringGetBytes(s, (CFRange){3, 1}, UTF8, '?', 0, buf, 4, &used) == 0 && used == 0);
    CHECK(CFStringGetBytes(s, (CFRange){3, 1}, UTF16, 0, 0, buf, 2, &used) == 1 &&
          used == 2 && buf[0] == 0x42 && buf[1] == 0xde);
    CHECK(CFStringGetBytes(s, (CFRange){3, 1}, ASCII, '?', 0, buf, 4, &used) == 1 &&
          used == 1 && buf[0] == '?');

    /* UTF-16 BOM on generic UTF-16 external representation, none on UTF-16BE, no overflow on 1-byte buffer. */
    CHECK(CFStringGetBytes(s, (CFRange){0, 1}, UTF16, 0, 1, buf, 4, &used) == 1 &&
          used == 4 && !memcmp(buf, "\xff\xfe" "A\x00", 4));
    CHECK(CFStringGetBytes(s, (CFRange){0, 1}, UTF16BE, 0, 1, buf, 4, &used) == 1 &&
          used == 2 && buf[0] == 0x00 && buf[1] == 'A');
    memset(buf, 0xee, sizeof buf);
    CHECK(CFStringGetBytes(s, (CFRange){0, 1}, UTF16, 0, 1, buf, 1, &used) == 0 &&
          used == 0 && buf[0] == 0xee && buf[1] == 0xee);

    /* Lossless vs lossy 8-bit encodings (ASCII and ISO-8859-1). */
    CHECK(CFStringGetBytes(s, (CFRange){0, 5}, ASCII, 0, 0, buf, 5, &used) == 1 && used == 1);
    CHECK(CFStringGetBytes(s, (CFRange){0, 5}, ASCII, '?', 0, buf, 5, &used) == 5 &&
          used == 5 && !memcmp(buf, "A???B", 5));
    CHECK(CFStringGetBytes(s, (CFRange){0, 5}, LATIN1, '?', 0, buf, 5, &used) == 5 &&
          used == 5 && !memcmp(buf, "A\xe9??B", 5));

    /* NULL usedBufLen and out-of-bounds/negative ranges. */
    CHECK(CFStringGetBytes(s, (CFRange){0, 1}, ASCII, 0, 0, buf, 4, 0) == 1);
    CHECK(CFStringGetBytes(s, (CFRange){-1, 1}, UTF8, 0, 0, buf, 4, &used) == 0 && used == 0);
    CHECK(CFStringGetBytes(s, (CFRange){4, 2}, UTF8, 0, 0, buf, 4, &used) == 0 && used == 0);
    CHECK(CFStringGetBytes(s, (CFRange){0, 1}, UTF8, 0, 0, buf, -1, &used) == 0 && used == 0);

    CFRelease(s);
    puts("CFStringGetBytes ok");
    return 0;
}
