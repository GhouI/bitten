// Driver for bridging.swift.
#include "darwin.h"

long swl_bridging_all(void);

int main(void) {
    CHECK(swl_bridging_all() == 0);
    puts("bridging: value types to and from their Objective-C classes");
    return 0;
}
