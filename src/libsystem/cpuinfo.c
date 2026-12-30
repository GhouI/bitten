/* What a Mac's kernel says of its Intel processor: the machdep.cpu names and
 * hw.optional, from the processor's own CPUID leaves. The names are the ones
 * `sysctl machdep.cpu` prints on an Intel Mac. */
#include <cpuid.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "cpuinfo.h"

enum { EAX, EBX, ECX, EDX };

/* Each feature at its bit; a bit a Mac has no word for is NULL. */
static const char *const leaf1_edx[32] = {
    "FPU", "VME", "DE", "PSE", "TSC", "MSR", "PAE", "MCE", "CX8", "APIC", NULL, "SEP", "MTRR", "PGE", "MCA", "CMOV",
    "PAT", "PSE36", NULL, "CLFSH", NULL, "DS", "ACPI", "MMX", "FXSR", "SSE", "SSE2", "SS", "HTT", "TM", NULL, "PBE"};
static const char *const leaf1_ecx[32] = {
    "SSE3", "PCLMULQDQ", "DTES64", "MON", "DSCPL", "VMX", "SMX", "EST", "TM2", "SSSE3", NULL, NULL, "FMA", "CX16", "TPR", "PDCM",
    NULL, "PCID", NULL, "SSE4.1", "SSE4.2", "x2APIC", "MOVBE", "POPCNT", "TSCTMR", "AES", "XSAVE", "OSXSAVE", "AVX1.0", "F16C", "RDRAND", "VMM"};
static const char *const extended_edx[32] = {[11] = "SYSCALL", [20] = "XD", [26] = "1GBPAGE", [27] = "RDTSCP", [29] = "EM64T"};
static const char *const extended_ecx[32] = {[0] = "LAHF", [5] = "LZCNT", [8] = "PREFETCHW"};
static const char *const leaf7_ebx[32] = {
    "RDWRFSGS", "TSC_THREAD_OFFSET", "SGX", "BMI1", "HLE", "AVX2", NULL, "SMEP", "BMI2", "ERMS", "INVPCID", "RTM", NULL, "FPU_CSDS", "MPX", NULL,
    "AVX512F", "AVX512DQ", "RDSEED", "ADX", "SMAP", "AVX512IFMA", NULL, "CLFSOPT", "CLWB", "IPT", "AVX512PF", "AVX512ER", "AVX512CD", "SHA", "AVX512BW", "AVX512VL"};
static const char *const leaf7_ecx[32] = {
    [0] = "PREFETCHWT1", [1] = "AVX512VBMI", [2] = "UMIP", [3] = "PKU", [4] = "OSPKE", [8] = "GFNI", [9] = "VAES", [10] = "VPCLMULQDQ",
    [11] = "AVX512VNNI", [12] = "AVX512BITALG", [14] = "AVX512VPOPCNTDQ"};

static bool leaf(unsigned number, unsigned r[4]) {
    memset(r, 0, 4 * sizeof *r);
    return __get_cpuid_count(number, 0, &r[EAX], &r[EBX], &r[ECX], &r[EDX]);
}

static char features[512], extfeatures[128], leaf7_features[512];

static void words(char *out, size_t size, const char *const *first, unsigned a, const char *const *second, unsigned b) {
    size_t n = 0;
    for (int i = 0; i < 64; i++) {
        const char *word = i < 32 ? first[i] : second[i - 32];
        if (word && (i < 32 ? a >> i : b >> (i - 32)) & 1) n += (size_t)snprintf(out + n, size - n, "%s%s", n ? " " : "", word);
    }
}
static void read_words(void) {
    unsigned r[4];
    leaf(1, r);
    words(features, sizeof features, leaf1_edx, r[EDX], leaf1_ecx, r[ECX]);
    leaf(0x80000001, r);
    words(extfeatures, sizeof extfeatures, extended_edx, r[EDX], extended_ecx, r[ECX]);
    leaf(7, r);
    words(leaf7_features, sizeof leaf7_features, leaf7_ebx, r[EBX], leaf7_ecx, r[ECX]);
}

static bool has(const char *word) {
    const char *const lists[] = {features, extfeatures, leaf7_features};
    size_t n = strlen(word);
    for (int i = 0; i < 3; i++)
        for (const char *p = lists[i]; (p = strstr(p, word)); p += n)
            if ((p == lists[i] || p[-1] == ' ') && (!p[n] || p[n] == ' ')) return true;
    return false;
}

const char *dx_cpu_string(const char *name) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, read_words);
    if (!strcmp(name, "features")) return features;
    if (!strcmp(name, "extfeatures")) return extfeatures;
    if (!strcmp(name, "leaf7_features")) return leaf7_features;
    return NULL;
}

