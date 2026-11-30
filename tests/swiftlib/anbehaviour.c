// Driver for anbehaviour.swift.
#include "darwin.h"

long swl_anbehaviour_all(void);

int main(void) {
    long bad = swl_anbehaviour_all();
    if (bad) printf("anbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift anchored relative behaviour ok");
    return 0;
}
