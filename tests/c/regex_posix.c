#include "darwin.h"
struct d_regex { int magic; size_t nsub; const char *end; void *guts; };
struct d_match { int64_t so, eo; };
extern int regcomp(struct d_regex *, const char *, int);
extern int regexec(const struct d_regex *, const char *, size_t, struct d_match *, int);
extern size_t regerror(int, const struct d_regex *, char *, size_t);
extern void regfree(struct d_regex *);

int main(void) {
    struct d_regex re = {0};
    struct d_match matches[4] = {{0,0}};
    CHECK(regcomp(&re, "([a-z]+)([0-9]+)", 1 | 2) == 0 && re.nsub == 2);
    uint64_t canary = 0x1122334455667788ULL;
    CHECK(regexec(&re, "%AB25.", 4, matches, 0) == 0);
    CHECK(matches[0].so == 1 && matches[0].eo == 5);
    CHECK(matches[1].so == 1 && matches[1].eo == 3);
    CHECK(matches[2].so == 3 && matches[2].eo == 5);
    CHECK(matches[3].so == -1 && matches[3].eo == -1);
    matches[0] = (struct d_match){2,4};
    CHECK(regexec(&re, "A1Z2", 4, matches, 4) == 0 && matches[0].so == 2 && matches[0].eo == 4);
    CHECK(regexec(&re, "123", 0, 0, 0) == 1);
    CHECK(canary == 0x1122334455667788ULL);
    regfree(&re);
    CHECK(regcomp(&re, "([", 1) != 0);
    CHECK(regcomp(&re, "abc", 0100) == 16);
    char err[5];
    CHECK(regerror(16, &re, err, sizeof err) > sizeof err && err[sizeof err - 1] == 0);
    return 0;
}
