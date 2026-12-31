// Driver for scenes.swift: the app ends itself, so the result is told on the way.
#include "darwin.h"

void swl_scenes(void (*)(long));

static void finish(long bad) {
    if (bad) printf("scenes: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("scenes ok");
}

int main(void) {
    swl_scenes(finish);
    return 0;
}
