// Driver for obsbehaviour.swift.
#include "darwin.h"

long swl_obsbehaviour_all(void);

int main(void) {
    long bad = swl_obsbehaviour_all();
    if (bad) printf("obsbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift observation behaviour ok");
    return 0;
}
