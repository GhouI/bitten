// Driver for formats.swift.
#include "darwin.h"

long swl_formats_all(void);

int main(void) {
    long bad = swl_formats_all();
    if (bad) printf("formats: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift formats ok");
    return 0;
}
