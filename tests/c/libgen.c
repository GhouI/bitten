/* Darwin non-mutating dirname/dirname_r/basename/basename_r semantics. */
#include "darwin.h"

char *dirname(const char *);
char *dirname_r(const char *, char *);
char *basename(const char *);
char *basename_r(const char *, char *);
struct dl_info { const char *path; void *base; const char *symbol; void *address; };
int dladdr(const void *, struct dl_info *);

int main(void) {
    char mutable[] = "/one/two///";
    CHECK(!strcmp(dirname(mutable), "/one"));
    CHECK(!strcmp(mutable, "/one/two///"));
    CHECK(!strcmp(basename(mutable), "two"));
    CHECK(!strcmp(mutable, "/one/two///"));

    /* Edge cases for dirname and basename */
    CHECK(!strcmp(dirname("/one/two///"), "/one"));
    CHECK(!strcmp(dirname("/one///two///"), "/one"));
    CHECK(!strcmp(dirname("/one"), "/"));
    CHECK(!strcmp(dirname("/one/"), "/"));
    CHECK(!strcmp(dirname("/"), "/"));
    CHECK(!strcmp(dirname("///"), "/"));
    CHECK(!strcmp(dirname("two"), "."));
    CHECK(!strcmp(dirname("two/"), "."));
    CHECK(!strcmp(dirname(""), "."));
    CHECK(!strcmp(dirname(NULL), "."));
    CHECK(!strcmp(dirname("."), "."));
    CHECK(!strcmp(dirname(".."), "."));
    CHECK(!strcmp(dirname("a/b"), "a"));
    CHECK(!strcmp(dirname("a///b"), "a"));

    CHECK(!strcmp(basename("/one/two///"), "two"));
    CHECK(!strcmp(basename("/one"), "one"));
    CHECK(!strcmp(basename("/"), "/"));
    CHECK(!strcmp(basename("///"), "/"));
    CHECK(!strcmp(basename("two"), "two"));
    CHECK(!strcmp(basename("two/"), "two"));
    CHECK(!strcmp(basename(""), "."));
    CHECK(!strcmp(basename(NULL), "."));
    CHECK(!strcmp(basename("."), "."));
    CHECK(!strcmp(basename(".."), ".."));

    /* Chained self-aliasing dirname(dirname(p)) */
    CHECK(!strcmp(dirname(dirname("/a/b/c")), "/a"));

    /* Reentrant variants and Darwin MAXPATHLEN (1024) bounds */
    char out[1024];
    CHECK(dirname_r("/alpha/beta/", out) == out && !strcmp(out, "/alpha"));
    CHECK(basename_r("/alpha/beta/", out) == out && !strcmp(out, "beta"));
    CHECK(dirname_r(NULL, out) == out && !strcmp(out, "."));
    CHECK(basename_r("", out) == out && !strcmp(out, "."));

    char long_path[1100];
    memset(long_path, 'x', sizeof long_path - 1);
    long_path[0] = '/';
    long_path[sizeof long_path - 3] = '/';
    long_path[sizeof long_path - 2] = 'z';
    long_path[sizeof long_path - 1] = '\0';
    errno = 0;
    CHECK(dirname_r(long_path, out) == NULL && errno == 63); /* Darwin ENAMETOOLONG */

    /* Borrowed dyld image path must remain intact across dirname/basename. */
    struct dl_info before, after;
    CHECK(dladdr((const void *)main, &before));
    size_t n = strlen(before.path);
    CHECK(n > 0 && dirname(before.path) && basename(before.path));
    CHECK(dladdr((const void *)main, &after));
    CHECK(strlen(after.path) == n);

    puts("libgen ok");
    return 0;
}
