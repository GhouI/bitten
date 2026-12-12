/* Darwin POSIX regex ABI: 32-byte regex_t, 16-byte regmatch_t (64-bit regoff_t),
 * flag translation (REG_NOSUB vs REG_NEWLINE), REG_STARTEND, REG_PEND, REG_NOSPEC. */
#include "darwin.h"

struct d_regex { int magic; size_t nsub; const char *endp; void *guts; };
struct d_match { int64_t so, eo; };

int regcomp(struct d_regex *, const char *, int);
int regncomp(struct d_regex *, const char *, size_t, int);
int regexec(const struct d_regex *, const char *, size_t, struct d_match *, int);
int regnexec(const struct d_regex *, const char *, size_t, size_t, struct d_match *, int);
size_t regerror(int, const struct d_regex *, char *, size_t);
void regfree(struct d_regex *);

enum {
    D_REG_EXTENDED = 0001,
    D_REG_ICASE    = 0002,
    D_REG_NOSUB    = 0004,
    D_REG_NEWLINE  = 0010,
    D_REG_NOSPEC   = 0020,
    D_REG_PEND     = 0040,
    D_REG_NOTBOL   = 0001,
    D_REG_NOTEOL   = 0002,
    D_REG_STARTEND = 0004,
    D_REG_NOMATCH  = 1,
    D_REG_INVARG   = 16,
};

int main(void) {
    CHECK(sizeof(struct d_regex) == 32 && sizeof(struct d_match) == 16);

    /* Ensure 32-byte regex_t does not overwrite adjacent stack variables */
    struct {
        struct d_regex re;
        uint64_t canary;
    } guard = {{0, 0, NULL, NULL}, 0x1122334455667788ULL};

    struct d_match matches[4] = {{0, 0}};
    CHECK(regcomp(&guard.re, "([a-z]+)([0-9]+)", D_REG_EXTENDED | D_REG_ICASE) == 0);
    CHECK(guard.re.nsub == 2 && guard.canary == 0x1122334455667788ULL);

    CHECK(regexec(&guard.re, "%AB25.", 4, matches, 0) == 0);
    CHECK(matches[0].so == 1 && matches[0].eo == 5);
    CHECK(matches[1].so == 1 && matches[1].eo == 3);
    CHECK(matches[2].so == 3 && matches[2].eo == 5);
    CHECK(matches[3].so == -1 && matches[3].eo == -1);

    /* REG_STARTEND with both non-zero and zero nmatch */
    matches[0] = (struct d_match){2, 4};
    CHECK(regexec(&guard.re, "A1Z2", 4, matches, D_REG_STARTEND) == 0);
    CHECK(matches[0].so == 2 && matches[0].eo == 4);
    matches[0] = (struct d_match){2, 4};
    CHECK(regexec(&guard.re, "A1Z2", 0, matches, D_REG_STARTEND) == 0);
    CHECK(regexec(&guard.re, "123", 0, NULL, 0) == D_REG_NOMATCH);
    CHECK(guard.canary == 0x1122334455667788ULL);
    regfree(&guard.re);
    regfree(&guard.re); /* idempotent */

    /* REG_NEWLINE (Darwin 0010, glibc 0004): ^ and $ match around '\n' */
    struct d_regex nl = {0};
    CHECK(regcomp(&nl, "^bar$", D_REG_EXTENDED | D_REG_NEWLINE) == 0);
    CHECK(regexec(&nl, "foo\nbar\nbaz", 1, matches, 0) == 0);
    CHECK(matches[0].so == 4 && matches[0].eo == 7);
    regfree(&nl);

    /* REG_NOSUB (Darwin 0004, glibc 0008): ignores nmatch/pmatch (even NULL pmatch) */
    struct d_regex ns = {0};
    CHECK(regcomp(&ns, "(abc)+", D_REG_EXTENDED | D_REG_NOSUB) == 0);
    CHECK(regexec(&ns, "xxabcabcyy", 4, NULL, 0) == 0);
    CHECK(regexec(&ns, "zzz", 4, NULL, 0) == D_REG_NOMATCH);
    regfree(&ns);

    /* REG_NOTBOL / REG_NOTEOL */
    struct d_regex anch = {0};
    CHECK(regcomp(&anch, "^abc$", D_REG_EXTENDED) == 0);
    CHECK(regexec(&anch, "abc", 0, NULL, 0) == 0);
    CHECK(regexec(&anch, "abc", 0, NULL, D_REG_NOTBOL) == D_REG_NOMATCH);
    CHECK(regexec(&anch, "abc", 0, NULL, D_REG_NOTEOL) == D_REG_NOMATCH);
    regfree(&anch);

    /* REG_NOSPEC (literal match) and REG_PEND / regncomp / regnexec */
    struct d_regex lit = {0};
    CHECK(regcomp(&lit, "a.*(b+)[0]", D_REG_NOSPEC) == 0);
    CHECK(regexec(&lit, "xxa.*(b+)[0]yy", 1, matches, 0) == 0);
    CHECK(matches[0].so == 2 && matches[0].eo == 12);
    CHECK(regexec(&lit, "xxabbb0yy", 0, NULL, 0) == D_REG_NOMATCH);
    regfree(&lit);

    struct d_regex pend = {0};
    const char *src = "helloWORLD";
    CHECK(regncomp(&pend, src, 5, D_REG_EXTENDED) == 0);
    CHECK(regnexec(&pend, "say hello!", 9, 1, matches, 0) == 0);
    CHECK(matches[0].so == 4 && matches[0].eo == 9);
    regfree(&pend);

    /* Invalid patterns, unknown flags, and regerror truncation */
    CHECK(regcomp(&guard.re, "([", D_REG_EXTENDED) != 0);
    CHECK(regcomp(&guard.re, "abc", 0100) == D_REG_INVARG);
    CHECK(regcomp(&guard.re, "abc", D_REG_EXTENDED | D_REG_NOSPEC) == D_REG_INVARG);
    char err[5];
    size_t need = regerror(D_REG_INVARG, &guard.re, err, sizeof err);
    CHECK(need > sizeof err && err[sizeof err - 1] == '\0');
    CHECK(regerror(D_REG_INVARG, &guard.re, NULL, 0) == need);

    puts("regex posix ok");
    return 0;
}
