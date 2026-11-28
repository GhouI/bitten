// Driver for numbehaviour.swift.
#include "darwin.h"

long swl_numbehaviour_all(void);

int main(void) {
    long bad = swl_numbehaviour_all();
    if (bad) printf("numbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift numeric behaviour ok");
    return 0;
}
