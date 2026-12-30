// Driver for combineerasure.swift.
#include "darwin.h"

long swl_combineerasure_all(void);

int main(void) {
    long bad = swl_combineerasure_all();
    if (bad) printf("combineerasure: %ld failed checks\n", bad);
    CHECK(bad == 0);
    puts("swift combine erasure ok");
    return 0;
}
