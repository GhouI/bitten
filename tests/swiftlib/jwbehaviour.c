// Driver for jwbehaviour.swift.
#include "darwin.h"

long swl_jwbehaviour_all(void);

int main(void) {
    long bad = swl_jwbehaviour_all();
    if (bad) printf("jwbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("jwbehaviour ok");
    return 0;
}
