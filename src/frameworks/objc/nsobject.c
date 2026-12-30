/* The root classes NSObject and NSProxy, and the classes of blocks and of
 * dispatch and os objects. */
#define _GNU_SOURCE

#include "arc_internal.h"

struct objc_class dx_NSObject_class, dx_NSObject_meta;
DX_EXPORT("_OBJC_CLASS_$_NSObject", &dx_NSObject_class);
DX_EXPORT("_OBJC_METACLASS_$_NSObject", &dx_NSObject_meta);
static int32_t nsobject_isa_offset = 0;
DX_EXPORT("_OBJC_IVAR_$_NSObject.isa", &nsobject_isa_offset);

/* NSProxy is an independent root class conforming to <NSObject>: it shares
 * runtime object lifetime operations without inheriting NSObject's methods. */
struct objc_class dx_NSProxy_class, dx_NSProxy_meta;
DX_EXPORT("_OBJC_CLASS_$_NSProxy", &dx_NSProxy_class);
DX_EXPORT("_OBJC_METACLASS_$_NSProxy", &dx_NSProxy_meta);
static int32_t nsproxy_isa_offset = 0;
DX_EXPORT("_OBJC_IVAR_$_NSProxy.isa", &nsproxy_isa_offset);

id dx_objc_ns_retain(id self, SEL _cmd) { (void)_cmd; return root_retain(self); }
void dx_objc_ns_release(id self, SEL _cmd) { (void)_cmd; root_release(self); }
id dx_objc_ns_autorelease(id self, SEL _cmd) { (void)_cmd; return root_autorelease(self); }
static unsigned long ns_retainCount(id self, SEL _cmd) { (void)_cmd; return root_retain_count(self); }
static void ns_dealloc(id self, SEL _cmd) { (void)_cmd; object_dispose_impl(self); }
static id ns_allocWithZone(id self, SEL _cmd, void *zone) { (void)_cmd; (void)zone; return class_create_instance((Class)self, 0); }
/* +alloc sends +allocWithZone:, which is what a class overrides. */
static id ns_alloc(id self, SEL _cmd) { (void)_cmd; return MSG(id, id, SEL, void *)(self, SEL_allocWithZone, NULL); }
static id ns_init(id self, SEL _cmd) { (void)_cmd; return self; }
static id ns_new(id self, SEL _cmd) {
    (void)_cmd;
    id obj = MSG(id, id, SEL)(self, SEL_alloc);
    return obj ? MSG(id, id, SEL)(obj, SEL_init) : NULL;
}
static id ns_self(id self, SEL _cmd) { (void)_cmd; return self; }
static Class ns_class(id self, SEL _cmd) { (void)_cmd; return objc_class_of(self); }
static Class ns_class_cls(id self, SEL _cmd) { (void)_cmd; return (Class)self; }
static Class ns_superclass(id self, SEL _cmd) { (void)_cmd; return objc_class_of(self)->superclass; }
static Class ns_superclass_cls(id self, SEL _cmd) { (void)_cmd; return ((Class)self)->superclass; }
static char ns_isKindOfClass(id self, SEL _cmd, Class cls) {
    (void)_cmd;
    for (Class c = objc_class_of(self); c; c = c->superclass)
        if (c == cls) return 1;
    return 0;
}
static char ns_isMemberOfClass(id self, SEL _cmd, Class cls) { (void)_cmd; return objc_class_of(self) == cls; }
static char ns_isSubclassOfClass(id self, SEL _cmd, Class cls) {
    (void)_cmd;
    for (Class c = (Class)self; c; c = c->superclass)
        if (c == cls) return 1;
    return 0;
}
static char ns_respondsToSelector(id self, SEL _cmd, SEL sel) {
    (void)_cmd;
    return sel && class_lookup_imp(objc_class_of(self), sel) != NULL;
}
static char ns_instancesRespondToSelector(id self, SEL _cmd, SEL sel) {
    (void)_cmd;
    return sel && class_lookup_imp((Class)self, sel) != NULL;
}
static char class_conforms(Class cls, void *proto) {
    char (*conforms)(Class, void *) = dx_registry_lookup("_class_conformsToProtocol");
    for (Class c = cls; c; c = c->superclass)
        if (conforms(c, proto)) return 1;
    return 0;
}
static char ns_conformsToProtocol(id self, SEL _cmd, void *proto) { (void)_cmd; return class_conforms(objc_class_of(self), proto); }
static char ns_conformsToProtocol_cls(id self, SEL _cmd, void *proto) { (void)_cmd; return class_conforms((Class)self, proto); }
static char ns_isEqual(id self, SEL _cmd, id other) { (void)_cmd; return self == other; }
static unsigned long ns_hash(id self, SEL _cmd) { (void)_cmd; return (unsigned long)(uintptr_t)self >> 4; }
static char ns_isProxy(id self, SEL _cmd) { (void)self; (void)_cmd; return 0; }
static char nsproxy_isProxy(id self, SEL _cmd) { (void)self; (void)_cmd; return 1; }
static void *ns_zone(id self, SEL _cmd) { (void)self; (void)_cmd; return NULL; }
static id ns_copy(id self, SEL _cmd) { (void)_cmd; return MSG(id, id, SEL, void *)(self, SEL_copyWithZone, NULL); }
static id ns_mutableCopy(id self, SEL _cmd) { (void)_cmd; return MSG(id, id, SEL, void *)(self, SEL_mutableCopyWithZone, NULL); }
static id ns_copyWithZone_cls(id self, SEL _cmd, void *z) { (void)_cmd; (void)z; return self; }
static id ns_performSelector(id self, SEL _cmd, SEL sel) { (void)_cmd; return MSG(id, id, SEL)(self, sel); }
static id ns_performSelector1(id self, SEL _cmd, SEL sel, id a) { (void)_cmd; return MSG(id, id, SEL, id)(self, sel, a); }
static id ns_performSelector2(id self, SEL _cmd, SEL sel, id a, id b) { (void)_cmd; return MSG(id, id, SEL, id, id)(self, sel, a, b); }
static IMP ns_methodForSelector(id self, SEL _cmd, SEL sel) { (void)_cmd; return class_lookup_imp(objc_class_of(self), sel); }
static IMP ns_instanceMethodForSelector(id self, SEL _cmd, SEL sel) { (void)_cmd; return class_lookup_imp((Class)self, sel); }
static void ns_nothing(id self, SEL _cmd) { (void)self; (void)_cmd; }
static char ns_no(id self, SEL _cmd, SEL sel) { (void)self; (void)_cmd; (void)sel; return 0; }
static id ns_nil1(id self, SEL _cmd, SEL sel) { (void)self; (void)_cmd; (void)sel; return NULL; }
static id ns_description(id self, SEL _cmd) { (void)self; (void)_cmd; return NULL; /* needs NSString: Foundation */ }
int dx_objc_stub_message(Class cls, int meta, SEL sel);
static void ns_doesNotRecognizeSelector(id self, SEL _cmd, SEL sel) {
    (void)_cmd;
    Class cls = objc_class_of(self);
    int meta = class_realized(cls) && class_is_meta(cls);
    if (dx_objc_stub_message(meta ? (Class)self : cls, meta, sel)) return;
    dx_fatal("objc: %c[%s %s]: unrecognized selector sent to %s %p",
             meta ? '+' : '-', class_name(meta ? (Class)self : cls), sel,
             meta ? "class" : "instance", (void *)self);
}

