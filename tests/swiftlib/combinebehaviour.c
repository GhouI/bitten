// Driver for combinebehaviour.swift.
#include "darwin.h"

long swl_combinebehaviour_all(void);

int main(void) {
    long bad = swl_combinebehaviour_all();
    if (bad) printf("combinebehaviour: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("swift combine behaviour ok");
    return 0;
}
