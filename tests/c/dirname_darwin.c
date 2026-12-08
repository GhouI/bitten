/* VLC calls dirname on a borrowed image name before loading plug-ins. */
#include "darwin.h"

char *dirname(const char *);
struct dl_info { const char *path; void *base; const char *symbol; void *address; };
int dladdr(const void *, struct dl_info *);

int main(void) {
    char mutable[] = "/one/two";
    CHECK(!strcmp(dirname(mutable), "/one"));
    CHECK(!strcmp(mutable, "/one/two"));
    CHECK(!strcmp(dirname("/one/two///"), "/one"));
    CHECK(!strcmp(dirname("two"), "."));
    CHECK(!strcmp(dirname(NULL), "."));
    struct dl_info before, after;
    CHECK(dladdr((const void *)main, &before));
    size_t n = strlen(before.path);
    CHECK(n > 0 && dirname(before.path));
    CHECK(dladdr((const void *)main, &after));
    CHECK(strlen(after.path) == n);
    return 0;
}
