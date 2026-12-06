// Driver for regressions.swift.
#include "darwin.h"

long swl_regressions_all(void);

int main(void) {
    long bad = swl_regressions_all();
    CHECK(bad == 0);
    puts("swift regressions ok");
    return 0;
}
