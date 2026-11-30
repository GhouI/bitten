// Driver for vbbehaviour.swift.
#include "darwin.h"

long swl_vbbehaviour_all(void);

int main(void) {
    long bad = swl_vbbehaviour_all();
    if (bad) printf("vbbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift verbatim date behaviour ok");
    return 0;
}
