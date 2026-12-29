// Driver for livetext.swift.
#include "darwin.h"

void swl_livetext(void (*done)(long));
void dispatch_main(void) __attribute__((noreturn));

static void done(long bad) {
    if (bad) printf("failed checks %#lx\n", bad);
    CHECK(!bad);
    puts("swift live text ok");
    exit(0);
}

int main(void) {
    swl_livetext(done);
    dispatch_main();
}
