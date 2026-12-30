/* The reader's arithmetic (NSBinaryListReader.h) on mutated binary property
 * lists, run natively under the address and undefined behaviour sanitizers:
 *   cc -g -fsanitize=address,undefined -Iframeworks/Foundation tests/foundation/plist_damaged.c -o t && ./t [runs] [file.plist ...]
 * Each list is in a block of exactly its size, and every byte an object is
 * said to have is read. */
#include <stdio.h>
#include <stdlib.h>
#include "NSBinaryListReader.h"

static uint64_t state = 0x20261230;
static uint64_t next(void) {
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return state;
}
static unsigned long objects, refused;
static volatile uint8_t sink;
static void try(const uint8_t *from, size_t length) {
    uint8_t *bytes = malloc(length ? length : 1);
    memcpy(bytes, from, length);
    struct binary_list l;
    struct binary_item item;
    if (!binary_list_open(&l, bytes, length)) { refused++; free(bytes); return; }
    for (uint64_t ref = 0; ref < l.count + 2 && ref < 4096; ref++) {
        if (!binary_list_item(&l, ref, &item)) { refused++; continue; }
        objects++;
        const uint64_t each = item.kind == 0x6 ? 2 : item.kind == 0xa || item.kind == 0xc ? l.ref_size : item.kind == 0xd ? 2 * l.ref_size : 1;
        for (uint64_t i = 0; i < item.count * each; i++) sink ^= item.data[i];
        if (item.kind >= 0xa)
            for (uint64_t i = 0; i < item.count * (item.kind == 0xd ? 2 : 1); i++) sink ^= (uint8_t)binary_list_member(&l, &item, i);
    }
    free(bytes);
}

int main(int argc, char **argv) {
    const long runs = argc > 1 ? atol(argv[1]) : 200000;
    static const uint8_t own[] = "bplist00\xd3\1\2\3\4\5\6Qa\x5f\x10\x11" "seventeen letters\x62\0b\0c\xa3\7\x08\x09\x44" "data\x82\1\2\3\x13\1\2\3\4\5\6\7\x08"
                                 "\x23\x3f\xf8\0\0\0\0\0\0\x33\1\2\3\4\5\6\7\x08";
    static const uint8_t at[] = {8, 15, 17, 37, 42, 46, 51, 55, 64, 73};
    uint8_t list[4096];
    size_t length = sizeof own - 1;
    memcpy(list, own, length);
    memcpy(list + length, at, sizeof at);
    uint8_t *t = list + length + sizeof at;
    memset(t, 0, 32);
    t[6] = t[7] = 1;
    t[15] = sizeof at;
    t[31] = (uint8_t)length;
    length += sizeof at + 32;
    try(list, length);
    if (refused != 2 || objects != sizeof at) return printf("FAIL: the whole list: %lu objects, %lu refused\n", objects, refused), 1;
    for (int f = 1; f < (argc > 2 ? argc : 2); f++) {
        if (f > 1) {
            FILE *file = fopen(argv[f], "rb");
            if (!file) return perror(argv[f]), 1;
            length = fread(list, 1, sizeof list, file);
            fclose(file);
            if (length < 40 || length == sizeof list) { printf("%s: not tried\n", argv[f]); continue; }
            try(list, length);
        }
        for (long i = 0; i < runs; i++) {
            uint8_t changed[sizeof list];
            memcpy(changed, list, length);
            for (uint64_t k = 1 + next() % 5; k > 0; k--) {
                const size_t where = next() % 3 ? 8 + next() % (length - 8) : length - 1 - next() % 32;
                static const uint8_t telling[] = {0, 1, 0x0f, 0x10, 0x13, 0x1f, 0x4f, 0x5f, 0x6f, 0x7f, 0x80, 0xaf, 0xcf, 0xdf, 0xff};
                changed[where] = next() % 2 ? telling[next() % sizeof telling] : (uint8_t)next();
            }
            try(changed, next() % 8 ? length : next() % length);
        }
    }
    printf("plist damaged: %lu objects read, %lu refused\n", objects, refused);
    return 0;
}
