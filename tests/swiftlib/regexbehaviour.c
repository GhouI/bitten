// Driver for regexbehaviour.swift.
#include "darwin.h"

long swl_regexbehaviour_all(void);

int main(void) {
    long bad = swl_regexbehaviour_all();
    if (bad) printf("regexbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift regex behaviour ok");
    return 0;
}
