// Driver for openurl.swift: first as an app started for a link, then as one
// started by itself.
#include "darwin.h"
int fork(void);
int waitpid(int, int *, int);

void swl_openurl(int launched, void (*)(long));

static void finish(long bad) {
    if (bad) printf("openurl: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    exit(0);
}

int main(void) {
    int pid = fork();
    if (!pid) {
        swl_openurl(1, finish);
        return 1;
    }
    int status = -1;
    CHECK(waitpid(pid, &status, 0) == pid && status == 0);
    swl_openurl(0, finish);
    return 1;
}