/* Block classes: blocks are objects and answer the memory-management
 * messages by using the Blocks runtime. */
extern void *dx_NSConcreteStackBlock[32], *dx_NSConcreteMallocBlock[32], *dx_NSConcreteGlobalBlock[32];
extern void *(*dx_block_retain_object)(void *);
extern void (*dx_block_release_object)(void *);
static id block_retain(id self, SEL _cmd) { (void)_cmd; return dx_block_copy(self); }
static void block_release(id self, SEL _cmd) { (void)_cmd; dx_block_release(self); }
static id block_copy(id self, SEL _cmd) { (void)_cmd; return dx_block_copy(self); }
static id block_copyWithZone(id self, SEL _cmd, void *z) { (void)_cmd; (void)z; return dx_block_copy(self); }
static id block_autorelease(id self, SEL _cmd) { (void)_cmd; return root_autorelease(self); }
static void *block_retain_object(void *o) { return d_objc_retain(o); }
static void block_release_object(void *o) { d_objc_release(o); }

/* OS objects (dispatch, xpc): retain/release are provided by their library. */
static Class os_object_class;
static struct class_rw *os_rw(id self) {
    for (Class c = objc_class_of(self); c; c = c->superclass)
        if (RW(c)->os_retain) return RW(c);
    return NULL;
}
static id os_retain(id self, SEL _cmd) {
    (void)_cmd;
    struct class_rw *rw = os_rw(self);
    return rw ? rw->os_retain(self) : self;
}
static void os_release(id self, SEL _cmd) {
    (void)_cmd;
    struct class_rw *rw = os_rw(self);
    if (rw) rw->os_release(self);
}
static void os_dealloc(id self, SEL _cmd) { (void)self; (void)_cmd; }

