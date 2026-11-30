// Driver for dfbehaviour.swift.
#include "darwin.h"

long swl_dfbehaviour_all(void);

int main(void) {
    long bad = swl_dfbehaviour_all();
    if (bad) printf("dfbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift formatter classes behaviour ok");
    return 0;
}
