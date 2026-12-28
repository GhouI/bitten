/* Locales made from the global one, from NULL and from a base the caller
 * keeps and frees. */
#include "darwin.h"
typedef struct _xlocale *locale_t;
extern locale_t newlocale(int mask, const char *name, locale_t base), duplocale(locale_t), uselocale(locale_t);
extern int freelocale(locale_t);
extern double strtod_l(const char *, char **, locale_t);
#define GLOBAL ((locale_t)-1)
#define NUMERIC (1 << 4)
#define CHECK(x) do { if (!(x)) { printf("FAIL %d: %s\n", __LINE__, #x); return 1; } } while (0)

int main(void) {
    locale_t before = uselocale(NULL);
    CHECK(before == GLOBAL);
    locale_t numbers = newlocale(NUMERIC, "C", before);
    CHECK(numbers && numbers != GLOBAL);
    uselocale(numbers);
    CHECK(strtod_l("1.5", NULL, numbers) == 1.5);
    uselocale(before);
    CHECK(uselocale(NULL) == GLOBAL);

    locale_t second = newlocale(NUMERIC, "C", numbers);
    CHECK(second && second != numbers);
    CHECK(freelocale(numbers) == 0);
    CHECK(strtod_l("2.5", NULL, second) == 2.5);
    CHECK(freelocale(second) == 0);

    locale_t c = duplocale(NULL), global = duplocale(GLOBAL);
    CHECK(c && global && global != GLOBAL);
    freelocale(c);
    freelocale(global);
    freelocale(GLOBAL);
    puts("newlocale: ok");
    return 0;
}
