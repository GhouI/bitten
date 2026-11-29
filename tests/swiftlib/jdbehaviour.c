// Driver for jdbehaviour.swift.
#include "darwin.h"

long swl_jdbehaviour_all(void);

int main(void) {
    long bad = swl_jdbehaviour_all();
    if (bad) printf("jdbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("jdbehaviour ok");
    return 0;
}
