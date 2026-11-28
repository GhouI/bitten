// Driver for locbehaviour.swift.
#include "darwin.h"

long swl_locbehaviour_all(void);

int main(void) {
    long bad = swl_locbehaviour_all();
    if (bad) printf("locbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift locale behaviour ok");
    return 0;
}
