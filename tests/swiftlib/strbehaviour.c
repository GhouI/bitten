// Driver for strbehaviour.swift.
#include "darwin.h"

long swl_strbehaviour_all(void);

int main(void) {
    long bad = swl_strbehaviour_all();
    if (bad) printf("strbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("String search behaviour");
    return 0;
}
