// Driver for swiftuireg.swift (SwiftUI & Observation regression tests).
#include "darwin.h"

long swl_swiftuireg_all(void);

int main(void) {
    long bad = swl_swiftuireg_all();
    if (bad) printf("swiftuireg: %ld\n", bad);
    CHECK(bad == 0);
    puts("swiftui regressions ok");
    return 0;
}
