// Driver for sfbehaviour.swift.
#include "darwin.h"

long swl_sfbehaviour_all(void);

int main(void) {
    long bad = swl_sfbehaviour_all();
    if (bad) printf("sfbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("String(format:) behaviour");
    return 0;
}
