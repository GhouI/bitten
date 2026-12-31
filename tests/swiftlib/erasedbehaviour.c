// Driver for erasedbehaviour.swift.
#include "darwin.h"

long swl_erasedbehaviour_all(void);

int main(void) {
    long bad = swl_erasedbehaviour_all();
    if (bad) printf("erasedbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift erased collections ok");
    return 0;
}
