// Driver for toolbars.swift, whose checks run in the app's run loop.
#include "darwin.h"

void swl_toolbars(void (*)(long));

static void finish(long bad) {
    if (bad) printf("toolbars: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("toolbars ok");
    exit(0);
}

int main(void) {
    swl_toolbars(finish);
    return 1;
}
