// Driver for dffields.swift.
#include "darwin.h"

long swl_dffields_all(void);

int main(void) {
    long bad = swl_dffields_all();
    if (bad) printf("dffields: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("dffields: quarter, week and fraction fields as natively");
    return 0;
}
