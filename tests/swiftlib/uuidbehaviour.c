// Driver for uuidbehaviour.swift.
#include "darwin.h"

long swl_uuidbehaviour_all(void);

int main(void) {
    long bad = swl_uuidbehaviour_all();
    if (bad) printf("uuidbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("UUID and date coding behaviour");
    return 0;
}
