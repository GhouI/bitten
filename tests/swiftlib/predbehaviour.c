// Driver for predbehaviour.swift.
#include "darwin.h"

long swl_predbehaviour_all(void);

int main(void) {
    long bad = swl_predbehaviour_all();
    if (bad) printf("predbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift predicate behaviour ok");
    return 0;
}
