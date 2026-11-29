// Driver for isbehaviour.swift.
#include "darwin.h"

long swl_isbehaviour_all(void);

int main(void) {
    long bad = swl_isbehaviour_all();
    if (bad) printf("isbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("isbehaviour ok");
    return 0;
}
