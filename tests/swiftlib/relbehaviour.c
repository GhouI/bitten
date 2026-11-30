// Driver for relbehaviour.swift.
#include "darwin.h"

long swl_relbehaviour_all(void);

int main(void) {
    long bad = swl_relbehaviour_all();
    if (bad) printf("relbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift duration format behaviour ok");
    return 0;
}
