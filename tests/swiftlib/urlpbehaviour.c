// Driver for urlpbehaviour.swift.
#include "darwin.h"

long swl_urlpbehaviour_all(void);

int main(void) {
    long bad = swl_urlpbehaviour_all();
    if (bad) printf("urlpbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("URL path behaviour");
    return 0;
}
