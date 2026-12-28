/* POSIX rand48 family (caller-seeded and global-state helpers). */
#include "darwin.h"

double drand48(void);
double erand48(unsigned short[3]);
long lrand48(void);
long nrand48(unsigned short[3]);
long jrand48(unsigned short[3]);
long mrand48(void);
unsigned short *seed48(unsigned short[3]);
void srand48(long);
void lcong48(unsigned short[7]);

int main(void) {
    unsigned short seed[] = {0xbcde, 0x789a, 0x3456};
    CHECK(erand48(seed) == 0x7f10039de91p-48);
    CHECK(seed[0] == 0xde91 && seed[1] == 0x0039 && seed[2] == 0x07f1);

    CHECK(jrand48(seed) == -1526660538L);
    CHECK(seed[0] == 0x09c8 && seed[1] == 0x0246 && seed[2] == 0xa501);

    CHECK(nrand48(seed) == 397847677L);
    CHECK(seed[0] == 0xda33 && seed[1] == 0x58fb && seed[2] == 0x2f6d);

    /* seed48 + mrand48 must match jrand48 from the same state. */
    unsigned short state[] = {0xde91, 0x0039, 0x07f1};
    unsigned short *prev = seed48(state);
    CHECK(prev != 0);
    CHECK(mrand48() == -1526660538L);

    /* srand48 sets X_0 = (seed << 16) | 0x330E. */
    srand48(0x12345678L);
    unsigned short mirror[] = {0x330e, 0x5678, 0x1234};
    CHECK(drand48() == erand48(mirror));
    CHECK(lrand48() == nrand48(mirror));

    /* lcong48: X_{n+1} = (1 * 0xffff + 1) = 0x10000 -> top 32 bits == 1. */
    unsigned short param[7] = {0xffff, 0x0000, 0x0000, 0x0001, 0x0000, 0x0000, 0x0001};
    lcong48(param);
    CHECK(mrand48() == 1L);

    puts("rand48 ok");
    return 0;
}
