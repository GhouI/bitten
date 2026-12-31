// Driver for quicklook.swift.
#include "darwin.h"

long swl_quicklook(void);

int main(void) {
    long bad = swl_quicklook();
    if (bad) printf("quicklook: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("quick look ok");
    return 0;
}
