#include "objc.h"

struct method_description { SEL name; const char *types; };
extern struct method_description *protocol_copyMethodDescriptionList(Protocol *, BOOL, BOOL, unsigned *);
extern const char *sel_getName(SEL);

@protocol BNListParent
- (int)parentValue;
@end

@protocol BNListFixture <BNListParent>
- (int)item;
+ (void)reset;
@optional
- (int)errorCode;
+ (int)version;
@end

static void check(BOOL required, BOOL instance, const char *name, char returnType) {
    unsigned n = 42;
    struct method_description *list = protocol_copyMethodDescriptionList(@protocol(BNListFixture),
                                                                          required, instance, &n);
    CHECK(n == 1 && list && list[0].name);
    CHECK(!strcmp(sel_getName(list[0].name), name));
    CHECK(list[0].types && list[0].types[0] == returnType);
    CHECK(!list[n].name && !list[n].types);
    free(list);
}

int main(void) {
    check(1, 1, "item", 'i');
    check(1, 0, "reset", 'v');
    check(0, 1, "errorCode", 'i');
    check(0, 0, "version", 'i');
    unsigned n = 42;
    CHECK(protocol_copyMethodDescriptionList(@protocol(BNListParent), 0, 1, &n) == 0 && n == 0);
    CHECK(protocol_copyMethodDescriptionList((Protocol *)0, 1, 1, &n) == 0 && n == 0);
    puts("PASS four distinct direct Objective-C protocol method lists");
    return 0;
}
