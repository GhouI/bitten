// Driver for cmpbehaviour.swift.
#include "darwin.h"

long swl_cmpbehaviour_all(void);

int main(void) {
    long bad = swl_cmpbehaviour_all();
    if (bad) printf("cmpbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift comparator behaviour ok");
    return 0;
}
