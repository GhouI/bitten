/* XNU x86-64 commpage emulation (osfmk/i386/cpu_capabilities.h).
 *
 * macOS libraries and userland runtimes (libSystem, QtCore, FFmpeg, etc.)
 * read CPU feature bits and host topology directly from the fixed read-only
 * commpage at 0x00007fffffe00000. Populate it from the real host CPU via
 * CPUID/XGETBV and host sysconf() so guests observe accurate capabilities
 * without claiming SIMD features the CPU or OS lacks. */
#define _GNU_SOURCE
#include <cpuid.h>
#include <errno.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/personality.h>
#include <unistd.h>

#include "dx.h"

enum {
    COMMPAGE_SIZE               = 4096,
    COMMPAGE_SIGNATURE          = 0x000,
    COMMPAGE_CPU_CAPABILITIES64 = 0x010,
    COMMPAGE_VERSION            = 0x01e,
    COMMPAGE_THIS_VERSION       = 14,
    COMMPAGE_CPU_CAPABILITIES   = 0x020,
    COMMPAGE_CACHE_LINESIZE     = 0x026,
    COMMPAGE_ACTIVE_CPUS        = 0x034,
    COMMPAGE_PHYSICAL_CPUS      = 0x035,
    COMMPAGE_LOGICAL_CPUS       = 0x036,
    COMMPAGE_CPU_CLUSTERS       = 0x037,
    COMMPAGE_MEMORY_SIZE        = 0x038,
    COMMPAGE_KERNEL_PAGE_SHIFT  = 0x04d,
    COMMPAGE_USER_PAGE_SHIFT_64 = 0x04e,
};

/* XNU kHas* capability bit positions (osfmk/i386/cpu_capabilities.h). */
#define K_HAS_MMX                (1ULL << 0)
#define K_HAS_SSE                (1ULL << 1)
#define K_HAS_SSE2               (1ULL << 2)
#define K_HAS_SSE3               (1ULL << 3)
#define K_CACHE32                (1ULL << 4)
#define K_CACHE64                (1ULL << 5)
#define K_CACHE128               (1ULL << 6)
#define K_HAS_SSSE3              (1ULL << 8)
#define K_64BIT                  (1ULL << 9)
#define K_HAS_SSE4_1             (1ULL << 10)
#define K_HAS_SSE4_2             (1ULL << 11)
#define K_HAS_AES                (1ULL << 12)
#define K_UP                     (1ULL << 15)
#define K_NUM_CPUS_SHIFT         16
#define K_HAS_AVX1_0             (1ULL << 24)
#define K_HAS_RDRAND             (1ULL << 25)
#define K_HAS_F16C               (1ULL << 26)
#define K_HAS_ENFSTRG            (1ULL << 27)
#define K_HAS_FMA                (1ULL << 28)
#define K_HAS_AVX2_0             (1ULL << 29)
#define K_HAS_BMI1               (1ULL << 30)
#define K_HAS_BMI2               (1ULL << 31)
#define K_HAS_RTM                (1ULL << 32)
#define K_HAS_HLE                (1ULL << 33)
#define K_HAS_ADX                (1ULL << 34)
#define K_HAS_RDSEED             (1ULL << 35)
#define K_HAS_MPX                (1ULL << 36)
#define K_HAS_SGX                (1ULL << 37)
#define K_HAS_AVX512F            (1ULL << 38)
#define K_HAS_AVX512CD           (1ULL << 39)
#define K_HAS_AVX512DQ           (1ULL << 40)
#define K_HAS_AVX512BW           (1ULL << 41)
#define K_HAS_AVX512IFMA         (1ULL << 42)
#define K_HAS_AVX512VBMI         (1ULL << 43)
#define K_HAS_AVX512VL           (1ULL << 44)
#define K_HAS_VAES               (1ULL << 45)
#define K_HAS_VPCLMULQDQ         (1ULL << 46)
#define K_HAS_AVX512VNNI         (1ULL << 47)
#define K_HAS_AVX512BITALG       (1ULL << 48)
#define K_HAS_AVX512VPOPCNTDQ    (1ULL << 49)

