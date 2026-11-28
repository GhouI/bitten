// Driver for listformatter.swift.
#include "darwin.h"

long swl_listformatter_all(void);

int main(void) {
    long bad = swl_listformatter_all();
    if (bad) printf("listformatter: failed checks %#lx\n", bad);
    CHECK(bad == 0);
    puts("swift list formatter ok");
    return 0;
}
