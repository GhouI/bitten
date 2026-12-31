// Driver for lists.swift, whose checks run in the app's run loop.
#include "darwin.h"

void swl_lists(void (*)(long));

static void finish(long bad) {
    if (bad) printf("lists: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("lists ok");
    exit(0);
}

int main(void) {
    swl_lists(finish);
    return 1;
}
