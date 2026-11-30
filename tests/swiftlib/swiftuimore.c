// Driver for swiftuimore.swift.
#include "darwin.h"

long swl_swiftuimore_all(void);

int main(void) {
    long bad = swl_swiftuimore_all();
    if (bad) printf("swiftuimore: %ld\n", bad);
    CHECK(bad == 0);
    puts("swiftui more views ok");
    return 0;
}
