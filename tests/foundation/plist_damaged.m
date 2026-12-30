// Binary property lists that are damaged, or made to harm: read from the very
// end of a page, so that a byte read past the list ends the program.
#import <Foundation/Foundation.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, b) do { id a_ = (a), b_ = (b); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)

static uint8_t *edge; /* of the last page that can be read */
static size_t room;
static id read_at_edge(const uint8_t *bytes, size_t length) {
    memcpy(edge - length, bytes, length);
    NSData *data = [NSData dataWithBytesNoCopy:edge - length length:length freeWhenDone:NO];
    CHECK(data.bytes == edge - length);
    return [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
}

/* A list of the objects given, each at its own offset, with the first as the
 * top one; one byte an offset and one a reference. */
struct made { uint8_t bytes[4096]; size_t length; };
static struct made make(int count, const char *const *objects, const size_t *lengths) {
    struct made m = {.length = 8};
    memcpy(m.bytes, "bplist00", 8);
    uint8_t offsets[64];
    for (int i = 0; i < count; i++) {
        offsets[i] = (uint8_t)m.length;
        memcpy(m.bytes + m.length, objects[i], lengths[i]);
        m.length += lengths[i];
    }
    const size_t table = m.length;
    memcpy(m.bytes + m.length, offsets, (size_t)count);
    m.length += (size_t)count + 32;
    uint8_t *t = m.bytes + m.length - 32;
    memset(t, 0, 32);
    t[6] = t[7] = 1;
    t[15] = (uint8_t)count;
    t[30] = (uint8_t)(table >> 8);
    t[31] = (uint8_t)table;
    return m;
}
static id one(const char *object, size_t length) {
    struct made m = make(1, &object, &length);
    return read_at_edge(m.bytes, m.length);
}
#define ONE(s) one(s, sizeof(s) - 1)

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        const size_t page = (size_t)getpagesize();
        room = 16 * page;
        uint8_t *all = mmap(NULL, room + page, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
        CHECK(all != MAP_FAILED && mprotect(all + room, page, PROT_NONE) == 0);
        edge = all + room;

        /* whole ones, to know the lists made here are read at all */
        SAME(ONE("\x10\x07"), @7);
        SAME(ONE("\x13\xff\xff\xff\xff\xff\xff\xff\xff"), @-1);
        SAME(ONE("\x14\0\0\0\0\0\0\0\0\xff\xff\xff\xff\xff\xff\xff\xff"), @(ULLONG_MAX));
        SAME(ONE("\x23\x3f\xf8\0\0\0\0\0\0"), @1.5);
        SAME(ONE("\x52hi"), @"hi");
        SAME(ONE("\x5f\x10\x03" "abc"), @"abc");
        SAME(ONE("\x61\x20\xac"), @"€");
        SAME(ONE("\x42\1\2"), [NSData dataWithBytes:"\1\2" length:2]);
        SAME(ONE("\xa0"), @[]);
        SAME(ONE("\xd0"), @{});
        SAME(ONE("\x81\1\2"), @{@"CF$UID" : @258});

        /* numbers said to be larger than any there is, or than is left */
        CHECK(!ONE("\x1f\1\2\3"));
        CHECK(!ONE("\x15\1\2\3"));
        CHECK(!ONE("\x14\1\2\3"));
        CHECK(!ONE("\x13\1\2\3"));
        CHECK(!ONE("\x2f\1\2\3"));
        CHECK(!ONE("\x21\1\2"));
        CHECK(!ONE("\x23\1\2"));
        CHECK(!ONE("\x33\1\2"));
        CHECK(!ONE("\x30\1"));
        CHECK(!ONE("\x87\1\2"));
        CHECK(!ONE("\x8f\1\2"));
        /* lengths: of 2^63 (twice that is 0), of all bits, and one too many */
        const char kinds[] = {0x4f, 0x5f, 0x6f, (char)0xaf, (char)0xcf, (char)0xdf};
        for (size_t i = 0; i < sizeof kinds; i++) {
            char most[14] = {kinds[i], 0x13, (char)0x80}, bits[14] = {kinds[i], 0x13}, wide[14] = {kinds[i], 0x1f, 1}, cut[2] = {kinds[i], 0x13};
            memset(bits + 2, 0xff, 8);
            CHECK(!one(most, sizeof most) && !one(bits, sizeof bits) && !one(wide, sizeof wide) && !one(cut, 2) && !one(cut, 1));
            char over[4] = {(char)((kinds[i] & 0xf0) | 4), 0, 0, 0};
            CHECK(!one(over, sizeof over));
        }
        CHECK(!ONE("\xb0") && !ONE("\x70") && !ONE("\xf0"));

        /* a table that is not where it says, or is larger than the file */
        const char *seven = "\x10\x07";
        const size_t two = 2;
        const struct made good = make(1, &seven, &two);
        SAME(read_at_edge(good.bytes, good.length), @7);
        const size_t end = good.length;
        struct { size_t at; uint8_t with; } wrong[] = {{end - 26, 0}, {end - 25, 0}, {end - 24, 0x20}, {end - 17, 0}, {end - 17, 200}, {end - 16, 1},
                                                      {end - 9, 1}, {end - 8, 0xff}, {end - 1, 0xff}, {end - 1, 0}, {end - 33, 0}, {end - 33, 0xff}};
        for (size_t i = 0; i < sizeof wrong / sizeof wrong[0]; i++) {
            struct made bad = good;
            bad.bytes[wrong[i].at] = wrong[i].with;
            CHECK(!read_at_edge(bad.bytes, bad.length));
        }
        for (size_t n = 0; n < good.length; n++) (void)read_at_edge(good.bytes + good.length - n, n); /* read as text, if at all */
        for (size_t n = 8; n < good.length; n++) CHECK(!read_at_edge(good.bytes, n));

        /* a list in itself is refused; one named many times is made once */
        const char *itself[] = {"\xa1\0"}, *pair[] = {"\xa2\1\1", "\xa1\0"};
        CHECK(!read_at_edge(make(1, itself, (size_t[]){2}).bytes, make(1, itself, (size_t[]){2}).length));
        CHECK(!read_at_edge(make(2, pair, (size_t[]){3, 2}).bytes, make(2, pair, (size_t[]){3, 2}).length));
        char doubled[41][3];
        const char *objects[41];
        size_t lengths[41];
        for (int i = 0; i < 41; i++) {
            memcpy(doubled[i], (char[]){(char)0xa2, (char)(i + 1), (char)(i + 1)}, 3);
            objects[i] = i < 40 ? doubled[i] : "\x10\x07";
            lengths[i] = i < 40 ? 3 : 2;
        }
        const struct made tower = make(41, objects, lengths);
        id level = read_at_edge(tower.bytes, tower.length);
        for (int i = 0; i < 40; i++) {
            CHECK([level count] == 2 && level[0] == level[1]);
            level = level[1];
        }
        SAME(level, @7);

        /* so is its mutable copy, but lists that only look alike stay apart */
        NSData *file = [NSData dataWithBytes:tower.bytes length:tower.length];
        for (int leaves = 0; leaves < 2; leaves++) {
            NSPropertyListReadOptions how = leaves ? NSPropertyListMutableContainersAndLeaves : NSPropertyListMutableContainers;
            level = [NSPropertyListSerialization propertyListWithData:file options:how format:NULL error:NULL];
            [level addObject:@"more"];
            for (int i = 0; i < 40; i++) {
                CHECK([level count] == (i ? 2 : 3) && level[0] == level[1]);
                level = level[1];
            }
            SAME(level, @7);
            NSData *alike = [NSPropertyListSerialization dataWithPropertyList:@[ @[], @[], @{}, @{}, @[ @1 ], @[ @1 ] ]
                                                                       format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
            NSArray *apart = [NSPropertyListSerialization propertyListWithData:alike options:how format:NULL error:NULL];
            [apart[0] addObject:@"one"], apart[2][@"k"] = @"two", [apart[4] addObject:@"three"];
            SAME(apart, (@[ @[ @"one" ], @[], @{@"k" : @"two"}, @{}, @[ @1, @"three" ], @[ @1 ] ]));
        }

        /* a real list with some bytes changed: read or refused, never more */
        NSDictionary *real = @{
            @"name" : @"Ünïcode", @"plain" : @"text that is more than fifteen letters", @"n" : @[ @1, @-300, @70000, @(1LL << 40), @2.5, @YES ],
            @"when" : [NSDate dateWithTimeIntervalSinceReferenceDate:1e8], @"data" : [NSMutableData dataWithLength:40],
            @"in" : @{@"a" : @{@"b" : @[ @{}, @[] ]}}
        };
        NSData *whole = [NSPropertyListSerialization dataWithPropertyList:real format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        SAME(read_at_edge(whole.bytes, whole.length), real);
        CHECK(whole.length < room);
        srandom(20261230);
        int accepted = 0;
        uint8_t *copy = malloc(whole.length);
        for (int i = 0; i < 20000; i++) @autoreleasepool {
            memcpy(copy, whole.bytes, whole.length);
            size_t length = whole.length;
            for (long k = 1 + random() % 4; k > 0; k--) {
                const size_t at = random() % 3 ? 8 + (size_t)random() % (length - 8) : length - 1 - (size_t)random() % 32;
                copy[at] = random() % 2 ? (uint8_t)random() : (uint8_t)(copy[at] ^ 1 << random() % 8);
            }
            accepted += read_at_edge(copy, length) != nil;
        }
        CHECK(accepted > 100 && accepted < 19900);
        free(copy);
    }
    if (failures) return 1;
    printf("plist damaged: ok\n");
    return 0;
}
