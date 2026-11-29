// Driver for umbehaviour.swift.
#include "darwin.h"

long swl_umbehaviour_all(void);

int main(void) {
    long bad = swl_umbehaviour_all();
    if (bad) printf("umbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("umbehaviour ok");
    return 0;
}
