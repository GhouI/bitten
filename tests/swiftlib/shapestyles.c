// Driver for shapestyles.swift.
#include "darwin.h"

long swl_shapestyles(void);

int main(void) {
    long bad = swl_shapestyles();
    if (bad) printf("shapestyles: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("shape styles ok");
    return 0;
}