void dx_objc_register_class(Class cls);

/* The same, building the class pair in storage the caller exports (as
 * _OBJC_CLASS_$_<name>), for OS object classes Swift code refers to by
 * symbol. Call once, early. */
void *dx_os_object_class_in(void *storage, void *meta_storage, const char *name, void *(*retain)(void *),
                            void (*release)(void *)) {
    Class c = make_class((Class)storage, (Class)meta_storage, os_object_class, name, 0);
    dx_objc_register_class(c);
    RW(c)->os_retain = retain;
    RW(c)->os_release = release;
    return c;
}

/* As dx_os_object_class_in, under a named superclass (which must exist).
 * For the dispatch classes Swift refers to by symbol (src/frameworks/
 * dispatch/swift_classes.c), whose hierarchy is OS_dispatch_object ->
 * OS_dispatch_queue... */
void *dx_os_object_class_in_super(void *storage, void *meta_storage, const char *name,
                                  const char *super_name, void *(*retain)(void *),
                                  void (*release)(void *)) {
    Class super = super_name ? (Class)dx_objc_lookup_class(super_name) : NULL;
    Class c = make_class((Class)storage, (Class)meta_storage, super ? super : os_object_class, name, 0);
    dx_objc_register_class(c);
    RW(c)->os_retain = retain;
    RW(c)->os_release = release;
    return c;
}

void *dx_os_object_class(const char *name, const char *super_name, void *(*retain)(void *),
                         void (*release)(void *)) {
    Class c = (Class)dx_objc_lookup_class(name);
    if (!c) {
        Class super = super_name ? (Class)dx_objc_lookup_class(super_name) : NULL;
        if (super_name && !super) super = dx_os_object_class(super_name, NULL, retain, release);
        c = make_class(NULL, NULL, super ? super : os_object_class, name, 0);
        dx_objc_register_class(c);
    }
    if (retain && !RW(c)->os_retain) {
        RW(c)->os_retain = retain;
        RW(c)->os_release = release;
    }
    return c;
}

