// Driver for pncomp.swift.
#include "darwin.h"

long swl_pncomp_all(void);

int main(void) {
    long bad = swl_pncomp_all();
    if (bad) printf("pncomp: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("pncomp: person names as Apple documents them");
    return 0;
}
