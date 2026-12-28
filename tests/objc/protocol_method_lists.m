// Objective-C protocol reflection: method description lists, method lookup,
// property lists, protocol lists, and global protocol enumeration.
#include "objc.h"

struct objc_method_description {
    SEL name;
    char *types;
};
typedef struct objc_property *objc_property_t;

extern struct objc_method_description *protocol_copyMethodDescriptionList(
    Protocol *proto, BOOL isRequiredMethod, BOOL isInstanceMethod, unsigned int *outCount);
extern struct objc_method_description protocol_getMethodDescription(
    Protocol *proto, SEL aSel, BOOL isRequiredMethod, BOOL isInstanceMethod);
extern objc_property_t *protocol_copyPropertyList(Protocol *proto, unsigned int *outCount);
extern objc_property_t *protocol_copyPropertyList2(
    Protocol *proto, unsigned int *outCount, BOOL isRequiredProperty, BOOL isInstanceProperty);
extern objc_property_t protocol_getProperty(
    Protocol *proto, const char *name, BOOL isRequiredProperty, BOOL isInstanceProperty);
extern Protocol *__unsafe_unretained *protocol_copyProtocolList(Protocol *proto, unsigned int *outCount);
extern Protocol *__unsafe_unretained *objc_copyProtocolList(unsigned int *outCount);
extern const char *protocol_getName(Protocol *proto);
extern const char *property_getName(objc_property_t prop);
extern const char *sel_getName(SEL sel);

@protocol BNListParent
@property (nonatomic, readonly) int parentProp;
- (int)parentValue;
@optional
+ (void)parentOptionalClass;
@end

@protocol BNListFixture <BNListParent>
@property (nonatomic, readonly) int fixtureProp;
@property (class, nonatomic, readonly) int fixtureClassProp;
- (int)item;
+ (void)reset;
@optional
- (int)errorCode;
+ (int)version;
@end

static int has_method(struct objc_method_description *list, unsigned n, const char *name, char retType) {
    for (unsigned i = 0; i < n; i++) {
        if (list[i].name && strcmp(sel_getName(list[i].name), name) == 0 &&
            list[i].types && list[i].types[0] == retType)
            return 1;
    }
    return 0;
}