static uint64_t read_xcr0(void) {
    uint32_t eax, edx;
    __asm__ volatile("xgetbv" : "=a"(eax), "=d"(edx) : "c"(0));
    return ((uint64_t)edx << 32) | eax;
}

static uint64_t probe_host_cpu_capabilities(uint8_t ncpus, uint16_t *cache_line_out) {
    uint64_t caps = K_64BIT | ((uint64_t)ncpus << K_NUM_CPUS_SHIFT);
    if (ncpus == 1) caps |= K_UP;

    uint16_t cache_line = 64;
    unsigned max_leaf = __get_cpuid_max(0, NULL);
    unsigned eax = 0, ebx = 0, ecx = 0, edx = 0;
    int os_avx = 0, has_avx = 0, os_avx512 = 0;

    if (max_leaf >= 1) {
        __cpuid(1, eax, ebx, ecx, edx);
        if (edx & (1u << 23)) caps |= K_HAS_MMX;
        if (edx & (1u << 25)) caps |= K_HAS_SSE;
        if (edx & (1u << 26)) caps |= K_HAS_SSE2;
        if (ecx & (1u << 0))  caps |= K_HAS_SSE3;
        if (ecx & (1u << 9))  caps |= K_HAS_SSSE3;
        if (ecx & (1u << 19)) caps |= K_HAS_SSE4_1;
        if (ecx & (1u << 20)) caps |= K_HAS_SSE4_2;
        if (ecx & (1u << 25)) caps |= K_HAS_AES;
        if (ecx & (1u << 30)) caps |= K_HAS_RDRAND;

        if (edx & (1u << 19)) { /* CLFSH */
            unsigned clflush = ((ebx >> 8) & 0xffu) * 8u;
            if (clflush == 32 || clflush == 64 || clflush == 128)
                cache_line = (uint16_t)clflush;
        }

        if (ecx & (1u << 27)) { /* OSXSAVE */
            uint64_t xcr0 = read_xcr0();
            os_avx = (xcr0 & 0x6ULL) == 0x6ULL;
            os_avx512 = (xcr0 & 0xe6ULL) == 0xe6ULL;
        }
        if (os_avx && (ecx & (1u << 28))) {
            has_avx = 1;
            caps |= K_HAS_AVX1_0;
            if (ecx & (1u << 29)) caps |= K_HAS_F16C;
            if (ecx & (1u << 12)) caps |= K_HAS_FMA;
        }
    } else {
        caps |= K_HAS_MMX | K_HAS_SSE | K_HAS_SSE2;
    }

    if (cache_line == 32) caps |= K_CACHE32;
    else if (cache_line == 128) caps |= K_CACHE128;
    else caps |= K_CACHE64;

    if (max_leaf >= 7) {
        __cpuid_count(7, 0, eax, ebx, ecx, edx);
        if (ebx & (1u << 3))  caps |= K_HAS_BMI1;
        if (ebx & (1u << 4))  caps |= K_HAS_HLE;
        if (has_avx && (ebx & (1u << 5))) caps |= K_HAS_AVX2_0;
        if (ebx & (1u << 8))  caps |= K_HAS_BMI2;
        if (ebx & (1u << 9))  caps |= K_HAS_ENFSTRG;
        if (ebx & (1u << 11)) caps |= K_HAS_RTM;
        if (ebx & (1u << 18)) caps |= K_HAS_RDSEED;
        if (ebx & (1u << 19)) caps |= K_HAS_ADX;
        if (os_avx512 && has_avx && (ebx & (1u << 16))) {
            caps |= K_HAS_AVX512F;
            if (ebx & (1u << 28)) caps |= K_HAS_AVX512CD;
            if (ebx & (1u << 17)) caps |= K_HAS_AVX512DQ;
            if (ebx & (1u << 30)) caps |= K_HAS_AVX512BW;
            if (ebx & (1u << 21)) caps |= K_HAS_AVX512IFMA;
            if (ecx & (1u << 1))  caps |= K_HAS_AVX512VBMI;
            if (ebx & (1u << 31)) caps |= K_HAS_AVX512VL;
            if (ecx & (1u << 9))  caps |= K_HAS_VAES;
            if (ecx & (1u << 10)) caps |= K_HAS_VPCLMULQDQ;
            if (ecx & (1u << 11)) caps |= K_HAS_AVX512VNNI;
            if (ecx & (1u << 12)) caps |= K_HAS_AVX512BITALG;
            if (ecx & (1u << 14)) caps |= K_HAS_AVX512VPOPCNTDQ;
        }
    }

    *cache_line_out = cache_line;
    return caps;
}

