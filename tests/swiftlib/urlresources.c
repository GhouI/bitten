// Driver for urlresources.swift.
#include "darwin.h"

long swl_urlresources_all(void);

int main(void) {
    long bad = swl_urlresources_all();
    if (bad) printf("urlresources: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("urlresources ok");
    return 0;
}
