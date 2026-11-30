// Driver for exemplar.swift.
#include "darwin.h"

long swl_exemplar_all(void);

int main(void) {
    long bad = swl_exemplar_all();
    if (bad) printf("exemplar: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("exemplar: exemplar characters by language");
    return 0;
}
