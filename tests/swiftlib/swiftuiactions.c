// Driver for swiftuiactions.swift, whose checks run in the app's run loop.
#include "darwin.h"

void swl_swiftuiactions(void (*)(long));

static void finish(long bad) {
    if (bad) printf("swiftuiactions: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("swiftui actions ok");
    exit(0);
}

int main(void) {
    swl_swiftuiactions(finish);
    return 1;
}
