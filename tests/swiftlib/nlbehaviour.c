// Driver for nlbehaviour.swift.
#include "darwin.h"

long swl_nlbehaviour_all(void);

int main(void) {
    long bad = swl_nlbehaviour_all();
    if (bad) printf("nlbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift number locales behaviour ok");
    return 0;
}
