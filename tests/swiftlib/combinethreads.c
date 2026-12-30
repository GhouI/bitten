// Driver for combinethreads.swift.
#include "darwin.h"

long swl_combinethreads_all(void);

int main(void) {
    long bad = swl_combinethreads_all();
    CHECK(bad == 0);
    puts("swift combine threads ok");
    return 0;
}
