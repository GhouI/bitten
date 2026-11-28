// Driver for concbehaviour.swift: start the cases' task, run the main queue.
#include "darwin.h"

void swl_concbehaviour_start(void);
void dispatch_main(void) __attribute__((noreturn));

void swl_concbehaviour_finish(long bad) {
    if (bad) printf("concbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift concurrency behaviour ok");
    exit(0);
}

int main(void) {
    swl_concbehaviour_start();
    dispatch_main();
}
