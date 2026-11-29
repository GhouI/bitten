// Driver for uibehaviour.swift.
#include "darwin.h"

long swl_uibehaviour_all(void);

int main(void) {
    long bad = swl_uibehaviour_all();
    if (bad) printf("uibehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("uibehaviour ok");
    return 0;
}
