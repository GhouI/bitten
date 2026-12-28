/* State kept on objects of classes whose instance variables are declared
 * elsewhere (generated classes, categories): associated objects, by key. */
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static inline id assoc(id o, const void *key) { return objc_getAssociatedObject(o, key); }
static inline void set_assoc(id o, const void *key, id value) {
    objc_setAssociatedObject(o, key, value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/* A property's two methods: an object kept with the policy, and a number that
 * is `initial` until it is set. */
#define ASSOC_PROPERTY(type, getter, setter, policy)                                              \
    -(type)getter { return objc_getAssociatedObject(self, @selector(getter)); }                   \
    -(void)setter:(type)v { objc_setAssociatedObject(self, @selector(getter), v, policy); }
#define ASSOC_NUMBER(type, getter, setter, initial, unbox)                                        \
    -(type)getter { NSNumber *n = assoc(self, @selector(getter)); return n ? (type)n.unbox : (initial); } \
    -(void)setter:(type)v { set_assoc(self, @selector(getter), @(v)); }
