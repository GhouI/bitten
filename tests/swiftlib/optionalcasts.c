// Driver for optionalcasts.swift.
#include "darwin.h"

long swl_optionalcasts_all(void);

int main(void) {
    long bad = swl_optionalcasts_all();
    if (bad) printf("optionalcasts: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("optionalcasts ok");
    return 0;
}
