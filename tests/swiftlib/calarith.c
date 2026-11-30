// Driver for calarith.swift.
#include "darwin.h"

long swl_calarith_all(void);

int main(void) {
    long bad = swl_calarith_all();
    if (bad) printf("calarith: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift calendar arithmetic ok");
    return 0;
}
