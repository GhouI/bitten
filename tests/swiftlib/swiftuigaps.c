// Driver for swiftuigaps.swift.
#include "darwin.h"

long swl_swiftuigaps_all(void);

int main(void) {
    long bad = swl_swiftuigaps_all();
    if (bad) printf("failed checks %#lx\n", bad);
    CHECK(!bad);
    puts("swiftui environment objects, tasks and splits ok");
    return 0;
}
