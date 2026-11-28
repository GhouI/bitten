// Driver for collbehaviour.swift.
#include "darwin.h"

long swl_collbehaviour_all(void);

int main(void) {
    long bad = swl_collbehaviour_all();
    if (bad) printf("collbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift collection behaviour ok");
    return 0;
}
