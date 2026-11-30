// Driver for fmmisc.swift.
#include "darwin.h"

long swl_fmmisc_all(void);

int main(void) {
    long bad = swl_fmmisc_all();
    if (bad) printf("fmmisc: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("fmmisc: file manager and string helpers as natively");
    return 0;
}
