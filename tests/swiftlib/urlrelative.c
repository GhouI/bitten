// Driver for urlrelative.swift.
#include "darwin.h"

long ur_run(void);

int main(void) {
    long r = ur_run();
    if (r != 32767) printf("relative urls: got %#lx\n", r);
    CHECK(r == 32767);
    puts("swift relative urls ok");
    return 0;
}
