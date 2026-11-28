// Driver for langbehaviour.swift.
#include "darwin.h"

long swl_langbehaviour_all(void);

int main(void) {
    long bad = swl_langbehaviour_all();
    if (bad) printf("langbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift language behaviour ok");
    return 0;
}
