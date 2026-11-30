// Driver for lcbehaviour.swift.
#include "darwin.h"

long swl_lcbehaviour_all(void);

int main(void) {
    long bad = swl_lcbehaviour_all();
    if (bad) printf("lcbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift list compact behaviour ok");
    return 0;
}
