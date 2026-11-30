// Driver for combinemore.swift.
#include "darwin.h"

long swl_combinemore_all(void);

int main(void) {
    long bad = swl_combinemore_all();
    CHECK(bad == 0);
    puts("swift combine more operators ok");
    return 0;
}
