/* VLC playback uses libm's float-to-long-long rounding. */
#include "darwin.h"
long long llroundf(float);
long long llrint(double);
long long llrintf(float);
float nanf(const char *);

int main(void) {
    CHECK(llroundf(2.5f) == 3 && llroundf(-2.5f) == -3 && llroundf(-1.25f) == -1);
    CHECK(llroundf(33554432.0f) == 33554432LL);
    CHECK(llrint(2.5) == 2 && llrint(-3.5) == -4 && llrintf(2.5f) == 2);
    volatile float nan = nanf("");
    CHECK(nan != nan);
    return 0;
}
