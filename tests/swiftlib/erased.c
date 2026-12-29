// Driver for erased.swift.
#include "darwin.h"

long swl_erased_sequences(void), swl_erased_codes(void), swl_erased_lines(void);
int pipe(int *), dup2(int, int), close(int);
ssize_t write(int, const void *, size_t);

int main(void) {
    static const char input[] = "one\n\ntwo\r\nthr\xc3\xa9" "e\r\nlast";
    int ends[2];
    CHECK(!pipe(ends) && write(ends[1], input, sizeof input - 1) == sizeof input - 1 && dup2(ends[0], 0) == 0);
    close(ends[0]);
    close(ends[1]);
    long bad = swl_erased_sequences() | swl_erased_codes() << 8 | swl_erased_lines() << 16;
    if (bad) printf("failed checks %#lx\n", bad);
    CHECK(!bad);
    puts("swift erased sequences ok");
    return 0;
}