int dx_cpu_optional(const char *name) {
    static const struct { const char *name, *word; } known[] = {
        {"floatingpoint", "FPU"}, {"mmx", "MMX"}, {"sse", "SSE"}, {"sse2", "SSE2"}, {"sse3", "SSE3"}, {"supplementalsse3", "SSSE3"},
        {"sse4_1", "SSE4.1"}, {"sse4_2", "SSE4.2"}, {"x86_64", "EM64T"}, {"aes", "AES"}, {"avx1_0", "AVX1.0"}, {"rdrand", "RDRAND"},
        {"f16c", "F16C"}, {"enfstrg", "ERMS"}, {"fma", "FMA"}, {"avx2_0", "AVX2"}, {"bmi1", "BMI1"}, {"bmi2", "BMI2"}, {"rtm", "RTM"},
        {"hle", "HLE"}, {"adx", "ADX"}, {"mpx", "MPX"}, {"sgx", "SGX"}, {"avx512f", "AVX512F"}, {"avx512cd", "AVX512CD"},
        {"avx512dq", "AVX512DQ"}, {"avx512bw", "AVX512BW"}, {"avx512vl", "AVX512VL"}, {"avx512ifma", "AVX512IFMA"}, {"avx512vbmi", "AVX512VBMI"}};
    dx_cpu_string("features");
    for (size_t i = 0; i < sizeof known / sizeof *known; i++)
        if (!strcmp(name, known[i].name)) {
            /* The system must keep the wide registers for a program that uses them. */
            if (!strncmp(name, "avx512", 6)) return has(known[i].word) && __builtin_cpu_supports("avx512f");
            if (!strncmp(name, "avx", 3) || !strcmp(name, "fma") || !strcmp(name, "f16c")) return has(known[i].word) && __builtin_cpu_supports("avx");
            return has(known[i].word);
        }
    return -1;
}

static int64_t microcode(void) {
    FILE *f = fopen("/proc/cpuinfo", "re");
    char line[256];
    int64_t v = 0;
    while (f && fgets(line, sizeof line, f))
        if (!strncmp(line, "microcode", 9) && strchr(line, ':')) {
            v = strtoll(strchr(line, ':') + 1, NULL, 0);
            break;
        }
    if (f) fclose(f);
    return v;
}

bool dx_cpu_number(const char *name, int64_t *value, size_t *size) {
    static const struct { const char *name; unsigned leaf; unsigned char reg, shift, bits; } fields[] = {
        {"stepping", 1, EAX, 0, 4}, {"extmodel", 1, EAX, 16, 4}, {"extfamily", 1, EAX, 20, 8}, {"signature", 1, EAX, 0, 32},
        {"brand", 1, EBX, 0, 8}, {"logical_per_package", 1, EBX, 16, 8},
        {"mwait.linesize_min", 5, EAX, 0, 16}, {"mwait.linesize_max", 5, EBX, 0, 16}, {"mwait.extensions", 5, ECX, 0, 32}, {"mwait.sub_Cstates", 5, EDX, 0, 32},
        {"thermal.sensor", 6, EAX, 0, 1}, {"thermal.dynamic_acceleration", 6, EAX, 1, 1}, {"thermal.invariant_APIC_timer", 6, EAX, 2, 1},
        {"thermal.core_power_limits", 6, EAX, 4, 1}, {"thermal.fine_grain_clock_mod", 6, EAX, 5, 1}, {"thermal.package_thermal_intr", 6, EAX, 6, 1},
        {"thermal.thresholds", 6, EBX, 0, 4}, {"thermal.ACNT_MCNT", 6, ECX, 0, 1}, {"thermal.hardware_feedback", 6, ECX, 1, 1}, {"thermal.energy_policy", 6, ECX, 3, 1},
        {"arch_perf.version", 10, EAX, 0, 8}, {"arch_perf.number", 10, EAX, 8, 8}, {"arch_perf.width", 10, EAX, 16, 8}, {"arch_perf.events_number", 10, EAX, 24, 8},
        {"arch_perf.events", 10, EBX, 0, 32}, {"arch_perf.fixed_number", 10, EDX, 0, 5}, {"arch_perf.fixed_width", 10, EDX, 5, 8},
        {"tsc_ccc.denominator", 0x15, EAX, 0, 32}, {"tsc_ccc.numerator", 0x15, EBX, 0, 32},
        {"cache.linesize", 0x80000006, ECX, 0, 8}, {"cache.size", 0x80000006, ECX, 16, 16},
        {"address_bits.physical", 0x80000008, EAX, 0, 8}, {"address_bits.virtual", 0x80000008, EAX, 8, 8}};
    unsigned r[4];
    *size = 4;
    for (size_t i = 0; i < sizeof fields / sizeof *fields; i++)
        if (!strcmp(name, fields[i].name)) {
            leaf(fields[i].leaf, r);
            *value = r[fields[i].reg] >> fields[i].shift & (uint32_t)((1ULL << fields[i].bits) - 1);
            return true;
        }
    if (!strcmp(name, "family") || !strcmp(name, "model")) {
        leaf(1, r);
        unsigned family = r[EAX] >> 8 & 15, model = r[EAX] >> 4 & 15;
        if (family == 6 || family == 15) model |= (r[EAX] >> 16 & 15) << 4;
        *value = *name == 'f' ? family : model;
        return true;
    }
    if (!strcmp(name, "cores_per_package")) {
        leaf(4, r);
        *value = (r[EAX] >> 26) + 1;
        return true;
    }
    if (!strcmp(name, "cache.L2_associativity")) {
        static const unsigned char ways[16] = {0, 1, 2, 0, 4, 0, 8, 0, 16, 0, 32, 48, 64, 96, 128, 255};
        leaf(0x80000006, r);
        *value = ways[r[ECX] >> 12 & 15];
        return true;
    }
    if (!strcmp(name, "microcode_version")) {
        *value = microcode();
        return true;
    }
    unsigned number = !strcmp(name, "feature_bits") ? 1 : !strcmp(name, "extfeature_bits") ? 0x80000001 : !strcmp(name, "leaf7_feature_bits") ? 7 : 0;
    if (!number) return false;
    leaf(number, r);
    *value = (int64_t)((uint64_t)r[ECX] << 32 | r[number == 7 ? EBX : EDX]);
    *size = 8;
    return true;
}
