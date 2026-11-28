// Driver for databehaviour.swift.
#include "darwin.h"

long swl_databehaviour_all(void);

int main(void) {
    long bad = swl_databehaviour_all();
    if (bad) printf("databehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift data and URL behaviour ok");
    return 0;
}
