/* Throwing and catching Objective-C exceptions, and the fast-enumeration
 * mutation handler. */
#define _GNU_SOURCE
#include <stdbool.h>

#include "arc_internal.h"

/* Objective-C exceptions are C++ exceptions whose object is one retained
 * `id` and whose type record names the class. Every such record, the
 * compiler's included, has this vtable, and dx_cxx_can_catch recognises it. */
struct ehtype {
    void **vtable;
    const char *name;
    Class cls;
};
struct thrown {
    id object;
    struct ehtype type;
};
static bool ehtype_no(const void *self) { (void)self; return false; }
void *dx_objc_ehtype_vtable[8] = {NULL, NULL, ehtype_no, ehtype_no, ehtype_no, ehtype_no, ehtype_no, ehtype_no};
DX_EXPORT("_objc_ehtype_vtable", dx_objc_ehtype_vtable);
static const struct ehtype ehtype_id = {&dx_objc_ehtype_vtable[2], "id", NULL};
DX_EXPORT("_OBJC_EHTYPE_id", &ehtype_id);

bool dx_objc_can_catch(const struct ehtype *catches, const struct ehtype *thrown, void **object) {
    if (thrown->vtable != &dx_objc_ehtype_vtable[2]) return false;
    id exception = *(id *)*object;
    if (catches != &ehtype_id) {
        Class cls = exception ? objc_class_of(exception) : NULL;
        while (cls && cls != catches->cls) cls = cls->superclass;
        if (!cls) return false;
    }
    *object = exception;
    return true;
}

static void destroy_thrown(void *object) { d_objc_release(((struct thrown *)object)->object); }
static void d_objc_exception_throw(id exception) {
    struct thrown *t = dx_cxa_allocate_exception(sizeof *t);
    t->object = d_objc_retain(exception);
    Class cls = exception ? objc_class_of(exception) : NULL;
    t->type = (struct ehtype){&dx_objc_ehtype_vtable[2], cls ? class_name(cls) : "nil", cls};
    if (dx_verbose >= 1) {
        id why = NULL;
        char (*responds)(Class, dx_sel) = dx_registry_lookup("_class_respondsToSelector");
        if (cls && responds(cls, dx_sel_register("reason"))) why = MSG(id, id, dx_sel)(exception, dx_sel_register("reason"));
        const char *text = why ? MSG(const char *, id, dx_sel)(why, dx_sel_register("UTF8String")) : NULL;
        dx_log(1, "objc: throwing %s: %s", t->type.name, text ? text : "");
    }
    dx_cxa_throw(t, &t->type, destroy_thrown);
}
DX_FN(objc_exception_throw);
DX_EXPORT("_objc_exception_rethrow", dx_cxa_rethrow);
DX_EXPORT("_objc_begin_catch", dx_cxa_begin_catch);
DX_EXPORT("_objc_end_catch", dx_cxa_end_catch);

typedef void (*uncaught_handler)(id);
static uncaught_handler uncaught;
static void report_uncaught(void *object) {
    if (uncaught) uncaught(object);
}
static uncaught_handler d_objc_setUncaughtExceptionHandler(uncaught_handler f) {
    uncaught_handler old = uncaught;
    uncaught = f;
    dx_cxx_set_objc_uncaught(report_uncaught);
    return old;
}
DX_FN(objc_setUncaughtExceptionHandler);

static void d_objc_terminate(void) {
    void (*terminate)(void) = dx_registry_lookup("__ZSt9terminatev");
    terminate();
}
DX_FN(objc_terminate);
static void (*enumeration_mutation)(id);
static void d_objc_setEnumerationMutationHandler(void (*f)(id)) { enumeration_mutation = f; }
DX_FN(objc_setEnumerationMutationHandler);
static void d_objc_enumerationMutation(id obj) {
    if (enumeration_mutation) enumeration_mutation(obj);
    dx_fatal("objc: collection %p of class %s was mutated while being enumerated", (void *)obj,
             obj ? class_name(objc_class_of(obj)) : "nil");
}
DX_FN(objc_enumerationMutation);