int main(void) {
    CHECK(sizeof(struct objc_method_description) == 16);

    Protocol *parent = @protocol(BNListParent);
    Protocol *fixture = @protocol(BNListFixture);

    // Required instance methods (direct only: includes item + fixtureProp getter, NOT parentValue).
    unsigned n = 99;
    struct objc_method_description *list = protocol_copyMethodDescriptionList(fixture, 1, 1, &n);
    CHECK(list && n == 2);
    CHECK(has_method(list, n, "item", 'i'));
    CHECK(has_method(list, n, "fixtureProp", 'i'));
    CHECK(!has_method(list, n, "parentValue", 'i'));
    CHECK(!list[n].name && !list[n].types);
    free(list);

    // Required class methods (reset + fixtureClassProp).
    n = 99;
    list = protocol_copyMethodDescriptionList(fixture, 1, 0, &n);
    CHECK(list && n == 2);
    CHECK(has_method(list, n, "reset", 'v'));
    CHECK(has_method(list, n, "fixtureClassProp", 'i'));
    CHECK(!list[n].name && !list[n].types);
    free(list);

    // Optional instance methods.
    n = 99;
    list = protocol_copyMethodDescriptionList(fixture, 0, 1, &n);
    CHECK(list && n == 1);
    CHECK(has_method(list, n, "errorCode", 'i'));
    CHECK(!list[n].name && !list[n].types);
    free(list);

    // Optional class methods (does not include parentOptionalClass).
    n = 99;
    list = protocol_copyMethodDescriptionList(fixture, 0, 0, &n);
    CHECK(list && n == 1);
    CHECK(has_method(list, n, "version", 'i'));
    CHECK(!has_method(list, n, "parentOptionalClass", 'v'));
    CHECK(!list[n].name && !list[n].types);
    free(list);

    // NULL outCount works.
    list = protocol_copyMethodDescriptionList(fixture, 0, 1, NULL);
    CHECK(list && list[0].name && !list[1].name);
    free(list);

    // Empty list and NULL protocol return NULL with *outCount = 0.
    n = 42;
    CHECK(protocol_copyMethodDescriptionList(parent, 0, 1, &n) == NULL && n == 0);
    n = 42;
    CHECK(protocol_copyMethodDescriptionList((Protocol *)0, 1, 1, &n) == NULL && n == 0);

    // protocol_getMethodDescription searches adopted protocols too.
    struct objc_method_description d = protocol_getMethodDescription(fixture, @selector(parentValue), 1, 1);
    CHECK(d.name == @selector(parentValue) && d.types && d.types[0] == 'i');
    d = protocol_getMethodDescription(fixture, @selector(parentOptionalClass), 0, 0);
    CHECK(d.name == @selector(parentOptionalClass) && d.types && d.types[0] == 'v');
    d = protocol_getMethodDescription(fixture, @selector(errorCode), 1, 1);
    CHECK(!d.name && !d.types);
    d = protocol_getMethodDescription((Protocol *)0, @selector(item), 1, 1);
    CHECK(!d.name && !d.types);
    d = protocol_getMethodDescription(fixture, (SEL)0, 1, 1);
    CHECK(!d.name && !d.types);

    // Property lists (instance and class).
    n = 99;
    objc_property_t *props = protocol_copyPropertyList(fixture, &n);
    CHECK(props && n == 1 && strcmp(property_getName(props[0]), "fixtureProp") == 0 && props[1] == NULL);
    free(props);

    n = 99;
    props = protocol_copyPropertyList2(fixture, &n, 1, 0);
    CHECK(props && n == 1 && strcmp(property_getName(props[0]), "fixtureClassProp") == 0 && props[1] == NULL);
    free(props);

    n = 99;
    CHECK(protocol_copyPropertyList2(fixture, &n, 0, 1) == NULL && n == 0);
    n = 99;
    CHECK(protocol_copyPropertyList((Protocol *)0, &n) == NULL && n == 0);

    // protocol_getProperty finds both direct and inherited properties.
    objc_property_t p = protocol_getProperty(fixture, "fixtureProp", 1, 1);
    CHECK(p && strcmp(property_getName(p), "fixtureProp") == 0);
    p = protocol_getProperty(fixture, "parentProp", 1, 1);
    CHECK(p && strcmp(property_getName(p), "parentProp") == 0);
    p = protocol_getProperty(fixture, "fixtureClassProp", 1, 0);
    CHECK(p && strcmp(property_getName(p), "fixtureClassProp") == 0);
    CHECK(protocol_getProperty(fixture, "missing", 1, 1) == NULL);

    // Adopted protocol list.
    n = 99;
    Protocol *__unsafe_unretained *adopted = protocol_copyProtocolList(fixture, &n);
    CHECK(adopted && n == 1 && strcmp(protocol_getName(adopted[0]), "BNListParent") == 0 && adopted[1] == NULL);
    free(adopted);

    n = 99;
    CHECK(protocol_copyProtocolList(parent, &n) == NULL && n == 0);
    n = 99;
    CHECK(protocol_copyProtocolList((Protocol *)0, &n) == NULL && n == 0);

    // Global protocol table.
    n = 0;
    Protocol *__unsafe_unretained *all = objc_copyProtocolList(&n);
    CHECK(all && n >= 2 && all[n] == NULL);
    int foundParent = 0, foundFixture = 0;
    for (unsigned i = 0; i < n; i++) {
        if (strcmp(protocol_getName(all[i]), "BNListParent") == 0) foundParent = 1;
        if (strcmp(protocol_getName(all[i]), "BNListFixture") == 0) foundFixture = 1;
    }
    CHECK(foundParent && foundFixture);
    free(all);

    puts("objc protocol lists ok");
    return 0;
}
