#include "darwin.h"

int atexit(void (*)(void));
int atexit_b(void (^)(void));
void _exit(int) __attribute__((noreturn));

static int value;
static void verify(void) {
    if (value != 42) {
        puts("atexit block did not run with its captured value");
        _exit(1);
    }
    puts("atexit block ok");
}

static void register_handlers(int captured) {
    CHECK(atexit(verify) == 0);
    CHECK(atexit_b(^{ value = captured; }) == 0);
}

int main(void) {
    register_handlers(42);
    return 0;
}
