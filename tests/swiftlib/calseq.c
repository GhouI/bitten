// Driver for calseq.swift.
#include "darwin.h"

long swl_calseq_all(void);

int main(void) {
    long bad = swl_calseq_all();
    if (bad) printf("calseq: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("calseq: weekends and date sequences as natively");
    return 0;
}
