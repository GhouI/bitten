// Driver for httpdate.swift.
#include "darwin.h"

long swl_httpdate_all(void);

int main(void) {
    long bad = swl_httpdate_all();
    if (bad) printf("httpdate: %ld mismatches\n", bad);
    CHECK(bad == 0);
    puts("httpdate: HTTP dates formatted and parsed per RFC 9110");
    return 0;
}
