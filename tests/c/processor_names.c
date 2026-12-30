/* What sysctl says of the processor under machdep.cpu and hw.optional, as on an Intel Mac. */
#include "darwin.h"

int sysctlbyname(const char *, void *, size_t *, void *, size_t), sysctlnametomib(const char *, int *, size_t *), sysctl(int *, unsigned, void *, size_t *, void *, size_t);
#define ENOENT 2
int strncmp(const char *, const char *, size_t);
char *strstr(const char *, const char *);

static char *text(const char *name) {
    size_t n = 0;
    CHECK(!sysctlbyname(name, NULL, &n, NULL, 0) && n);
    char *s = malloc(n);
    CHECK(!sysctlbyname(name, s, &n, NULL, 0) && strlen(s) == n - 1);
    return s;
}
static int64_t number(const char *name, size_t size) {
    size_t n = 0;
    int32_t four = 0;
    int64_t eight = 0;
    CHECK(!sysctlbyname(name, NULL, &n, NULL, 0) && n == size);
    CHECK(!sysctlbyname(name, size == 4 ? (void *)&four : &eight, &n, NULL, 0) && n == size);
    return size == 4 ? four : eight;
}
static int word(const char *list, const char *w) {
    char a[1200], b[64];
    snprintf(a, sizeof a, " %s ", list);
    snprintf(b, sizeof b, " %s ", w);
    return strstr(a, b) != NULL;
}

int main(void) {
    char *features = text("machdep.cpu.features"), *more = text("machdep.cpu.extfeatures"), *leaf7 = text("machdep.cpu.leaf7_features");
    int64_t bits = number("machdep.cpu.feature_bits", 8);
    CHECK(word(features, "FPU") && word(features, "SSE2") && !strncmp(features, "FPU ", 4) && word(more, "EM64T") && word(more, "SYSCALL"));
    CHECK(word(features, "SSE4.2") == (bits >> 52 & 1) && word(features, "AES") == (bits >> 57 & 1) && word(features, "POPCNT") == (bits >> 55 & 1));
    CHECK(word(leaf7, "AVX2") == (number("machdep.cpu.leaf7_feature_bits", 8) >> 5 & 1));
    CHECK(number("machdep.cpu.extfeature_bits", 8) >> 29 & 1);
    CHECK(number("hw.optional.sse4_2", 4) == word(features, "SSE4.2") && number("hw.optional.rdrand", 4) == word(features, "RDRAND"));
    CHECK(number("hw.optional.enfstrg", 4) == word(leaf7, "ERMS") && number("hw.optional.x86_64", 4) == 1);

    int64_t signature = number("machdep.cpu.signature", 4), family = number("machdep.cpu.family", 4), model = number("machdep.cpu.model", 4);
    CHECK((signature & 15) == number("machdep.cpu.stepping", 4) && (signature >> 8 & 15) == family && (signature >> 4 & 15) == (model & 15));
    CHECK(model >> 4 == (family == 6 || family == 15 ? number("machdep.cpu.extmodel", 4) : 0));
    CHECK(number("machdep.cpu.cache.linesize", 4) == 64 && number("machdep.cpu.address_bits.virtual", 4) >= 48 && number("machdep.cpu.cores_per_package", 4) >= 1);

    /* the number of a name reads the same, and an Intel Mac has nothing to say of ARM */
    int mib[4];
    size_t n = 4, size = 0;
    CHECK(!sysctlnametomib("machdep.cpu.features", mib, &n) && !sysctl(mib, (unsigned)n, NULL, &size, NULL, 0) && size == strlen(features) + 1);
    int arm = 5;
    size = sizeof arm;
    CHECK(sysctlbyname("hw.optional.arm64", &arm, &size, NULL, 0) == -1 && errno == ENOENT && arm == 5);
    CHECK(sysctlbyname("machdep.cpu.nothing", NULL, &size, NULL, 0) == -1 && errno == ENOENT);
    printf("processor_names ok\n");
    return 0;
}
