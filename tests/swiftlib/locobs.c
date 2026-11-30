// Driver for locobs.swift: start the cases' task, run the main queue.
#include "darwin.h"

void swl_locobs_start(void);
void dispatch_main(void) __attribute__((noreturn));

void swl_locobs_finish(long bad) {
    if (bad) printf("locobs: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("locobs: locale fields, zone names and Observations as natively");
    exit(0);
}

int main(void) {
    swl_locobs_start();
    dispatch_main();
}
