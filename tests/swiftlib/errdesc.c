// Driver for errdesc.swift.
#include "darwin.h"

long swl_errdesc_all(void);

int main(void) {
    long bad = swl_errdesc_all();
    if (bad) printf("errdesc: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("Error descriptions");
    return 0;
}