void dx_objc_arc_init(void) {
    for (int i = 0; i < PROP_LOCKS; i++) pthread_mutex_init(&dx_objc_prop_locks[i], NULL);
    pthread_key_create(&dx_objc_pool_key, dx_objc_pool_thread_exit);

    Class ns = make_class(&dx_NSObject_class, &dx_NSObject_meta, NULL, "NSObject", 0);
    Class meta = ns->isa;
#define I(sel, fn, types) add_method(ns, sel, (IMP)fn, types)
#define C(sel, fn, types) add_method(meta, sel, (IMP)fn, types)
    I("retain", dx_objc_ns_retain, "@16@0:8");
    I("release", dx_objc_ns_release, "Vv16@0:8");
    I("autorelease", dx_objc_ns_autorelease, "@16@0:8");
    I("retainCount", ns_retainCount, "Q16@0:8");
    I("dealloc", ns_dealloc, "v16@0:8");
    I("init", ns_init, "@16@0:8");
    I("self", ns_self, "@16@0:8");
    I("class", ns_class, "#16@0:8");
    I("superclass", ns_superclass, "#16@0:8");
    I("isKindOfClass:", ns_isKindOfClass, "c24@0:8#16");
    I("isMemberOfClass:", ns_isMemberOfClass, "c24@0:8#16");
    I("respondsToSelector:", ns_respondsToSelector, "c24@0:8:16");
    I("conformsToProtocol:", ns_conformsToProtocol, "c24@0:8@16");
    I("isEqual:", ns_isEqual, "c24@0:8@16");
    I("hash", ns_hash, "Q16@0:8");
    I("isProxy", ns_isProxy, "c16@0:8");
    I("zone", ns_zone, "^v16@0:8");
    I("copy", ns_copy, "@16@0:8");
    I("mutableCopy", ns_mutableCopy, "@16@0:8");
    I("performSelector:", ns_performSelector, "@24@0:8:16");
    I("performSelector:withObject:", ns_performSelector1, "@32@0:8:16@24");
    I("performSelector:withObject:withObject:", ns_performSelector2, "@40@0:8:16@24@32");
    I("methodForSelector:", ns_methodForSelector, "^?24@0:8:16");
    I("doesNotRecognizeSelector:", ns_doesNotRecognizeSelector, "v24@0:8:16");
    I("forwardingTargetForSelector:", ns_nil1, "@24@0:8:16");
    I("description", ns_description, "@16@0:8");
    I("debugDescription", ns_description, "@16@0:8");
    I("finalize", ns_nothing, "v16@0:8");
    C("alloc", ns_alloc, "@16@0:8");
    C("allocWithZone:", ns_allocWithZone, "@24@0:8^v16");
    C("new", ns_new, "@16@0:8");
    C("load", ns_nothing, "v16@0:8");
    C("initialize", ns_nothing, "v16@0:8");
    C("self", ns_self, "@16@0:8");
    C("class", ns_class_cls, "#16@0:8");
    C("superclass", ns_superclass_cls, "#16@0:8");
    C("isSubclassOfClass:", ns_isSubclassOfClass, "c24@0:8#16");
    C("isKindOfClass:", ns_isKindOfClass, "c24@0:8#16");
    C("respondsToSelector:", ns_respondsToSelector, "c24@0:8:16");
    C("instancesRespondToSelector:", ns_instancesRespondToSelector, "c24@0:8:16");
    C("instanceMethodForSelector:", ns_instanceMethodForSelector, "^?24@0:8:16");
    C("conformsToProtocol:", ns_conformsToProtocol_cls, "c24@0:8@16");
    C("resolveInstanceMethod:", ns_no, "c24@0:8:16");
    C("resolveClassMethod:", ns_no, "c24@0:8:16");
    C("retain", ns_self, "@16@0:8");
    C("release", ns_nothing, "Vv16@0:8");
    C("autorelease", ns_self, "@16@0:8");
    C("copy", ns_self, "@16@0:8");
    C("copyWithZone:", ns_copyWithZone_cls, "@24@0:8^v16");
    C("isEqual:", ns_isEqual, "c24@0:8@16");
    C("hash", ns_hash, "Q16@0:8");
    C("description", ns_description, "@16@0:8");
    C("debugDescription", ns_description, "@16@0:8");
#undef I
#undef C
    dx_objc_register_class(ns);

    Class proxy = make_class(&dx_NSProxy_class, &dx_NSProxy_meta, NULL, "NSProxy", 0);
#define I(sel, fn, types) add_method(proxy, sel, (IMP)fn, types)
#define C(sel, fn, types) add_method(proxy->isa, sel, (IMP)fn, types)
    I("retain", dx_objc_ns_retain, "@16@0:8");
    I("release", dx_objc_ns_release, "Vv16@0:8");
    I("autorelease", dx_objc_ns_autorelease, "@16@0:8");
    I("retainCount", ns_retainCount, "Q16@0:8");
    I("dealloc", ns_dealloc, "v16@0:8");
    I("finalize", ns_nothing, "v16@0:8");
    I("self", ns_self, "@16@0:8");
    I("class", ns_class, "#16@0:8");
    I("superclass", ns_superclass, "#16@0:8");
    I("isKindOfClass:", ns_isKindOfClass, "c24@0:8#16");
    I("isMemberOfClass:", ns_isMemberOfClass, "c24@0:8#16");
    I("respondsToSelector:", ns_respondsToSelector, "c24@0:8:16");
    I("conformsToProtocol:", ns_conformsToProtocol, "c24@0:8@16");
    I("isEqual:", ns_isEqual, "c24@0:8@16");
    I("hash", ns_hash, "Q16@0:8");
    I("isProxy", nsproxy_isProxy, "c16@0:8");
    I("zone", ns_zone, "^v16@0:8");
    I("performSelector:", ns_performSelector, "@24@0:8:16");
    I("performSelector:withObject:", ns_performSelector1, "@32@0:8:16@24");
    I("performSelector:withObject:withObject:", ns_performSelector2, "@40@0:8:16@24@32");
    I("doesNotRecognizeSelector:", ns_doesNotRecognizeSelector, "v24@0:8:16");
    I("forwardingTargetForSelector:", ns_nil1, "@24@0:8:16");
    I("description", ns_description, "@16@0:8");
    I("debugDescription", ns_description, "@16@0:8");
    C("alloc", ns_alloc, "@16@0:8");
    C("allocWithZone:", ns_allocWithZone, "@24@0:8^v16");
    C("load", ns_nothing, "v16@0:8");
    C("initialize", ns_nothing, "v16@0:8");
    C("self", ns_self, "@16@0:8");
    C("class", ns_class_cls, "#16@0:8");
    C("superclass", ns_superclass_cls, "#16@0:8");
    C("isSubclassOfClass:", ns_isSubclassOfClass, "c24@0:8#16");
    C("isKindOfClass:", ns_isKindOfClass, "c24@0:8#16");
    C("isMemberOfClass:", ns_isMemberOfClass, "c24@0:8#16");
    C("conformsToProtocol:", ns_conformsToProtocol_cls, "c24@0:8@16");
    C("respondsToSelector:", ns_respondsToSelector, "c24@0:8:16");
    C("instancesRespondToSelector:", ns_instancesRespondToSelector, "c24@0:8:16");
    C("resolveInstanceMethod:", ns_no, "c24@0:8:16");
    C("resolveClassMethod:", ns_no, "c24@0:8:16");
    C("retain", ns_self, "@16@0:8");
    C("release", ns_nothing, "Vv16@0:8");
    C("autorelease", ns_self, "@16@0:8");
    C("copy", ns_self, "@16@0:8");
    C("copyWithZone:", ns_copyWithZone_cls, "@24@0:8^v16");
    C("isEqual:", ns_isEqual, "c24@0:8@16");
    C("hash", ns_hash, "Q16@0:8");
    C("isProxy", ns_isProxy, "c16@0:8");
    C("description", ns_description, "@16@0:8");
    C("debugDescription", ns_description, "@16@0:8");
#undef I
#undef C
    dx_objc_register_class(proxy);

    Class nsblock = make_class(NULL, NULL, ns, "NSBlock", 0);
    add_method(nsblock, "retain", (IMP)block_retain, "@16@0:8");
    add_method(nsblock, "release", (IMP)block_release, "Vv16@0:8");
    add_method(nsblock, "autorelease", (IMP)block_autorelease, "@16@0:8");
    add_method(nsblock, "copy", (IMP)block_copy, "@16@0:8");
    add_method(nsblock, "copyWithZone:", (IMP)block_copyWithZone, "@24@0:8^v16");
    dx_objc_register_class(nsblock);
    static struct objc_class stack_meta, malloc_meta, global_meta;
    dx_objc_register_class(make_class((Class)dx_NSConcreteStackBlock, &stack_meta, nsblock, "__NSStackBlock__", 0));
    dx_objc_register_class(make_class((Class)dx_NSConcreteMallocBlock, &malloc_meta, nsblock, "__NSMallocBlock__", 0));
    dx_objc_register_class(make_class((Class)dx_NSConcreteGlobalBlock, &global_meta, nsblock, "__NSGlobalBlock__", 0));
    dx_block_retain_object = block_retain_object;
    dx_block_release_object = block_release_object;

    os_object_class = make_class(NULL, NULL, ns, "OS_object", 0);
    add_method(os_object_class, "retain", (IMP)os_retain, "@16@0:8");
    add_method(os_object_class, "release", (IMP)os_release, "Vv16@0:8");
    add_method(os_object_class, "dealloc", (IMP)os_dealloc, "v16@0:8");
    dx_objc_register_class(os_object_class);
}

/* os_retain/os_release: libSystem's retain and release for OS objects
 * (dispatch and XPC objects, os_log handles), which are Objective-C
 * objects here. */
static void *d_os_retain(void *o) { return o ? d_objc_retain(o) : o; }
DX_FN(os_retain);
static void d_os_release(void *o) {
    if (o) d_objc_release(o);
}
DX_FN(os_release);
/* Vouchers (activity and importance tokens passed with IPC) are never made
 * here, so there is never a previous one to hand back. */
static void *d_voucher_adopt(void *voucher) {
    (void)voucher;
    return NULL;
}
DX_FN(voucher_adopt);