/* The address is just below the top of a program's memory, where the kernel
 * may have put the stack: start over, once, for a stack somewhere else. One
 * that is always in the same place (setarch -R, a debugger) stays there. */
static void start_over(char **argv) {
    static const char mark[] = "BITTEN_STARTED_OVER";
    int persona = personality(0xffffffff);
    if (getenv(mark) || persona == -1 || (persona & ADDR_NO_RANDOMIZE)) return;
    setenv(mark, "1", 1);
    execv("/proc/self/exe", argv);
    unsetenv(mark);
}

void dx_commpage_init(char **argv) {
    void *const start = (void *)0x00007fffffe00000ULL;
    int flags = MAP_PRIVATE | MAP_ANONYMOUS;
#ifdef MAP_FIXED_NOREPLACE
    flags |= MAP_FIXED_NOREPLACE;
#endif
    unsigned char *page = mmap(start, COMMPAGE_SIZE, PROT_READ | PROT_WRITE, flags, -1, 0);
    if (page == MAP_FAILED && errno == EEXIST) {
        start_over(argv);
        errno = EEXIST;
    }
    unsetenv("BITTEN_STARTED_OVER");
    if (page == MAP_FAILED) {
        dx_log(1, "cannot map Darwin commpage: %s", strerror(errno));
        return;
    }
    if (page != start) {
        munmap(page, COMMPAGE_SIZE);
        dx_log(1, "cannot map Darwin commpage at its fixed address");
        return;
    }

    long online = sysconf(_SC_NPROCESSORS_ONLN);
    uint8_t ncpus = online < 1 ? 1 : (online > 255 ? 255 : (uint8_t)online);
    long pages = sysconf(_SC_PHYS_PAGES);
    long page_size = sysconf(_SC_PAGESIZE);
    uint64_t mem_size = (pages > 0 && page_size > 0) ? (uint64_t)pages * (uint64_t)page_size : 0;

    uint16_t cache_line = 64;
    uint64_t caps64 = probe_host_cpu_capabilities(ncpus, &cache_line);
    uint32_t caps32 = (uint32_t)caps64;
    uint16_t version = COMMPAGE_THIS_VERSION;
    static const char sig[16] = "commpage 64-bit";

    memcpy(page + COMMPAGE_SIGNATURE, sig, sizeof sig);
    memcpy(page + COMMPAGE_CPU_CAPABILITIES64, &caps64, sizeof caps64);
    memcpy(page + COMMPAGE_VERSION, &version, sizeof version);
    memcpy(page + COMMPAGE_CPU_CAPABILITIES, &caps32, sizeof caps32);
    memcpy(page + COMMPAGE_CACHE_LINESIZE, &cache_line, sizeof cache_line);
    page[COMMPAGE_ACTIVE_CPUS] = ncpus;
    page[COMMPAGE_PHYSICAL_CPUS] = ncpus;
    page[COMMPAGE_LOGICAL_CPUS] = ncpus;
    page[COMMPAGE_CPU_CLUSTERS] = 1;
    memcpy(page + COMMPAGE_MEMORY_SIZE, &mem_size, sizeof mem_size);
    page[COMMPAGE_KERNEL_PAGE_SHIFT] = 12;
    page[COMMPAGE_USER_PAGE_SHIFT_64] = 12;

    if (mprotect(page, COMMPAGE_SIZE, PROT_READ) != 0) {
        dx_log(1, "cannot protect Darwin commpage: %s", strerror(errno));
        munmap(page, COMMPAGE_SIZE);
    }
}
