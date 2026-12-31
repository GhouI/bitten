// Driver for mediatimes.swift, whose checks run in the app's run loop.
#include "darwin.h"

void swl_mediatimes(void (*)(long));

static void finish(long bad) {
    if (bad) printf("media times: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("media times ok");
    exit(0);
}

int main(void) {
    swl_mediatimes(finish);
    return 1;
}
