/* Apple events written as text, and object specifiers. */
#include "darwin.h"

typedef short OSErr;
#pragma pack(push, 2)
typedef struct { uint32_t type; void *data; } AEDesc;
#pragma pack(pop)
typedef struct { uint32_t code, position; } AEBuildError;
OSErr AEBuildDesc(AEDesc *, AEBuildError *, const char *, ...);
OSErr AEBuildAppleEvent(uint32_t, uint32_t, uint32_t, const void *, long, short, int, AEDesc *, AEBuildError *, const char *, ...);
OSErr AEBuildParameters(AEDesc *, AEBuildError *, const char *, ...);
OSErr AEGetParamDesc(const AEDesc *, uint32_t, uint32_t, AEDesc *), AEGetAttributeDesc(const AEDesc *, uint32_t, uint32_t, AEDesc *);
OSErr AEGetParamPtr(const AEDesc *, uint32_t, uint32_t, uint32_t *, void *, long, long *);
OSErr AEGetNthPtr(const AEDesc *, long, uint32_t, uint32_t *, uint32_t *, void *, long, long *);
OSErr AECountItems(const AEDesc *, long *), AEDisposeDesc(AEDesc *), AECoerceDesc(const AEDesc *, uint32_t, AEDesc *), AEGetDescData(const AEDesc *, void *, long);
long AEGetDescDataSize(const AEDesc *);
OSErr CreateObjSpecifier(uint32_t, AEDesc *, uint32_t, AEDesc *, unsigned char, AEDesc *), CreateOffsetDescriptor(long, AEDesc *);
OSErr CreateCompDescriptor(uint32_t, AEDesc *, AEDesc *, unsigned char, AEDesc *), CreateRangeDescriptor(AEDesc *, AEDesc *, unsigned char, AEDesc *);

static int whole(const AEDesc *d) {
    int v = -1;
    AEGetDescData(d, &v, 4);
    return AEGetDescDataSize(d) == 4 ? v : -1;
}
static uint32_t code_at(const AEDesc *record, uint32_t key, uint32_t *type) {
    uint32_t v = 0;
    return AEGetParamPtr(record, key, '****', type, &v, 4, 0) ? 0 : v;
}

