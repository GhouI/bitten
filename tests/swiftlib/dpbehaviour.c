// Driver for dpbehaviour.swift.
#include "darwin.h"

long swl_dpbehaviour_all(void);

int main(void) {
    long bad = swl_dpbehaviour_all();
    if (bad) printf("dpbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift date parse behaviour ok");
    return 0;
}
