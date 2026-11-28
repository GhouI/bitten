// Driver for procbehaviour.swift.
#include "darwin.h"

long swl_procbehaviour_all(void);

int main(void) {
    long bad = swl_procbehaviour_all();
    if (bad) printf("procbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift process behaviour ok");
    return 0;
}
