// Driver for codbehaviour.swift.
#include "darwin.h"

long swl_codbehaviour_all(void);

int main(void) {
    long bad = swl_codbehaviour_all();
    if (bad) printf("codbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("swift codable behaviour ok");
    return 0;
}
