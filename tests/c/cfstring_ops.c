/* CoreFoundation string searching, trimming, case, normalization, splitting. */
#include "darwin.h"

typedef long CFIndex;
typedef struct { CFIndex location, length; } CFRange;
typedef const void *CFRef;
enum { UTF8 = 0x08000100 };

CFRef CFStringCreateWithCString(CFRef, const char *, unsigned);
CFRef CFStringCreateMutableCopy(CFRef, CFIndex, CFRef);
CFRef CFStringCreateWithSubstring(CFRef, CFRef, CFRange);
CFRef CFStringCreateArrayBySeparatingStrings(CFRef, CFRef, CFRef);
CFRef CFStringCreateByCombiningStrings(CFRef, CFRef, CFRef);
CFIndex CFArrayGetCount(CFRef);
CFRef CFArrayGetValueAtIndex(CFRef, CFIndex);
unsigned char CFStringGetCString(CFRef, char *, CFIndex, unsigned);
CFIndex CFStringGetLength(CFRef);
CFRange CFStringFind(CFRef, CFRef, unsigned long);
CFIndex CFStringCompare(CFRef, CFRef, unsigned long);
unsigned char CFStringFindWithOptions(CFRef, CFRef, CFRange, unsigned long, CFRange *);
CFIndex CFStringFindAndReplace(CFRef, CFRef, CFRef, CFRange, unsigned long);
CFIndex CFStringCompareWithOptions(CFRef, CFRef, CFRange, unsigned long);
void CFStringInsert(CFRef, CFIndex, CFRef);
void CFStringTrim(CFRef, CFRef);
void CFStringTrimWhitespace(CFRef);
void CFStringPad(CFRef, CFRef, CFIndex, CFIndex);
void CFStringLowercase(CFRef, CFRef);
void CFStringUppercase(CFRef, CFRef);
void CFStringCapitalize(CFRef, CFRef);
void CFStringNormalize(CFRef, CFIndex);
void CFStringFold(CFRef, unsigned long, CFRef);
int CFStringGetIntValue(CFRef);
double CFStringGetDoubleValue(CFRef);
void CFRelease(CFRef);
CFRef CFStringCreateWithFormat(CFRef, CFRef, CFRef, ...);
CFIndex CFStringGetBytes(CFRef, CFRange, unsigned, unsigned char, unsigned char, unsigned char *, CFIndex, CFIndex *);

static CFRef str(const char *s) { return CFStringCreateWithCString(0, s, UTF8); }
static CFRef mut(const char *s) {
    CFRef a = str(s), m = CFStringCreateMutableCopy(0, 0, a);
    CFRelease(a);
    return m;
}
static int is(CFRef s, const char *want) {
    char got[256] = "";
    if (!CFStringGetCString(s, got, sizeof got, UTF8) || strcmp(got, want)) {
        printf("got \"%s\", want \"%s\"\n", got, want);
        return 0;
    }
    return 1;
}
static int at(CFRange r, CFIndex location, CFIndex length) {
    if (r.location != location || r.length != length) printf("got {%ld, %ld}\n", r.location, r.length);
    return r.location == location && r.length == length;
}

