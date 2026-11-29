// Driver for jpbehaviour.swift.
#include "darwin.h"

long swl_jpbehaviour_all(void);

int main(void) {
    long bad = swl_jpbehaviour_all();
    if (bad) printf("jpbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("jpbehaviour ok");
    return 0;
}
