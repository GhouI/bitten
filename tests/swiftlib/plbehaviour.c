// Driver for plbehaviour.swift.
#include "darwin.h"

long swl_plbehaviour_all(void);

int main(void) {
    long bad = swl_plbehaviour_all();
    if (bad) printf("plbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("plbehaviour ok");
    return 0;
}
