#include "darwin.h"

void sort_int(int *, int *, void *) __asm__("__ZNSt3__16__sortIRNS_6__lessIiiEEPiEEvT0_S5_T_");

int main(void) {
    int sample[] = {2147483647, 42, 0, -3, -2147483647 - 1, 42};
    const int sorted[] = {-2147483647 - 1, -3, 0, 42, 42, 2147483647};
    sort_int(sample, sample + 6, NULL);
    CHECK(!memcmp(sample, sorted, sizeof sample));
    sort_int(sample, sample, NULL);
    CHECK(!memcmp(sample, sorted, sizeof sample));
    puts("libc++ signed integer sort ok");
    return 0;
}
