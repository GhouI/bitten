// Driver for ivbehaviour.swift.
#include "darwin.h"

long swl_ivbehaviour_all(void);

int main(void) {
    long bad = swl_ivbehaviour_all();
    if (bad) printf("ivbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift date interval behaviour ok");
    return 0;
}
