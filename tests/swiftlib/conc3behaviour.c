// Driver for conc3behaviour.swift: start the cases' task, run the main queue.
#include "darwin.h"

void swl_conc3behaviour_start(void);
void dispatch_main(void) __attribute__((noreturn));

void swl_conc3behaviour_finish(long bad) {
    if (bad) printf("conc3behaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift concurrency 3 behaviour ok");
    exit(0);
}

int main(void) {
    swl_conc3behaviour_start();
    dispatch_main();
}
