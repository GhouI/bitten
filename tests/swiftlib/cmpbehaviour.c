// Driver for cmpbehaviour.swift.
#include "darwin.h"

long swl_cmpbehaviour_all(void);
/* Foundation.SortOrder.hashValue. The enum is frozen, so a program passes the
 * case itself (0 is forward), not the address of one. */
long sort_order_hash(long order) __asm__("_$s10Foundation9SortOrderO9hashValueSivg");

int main(void) {
    long bad = swl_cmpbehaviour_all();
    if (bad) printf("cmpbehaviour: %ld mismatches\n", bad);
    CHECK(bad == 0);
    CHECK(sort_order_hash(0) == sort_order_hash(0));
    CHECK(sort_order_hash(0) != sort_order_hash(1));
    puts("swift comparator behaviour ok");
    return 0;
}
