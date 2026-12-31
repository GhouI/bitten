// Driver for tipkit.swift: starts itself again to see what was kept.
#include "darwin.h"

long swl_tipkit(const char *folder, _Bool second);
char *mkdtemp(char *);
int fflush(void *);
int execl(const char *, const char *, ...);

int main(int argc, char **argv) {
    char fresh[] = "/tmp/tipkit.XXXXXX";
    const char *folder = argc > 1 ? argv[1] : mkdtemp(fresh);
    long bad = swl_tipkit(folder, argc > 1);
    if (bad) printf("tipkit: failed checks %#lx (start %d)\n", bad, argc);
    CHECK(bad == 0);
    if (argc < 2) {
        fflush(NULL);
        execl(argv[0], argv[0], folder, (char *)0);
        CHECK(!"exec");
    }
    puts("tipkit ok");
    return 0;
}
