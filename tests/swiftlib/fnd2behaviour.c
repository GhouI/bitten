// Driver for fnd2behaviour.swift.
#include "darwin.h"

long swl_fnd2behaviour_all(void);

int main(void) {
    long bad = swl_fnd2behaviour_all();
    if (bad) printf("fnd2behaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("foundation values ok");
    return 0;
}
