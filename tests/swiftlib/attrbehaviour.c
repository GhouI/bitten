// Driver for attrbehaviour.swift.
#include "darwin.h"

long swl_attrbehaviour_all(void);

int main(void) {
    long bad = swl_attrbehaviour_all();
    if (bad) printf("attrbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift attributed string behaviour ok");
    return 0;
}
