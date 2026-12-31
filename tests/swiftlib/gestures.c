// Driver for gestures.swift, whose checks run in the app's run loop.
#include "darwin.h"

void swl_gestures(void (*)(long));

static void finish(long bad) {
    if (bad) printf("gestures: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("gestures ok");
    exit(0);
}

int main(void) {
    swl_gestures(finish);
    return 1;
}
