// Driver for dcbehaviour.swift.
#include "darwin.h"

long swl_dcbehaviour_all(void);

int main(void) {
    long bad = swl_dcbehaviour_all();
    if (bad) printf("dcbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift decimal format behaviour ok");
    return 0;
}
