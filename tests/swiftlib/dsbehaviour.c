// Driver for dsbehaviour.swift.
#include "darwin.h"

long swl_dsbehaviour_all(void);

int main(void) {
    long bad = swl_dsbehaviour_all();
    if (bad) printf("dsbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift date style locales behaviour ok");
    return 0;
}
