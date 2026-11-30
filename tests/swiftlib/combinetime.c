// Driver for combinetime.swift.
#include "darwin.h"

long swl_combinetime_all(void);

int main(void) {
    long bad = swl_combinetime_all();
    CHECK(bad == 0);
    puts("swift combine timing ok");
    return 0;
}
