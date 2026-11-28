// Driver for dispbehaviour.swift.
#include "darwin.h"

long swl_dispbehaviour_all(void);

int main(void) {
    long bad = swl_dispbehaviour_all();
    if (bad) printf("dispbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift dispatch behaviour ok");
    return 0;
}
