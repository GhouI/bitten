// Driver for calbehaviour.swift.
#include "darwin.h"

long swl_calbehaviour_all(void);

int main(void) {
    long bad = swl_calbehaviour_all();
    if (bad) printf("calbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift calendar behaviour ok");
    return 0;
}
