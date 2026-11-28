// Driver for dumpbehaviour.swift.
#include "darwin.h"

long swl_dumpbehaviour_all(void);

int main(void) {
    long bad = swl_dumpbehaviour_all();
    if (bad) printf("dumpbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift dump behaviour ok");
    return 0;
}