int main(void) {
    AEDesc d, e;
    AEBuildError why;
    char text[32] = "";
    long n;
    uint32_t type;
    CHECK(!AEBuildDesc(&d, 0, "42") && d.type == 'long' && whole(&d) == 42 && !AEDisposeDesc(&d));
    CHECK(!AEBuildDesc(&d, 0, " -7 ") && whole(&d) == -7 && !AEDisposeDesc(&d));
    CHECK(!AEBuildDesc(&d, 0, "yes") && d.type == 'enum' && whole(&d) == 'yes ' && !AEDisposeDesc(&d));
    CHECK(!AEBuildDesc(&d, 0, "type('abcd')") && d.type == 'type' && whole(&d) == 'abcd' && !AEDisposeDesc(&d));
    CHECK(!AEBuildDesc(&d, 0, "\u201chello\u201d") && d.type == 'TEXT' && AEGetDescDataSize(&d) == 5 && !AEDisposeDesc(&d));
    CHECK(!AEBuildDesc(&d, 0, "shor(5)") && d.type == 'shor' && AEGetDescDataSize(&d) == 2 && !AEDisposeDesc(&d));
    CHECK(!AEBuildDesc(&d, 0, "blob(\u00ab01 fF\u00bb)") && d.type == 'blob' && AEGetDescDataSize(&d) == 2);
    CHECK(!AEGetDescData(&d, text, 2) && text[0] == 1 && (uint8_t)text[1] == 0xff && !AEDisposeDesc(&d));
    CHECK(!AEBuildDesc(&d, 0, "null()") && d.type == 'null' && !AEDisposeDesc(&d));

    CHECK(!AEBuildDesc(&d, 0, "[1, TEXT(@), long(@), doub(@), data(@), type(@)]", "two", 3, 4.5, 3L, "xyz", 'file'));
    CHECK(d.type == 'list' && !AECountItems(&d, &n) && n == 6);
    CHECK(!AEGetNthPtr(&d, 2, 'TEXT', 0, 0, text, 31, &n) && n == 3 && !memcmp(text, "two", 3));
    int three = 0;
    double half = 0;
    CHECK(!AEGetNthPtr(&d, 3, 'long', 0, 0, &three, 4, 0) && three == 3 && !AEGetNthPtr(&d, 4, 'doub', 0, 0, &half, 8, 0) && half == 4.5);
    CHECK(!AEGetNthPtr(&d, 5, 'data', 0, &type, text, 31, &n) && type == 'data' && n == 3 && !memcmp(text, "xyz", 3));
    CHECK(!AEBuildDesc(&e, 0, "{all:@}", &d) && !AEDisposeDesc(&d) && !AEGetParamDesc(&e, 'all ', '****', &d) && d.type == 'list');
    AEDisposeDesc(&d);
    AEDisposeDesc(&e);

    /* An object specifier is a record by another name. */
    CHECK(!AEBuildDesc(&d, 0, "'obj '{want:type(cwin), form:indx, seld:long(@), from:null()}", 1) && d.type == 'obj ');
    CHECK(code_at(&d, 'want', &type) == 'cwin' && type == 'type' && code_at(&d, 'form', &type) == 'indx' && type == 'enum' && code_at(&d, 'seld', 0) == 1);
    CHECK(!AECoerceDesc(&d, 'reco', &e) && e.type == 'reco' && code_at(&e, 'want', 0) == 'cwin' && !AEDisposeDesc(&e));
    AEDesc key, made;
    CHECK(!AEBuildDesc(&key, 0, "type(pnam)") && !CreateObjSpecifier('prop', &d, 'prop', &key, 1, &made) && made.type == 'obj ');
    CHECK(d.type == 'null' && !d.data && key.type == 'null'); /* disposed of */
    CHECK(code_at(&made, 'want', 0) == 'prop' && code_at(&made, 'seld', 0) == 'pnam' && !AEGetParamDesc(&made, 'from', 'obj ', &d) && code_at(&d, 'want', 0) == 'cwin');
    CHECK(!CreateOffsetDescriptor(9, &key) && whole(&key) == 9 && !CreateCompDescriptor('=   ', &made, &key, 0, &e));
    CHECK(e.type == 'cmpd' && code_at(&e, 'relo', 0) == '=   ' && code_at(&e, 'obj2', 0) == 9 && made.type == 'obj ');
    AEDisposeDesc(&e);
    CHECK(!CreateRangeDescriptor(&d, &made, 1, &e) && e.type == 'rang' && !AEDisposeDesc(&e));

    CHECK(!AEBuildAppleEvent('core', 'getd', 'bund', "a.b", 3, -1, 0, &d, &why, "'----':\"x\", ~kind:utxt(@), num:7", 4L, "h\0i\0") && !why.code);
    CHECK(d.type == 'aevt' && !AEGetParamPtr(&d, '----', 'TEXT', 0, text, 31, &n) && n == 1 && text[0] == 'x' && code_at(&d, 'num ', 0) == 7);
    CHECK(!AEGetParamPtr(&d, 'kind', 'TEXT', 0, text, 31, &n) && n == 2 && !memcmp(text, "hi", 2));
    CHECK(!AEGetAttributeDesc(&d, 'optk', 'list', &e) && !AECountItems(&e, &n) && n == 1 && !AEDisposeDesc(&e));
    CHECK(!AEBuildParameters(&d, 0, "more:long(@)", 8) && code_at(&d, 'more', 0) == 8 && !AEDisposeDesc(&d));
    CHECK(!AEBuildAppleEvent('core', 'getd', 'bund', "a.b", 3, -1, 0, &d, &why, "") && !AEDisposeDesc(&d));

    CHECK(AEBuildDesc(&d, &why, "[1, 2") == -1740 && why.code == 14 && why.position == 5);
    CHECK(AEBuildDesc(&d, &why, "{a 1}") == -1740 && why.code == 17);
    CHECK(AEBuildDesc(&d, &why, "1 2") == -1740 && why.code == 3);
    CHECK(AEBuildDesc(&d, &why, "x(\u00ab0\u00bb)") == -1740 && why.code == 7);
    CHECK(AEBuildDesc(&d, &why, "\"open") == -1740 && why.code == 10);
    CHECK(AEBuildDesc(&d, &why, "") == -1740 && why.code == 2);
    puts("ae build ok");
    return 0;
}
