/* Verify Darwin x86-64 commpage mapping, host topology, and CPUID accuracy. */
#include "darwin.h"

extern long sysconf(int);

static uint64_t early_caps64;

__attribute__((constructor)) static void probe_commpage_early(void) {
    early_caps64 = *(volatile const uint64_t *)0x00007fffffe00010ULL;
}

static void cpuid_leaf(uint32_t leaf, uint32_t sub, uint32_t *a, uint32_t *b,
                       uint32_t *c, uint32_t *d) {
    __asm__ volatile("cpuid" : "=a"(*a), "=b"(*b), "=c"(*c), "=d"(*d) : "a"(leaf), "c"(sub));
}

int main(void) {
    const uint64_t base = 0x00007fffffe00000ULL;
    const char *sig = (const char *)base;
    uint64_t caps64 = *(volatile const uint64_t *)(base + 0x010);
    uint16_t version = *(volatile const uint16_t *)(base + 0x01e);
    uint32_t caps32 = *(volatile const uint32_t *)(base + 0x020);
    uint8_t ncpus = *(volatile const uint8_t *)(base + 0x022);
    uint16_t cache_line = *(volatile const uint16_t *)(base + 0x026);
    uint8_t active = *(volatile const uint8_t *)(base + 0x034);
    uint8_t physical = *(volatile const uint8_t *)(base + 0x035);
    uint8_t logical = *(volatile const uint8_t *)(base + 0x036);
    uint8_t clusters = *(volatile const uint8_t *)(base + 0x037);
    uint64_t mem_size = *(volatile const uint64_t *)(base + 0x038);
    uint8_t kshift = *(volatile const uint8_t *)(base + 0x04d);
    uint8_t ushift = *(volatile const uint8_t *)(base + 0x04e);

    CHECK(strcmp(sig, "commpage 64-bit") == 0);
    CHECK(early_caps64 == caps64);
    CHECK((caps64 & 0x207ULL) == 0x207ULL); /* MMX, SSE, SSE2, 64-bit */
    CHECK((uint32_t)caps64 == caps32);
    CHECK(version == 14);
    CHECK(cache_line == 32 || cache_line == 64 || cache_line == 128);
    CHECK((cache_line == 32 && (caps64 & (1ULL << 4))) ||
          (cache_line == 64 && (caps64 & (1ULL << 5))) ||
          (cache_line == 128 && (caps64 & (1ULL << 6))));
    CHECK(clusters == 1);
    CHECK(mem_size > 0);
    CHECK(kshift == 12 && ushift == 12);

    long online = sysconf(58); /* _SC_NPROCESSORS_ONLN */
    uint8_t expect_cpus = online < 1 ? 1 : (online > 255 ? 255 : (uint8_t)online);
    CHECK(ncpus == expect_cpus && active == expect_cpus &&
          physical == expect_cpus && logical == expect_cpus);
    CHECK(((caps64 & (1ULL << 15)) != 0) == (expect_cpus == 1)); /* kUP */

    /* Cross-check SSE4.2, AVX, AVX2, and AVX-512F bits against real host CPUID/XGETBV. */
    uint32_t max_leaf, b, c, d, a;
    cpuid_leaf(0, 0, &max_leaf, &b, &c, &d);
    CHECK(max_leaf >= 1);
    cpuid_leaf(1, 0, &a, &b, &c, &d);
    CHECK(((caps64 & (1ULL << 11)) != 0) == ((c & (1u << 20)) != 0));
    int expect_avx = 0, expect_avx2 = 0, expect_avx512 = 0;
    if (c & (1u << 27)) {
        uint32_t xlo, xhi;
        __asm__ volatile("xgetbv" : "=a"(xlo), "=d"(xhi) : "c"(0));
        expect_avx = ((xlo & 0x6u) == 0x6u) && ((c & (1u << 28)) != 0);
        if (max_leaf >= 7) {
            uint32_t a7, b7, c7, d7;
            cpuid_leaf(7, 0, &a7, &b7, &c7, &d7);
            expect_avx2 = expect_avx && ((b7 & (1u << 5)) != 0);
            expect_avx512 = expect_avx && ((xlo & 0xe6u) == 0xe6u) && ((b7 & (1u << 16)) != 0);
        }
    }
    CHECK(((caps64 & (1ULL << 24)) != 0) == expect_avx);
    CHECK(((caps64 & (1ULL << 29)) != 0) == expect_avx2);
    CHECK(((caps64 & (1ULL << 38)) != 0) == expect_avx512);

    puts("CPU commpage ok");
    return 0;
}
