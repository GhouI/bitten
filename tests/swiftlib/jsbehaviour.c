// Driver for jsbehaviour.swift.
#include "darwin.h"

long swl_jsbehaviour_all(void);

int main(void) {
    long bad = swl_jsbehaviour_all();
    if (bad) printf("jsbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("jsbehaviour ok");
    return 0;
}
