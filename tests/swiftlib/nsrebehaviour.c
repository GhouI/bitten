// Driver for nsrebehaviour.swift.
#include "darwin.h"

long swl_nsrebehaviour_all(void);

int main(void) {
    long bad = swl_nsrebehaviour_all();
    if (bad) printf("nsrebehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift NSRegularExpression behaviour ok");
    return 0;
}
