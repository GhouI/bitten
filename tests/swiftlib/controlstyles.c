// Driver for controlstyles.swift, whose checks run in the app's run loop.
#include "darwin.h"

void swl_controlstyles(void (*)(long));

static void finish(long bad) {
    if (bad) printf("control styles: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("control styles ok");
    exit(0);
}

int main(void) {
    swl_controlstyles(finish);
    return 1;
}