int main(void) {
    CFRange r;
    CFRef hay = str("one two One two"), two = str("two"), one = str("ONE"), empty = str("");
    CHECK(at(CFStringFind(hay, two, 0), 4, 3));
    CHECK(at(CFStringFind(hay, two, 4), 12, 3));      /* backwards */
    CHECK(CFStringFind(hay, one, 0).location == -1);
    CHECK(at(CFStringFind(hay, one, 1), 0, 3));       /* case insensitive */
    CHECK(at(CFStringFind(hay, one, 1 | 4), 8, 3));
    CHECK(CFStringFind(hay, two, 8).location == -1);  /* anchored at the start */
    CHECK(at(CFStringFind(hay, two, 8 | 4), 12, 3));  /* anchored at the end */
    CHECK(CFStringFind(hay, empty, 0).location == -1);
    CHECK(CFStringFindWithOptions(hay, two, (CFRange){5, 10}, 0, &r) && at(r, 12, 3));
    CHECK(!CFStringFindWithOptions(hay, two, (CFRange){5, 9}, 0, &r));

    /* An accent written apart is found by the joined letter, and measured in the original. */
    CFRef apart = str("xe\xcc\x81y"), joined = str("\xc3\xa9"), plain = str("e");
    CHECK(at(CFStringFind(apart, joined, 16), 1, 2));
    CHECK(at(CFStringFind(joined, plain, 128), 0, 1));

    CFRef m = mut("a-b-c");
    CFRef dash = str("-"), plus = str("++");
    CHECK(CFStringFindAndReplace(m, dash, plus, (CFRange){0, 5}, 0) == 2 && is(m, "a++b++c"));
    CFStringInsert(m, 1, dash);
    CHECK(is(m, "a-++b++c"));
    CFRelease(m);

    CFRef s2 = str("file2"), s10 = str("file10"), up = str("FILE2");
    CHECK(CFStringCompareWithOptions(s2, s10, (CFRange){0, 5}, 0) == 1);
    CHECK(CFStringCompareWithOptions(s2, s10, (CFRange){0, 5}, 64) == -1);
    CHECK(CFStringCompareWithOptions(s2, up, (CFRange){0, 5}, 1) == 0);

    m = mut(" \t\xc2\xa0padded \n");
    CFStringTrimWhitespace(m);
    CHECK(is(m, "padded"));
    CFStringPad(m, dash, 8, 0);
    CHECK(is(m, "padded--"));
    CFStringTrim(m, dash);
    CHECK(is(m, "padded"));
    CFStringPad(m, 0, 3, 0);
    CHECK(is(m, "pad"));
    CFRelease(m);

    m = mut("stra\xc3\x9f" "e \xc3\xa9t\xc3\xa9 \xce\xa9 \xd0\x96 don't");
    CFStringUppercase(m, 0);
    CHECK(is(m, "STRASSE \xc3\x89T\xc3\x89 \xce\xa9 \xd0\x96 DON'T"));
    CFStringLowercase(m, 0);
    CHECK(is(m, "strasse \xc3\xa9t\xc3\xa9 \xcf\x89 \xd0\xb6 don't"));
    CFStringCapitalize(m, 0);
    CHECK(is(m, "Strasse \xc3\x89t\xc3\xa9 \xce\xa9 \xd0\x96 Don't"));
    CFRelease(m);

    m = mut("\xc3\xa9\xea\xb0\x81\xef\xac\x81"); /* e acute, a Hangul syllable, the fi ligature */
    CFStringNormalize(m, 0);
    CHECK(CFStringGetLength(m) == 6 && is(m, "e\xcc\x81\xe1\x84\x80\xe1\x85\xa1\xe1\x86\xa8\xef\xac\x81"));
    CFStringNormalize(m, 2);
    CHECK(CFStringGetLength(m) == 3 && is(m, "\xc3\xa9\xea\xb0\x81\xef\xac\x81"));
    CFStringNormalize(m, 3);
    CHECK(is(m, "\xc3\xa9\xea\xb0\x81" "fi"));
    CFRelease(m);
    m = mut("q\xcc\x87\xcc\xa3"); /* marks out of order: dot above, dot below */
    CFStringNormalize(m, 2);
    CHECK(is(m, "q\xcc\xa3\xcc\x87"));
    CFRelease(m);
    m = mut("\xc3\x89t\xc3\xa9");
    CFStringFold(m, 1 | 128, 0);
    CHECK(is(m, "ete"));
    CFRelease(m);

    CFRef list = str("a,b,,c"), comma = str(","), parts = CFStringCreateArrayBySeparatingStrings(0, list, comma);
    CHECK(CFArrayGetCount(parts) == 4);
    CHECK(is(CFArrayGetValueAtIndex(parts, 0), "a") && is(CFArrayGetValueAtIndex(parts, 2), "") && is(CFArrayGetValueAtIndex(parts, 3), "c"));
    CFRef back = CFStringCreateByCombiningStrings(0, parts, dash);
    CHECK(is(back, "a-b--c"));
    CFRef sub = CFStringCreateWithSubstring(0, hay, (CFRange){4, 7});
    CHECK(is(sub, "two One"));

    CFRef n = str("  -42abc"), d = str("3.25e2x");
    CHECK(CFStringGetIntValue(n) == -42 && CFStringGetDoubleValue(d) == 325.0);
    CFRef marks = str("q\xcc\x87\xcc\xa3y"), below = str("\xcc\xa3");
    CFRange f = CFStringFind(marks, below, 16);
    CHECK(f.location == 2 && f.length == 1);
    CFRef street = str("Stra\xc3\x9f" "e"), shout = str("STRASSE"), s1 = str("s");
    f = CFStringFind(street, shout, 1);
    CHECK(f.location == 0 && f.length == 6);
    CHECK(CFStringFind(street, s1, 1).location == 0 && CFStringFind(street, s1, 1 | 4).location == 0);
    CFRef odos = str("\xce\x9f\xce\x94\xce\x9f\xce\xa3"), low = str("\xce\xbf\xce\xb4\xce\xbf\xcf\x82");
    CHECK(CFStringFind(odos, low, 1).length == 4);
    CFRef dotted = str("\xc4\xb0"), i = str("i"), spelled = str("i\xcc\x87");
    CHECK(CFStringCompare(dotted, i, 1) != 0 && CFStringCompare(dotted, spelled, 1) == 0);
    CFRef accent = str("e\xcc\x81t"), e = str("e");
    CHECK(CFStringFind(accent, e, 128).length == 2);
    m = mut("");
    CFRef emoji = str("\xf0\x9f\x98\x80");
    CFStringPad(m, emoji, 4, 0);
    CHECK(is(m, "\xf0\x9f\x98\x80\xf0\x9f\x98\x80"));
    CFRelease(m);
    unsigned char wide[16];
    CFIndex used = 0;
    CHECK(CFStringGetBytes(e, (CFRange){0, 1}, 0x0c000100, 0, 1, wide, 16, &used) == 1 && used == 8);
    CHECK(!memcmp(wide, "\xff\xfe\0\0e\0\0\0", 8));

    /* Formatting, in a program that links CoreFoundation alone. */
    CFRef format = str("%d of %@, %s"), made = CFStringCreateWithFormat(0, 0, format, 7, shout, "x");
    CHECK(is(made, "7 of STRASSE, x"));
    puts("cfstring ops: ok");
    return 0;
}
