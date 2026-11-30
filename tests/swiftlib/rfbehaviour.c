// Driver for rfbehaviour.swift.
#include "darwin.h"

long swl_rfbehaviour_all(void);

int main(void) {
    long bad = swl_rfbehaviour_all();
    if (bad) printf("rfbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift relative date behaviour ok");
    return 0;
}
