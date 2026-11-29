// Driver for urlcbehaviour.swift.
#include "darwin.h"

long swl_urlcbehaviour_all(void);

int main(void) {
    long bad = swl_urlcbehaviour_all();
    if (bad) printf("urlcbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("URLComponents behaviour");
    return 0;
}
