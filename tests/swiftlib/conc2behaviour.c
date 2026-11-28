// Driver for conc2behaviour.swift: start the cases' task, run the main queue.
#include "darwin.h"

void swl_conc2behaviour_start(void);
void dispatch_main(void) __attribute__((noreturn));

void swl_conc2behaviour_finish(long bad) {
    if (bad) printf("conc2behaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift concurrency 2 behaviour ok");
    exit(0);
}

int main(void) {
    swl_conc2behaviour_start();
    dispatch_main();
}
