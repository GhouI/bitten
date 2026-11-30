// Driver for dnbehaviour.swift.
#include "darwin.h"

long swl_dnbehaviour_all(void);

int main(void) {
    long bad = swl_dnbehaviour_all();
    if (bad) printf("dnbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("dnbehaviour: display names as natively");
    return 0;
}
