// Driver for unibehaviour.swift.
#include "darwin.h"

long swl_unibehaviour_all(void);

int main(void) {
    long bad = swl_unibehaviour_all();
    if (bad) printf("unibehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift unicode behaviour ok");
    return 0;
}
