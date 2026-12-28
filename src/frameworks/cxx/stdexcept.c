/* The exception classes of libc++abi: std::exception and its descendants in
 * <stdexcept>, <new>, <typeinfo>, <optional>, <variant>, <any> and
 * <functional>, and the functions the library throws them with. */
#include <stdlib.h>
#include <string.h>

#include "cxx_internal.h"

/* ---- std::exception ---- */

static void d_exception_destroy(void *self) { (void)self; }
static void d_exception_delete(void *self) { free(self); }

static const char ts_exception[] = "St9exception";
const struct dx_type_info dx_cxx_ti_exception = {
    &dx_cxx_class_typeinfo_vtable[2], (uintptr_t)ts_exception,
};

#define CLASS_EXPORTS(tag, mangled, typeinfo, destroy, delete, what) \
    static void *vt_##tag[] = {NULL, (void *)&typeinfo, destroy, delete, what}; \
    DX_EXPORT("__ZTV" mangled, vt_##tag);                            \
    DX_EXPORT("__ZTI" mangled, &typeinfo);                           \
    DX_EXPORT("__ZTS" mangled, ts_##tag)

/* mangled: as a type ("St8bad_cast"); nested: as a scope in a member's name */
#define MEMBER_EXPORTS(nested, destroy, delete)  \
    DX_EXPORT("__ZN" nested "D0Ev", delete);     \
    DX_EXPORT("__ZN" nested "D1Ev", destroy);    \
    DX_EXPORT("__ZN" nested "D2Ev", destroy)

#define SIMPLE(tag, mangled, nested, typeinfo, message)                    \
    static const char *what_##tag(const void *self) {                      \
        (void)self;                                                        \
        return message;                                                    \
    }                                                                      \
    CLASS_EXPORTS(tag, mangled, typeinfo, d_exception_destroy, d_exception_delete, what_##tag); \
    MEMBER_EXPORTS(nested, d_exception_destroy, d_exception_delete);       \
    static void init_##tag(void *self) { *(void **)self = &vt_##tag[2]; }  \
    DX_EXPORT("__ZN" nested "C1Ev", init_##tag);                           \
    DX_EXPORT("__ZN" nested "C2Ev", init_##tag);                           \
    DX_EXPORT("__ZNK" nested "4whatEv", what_##tag)

#define SIMPLE_CHILD(tag, mangled, nested, parent, message)            \
    static const char ts_##tag[] = mangled;                            \
    static const struct dx_si_type_info ti_##tag = {                   \
        {&dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_##tag}, &parent, \
    };                                                                 \
    SIMPLE(tag, mangled, nested, ti_##tag, message)

SIMPLE(exception, "St9exception", "St9exception", dx_cxx_ti_exception, "std::exception");
SIMPLE_CHILD(bad_alloc, "St9bad_alloc", "St9bad_alloc", dx_cxx_ti_exception, "std::bad_alloc");
SIMPLE_CHILD(bad_array_new_length, "St20bad_array_new_length", "St20bad_array_new_length", ti_bad_alloc.base,
             "bad_array_new_length");
SIMPLE_CHILD(bad_exception, "St13bad_exception", "St13bad_exception", dx_cxx_ti_exception, "std::bad_exception");
SIMPLE_CHILD(bad_cast, "St8bad_cast", "St8bad_cast", dx_cxx_ti_exception, "std::bad_cast");
SIMPLE_CHILD(bad_typeid, "St10bad_typeid", "St10bad_typeid", dx_cxx_ti_exception, "std::bad_typeid");
SIMPLE_CHILD(bad_any_cast, "St12bad_any_cast", "St12bad_any_cast", ti_bad_cast.base, "bad any cast");
SIMPLE_CHILD(bad_optional_access, "St19bad_optional_access", "St19bad_optional_access", dx_cxx_ti_exception,
             "bad_optional_access");
SIMPLE_CHILD(bad_variant_access, "St18bad_variant_access", "St18bad_variant_access", dx_cxx_ti_exception,
             "bad_variant_access");
SIMPLE_CHILD(bad_function_call, "NSt3__117bad_function_callE", "St3__117bad_function_call", dx_cxx_ti_exception,
             "std::bad_function_call");

/* ---- std::logic_error, std::runtime_error and theirs ----
 * An object is a vtable pointer and a pointer to its message, which copies
 * share: exceptions are copied while the program is already in trouble, so
 * copying must not allocate. */

struct message {
    size_t length, capacity;
    int extra_owners;
    char text[];
};
struct error {
    void **vtable;
    char *text;
};
static struct message *message_of(const struct error *e) {
    return (struct message *)(e->text - offsetof(struct message, text));
}

static void set_message(struct error *e, const char *text, size_t n) {
    struct message *m = malloc(sizeof *m + n + 1);
    if (!m) dx_cxx_throw_bad_alloc();
    m->length = m->capacity = n;
    m->extra_owners = 0;
    memcpy(m->text, text, n);
    m->text[n] = 0;
    e->text = m->text;
}
static void retain_message(const struct error *e) {
    __atomic_add_fetch(&message_of(e)->extra_owners, 1, __ATOMIC_RELAXED);
}
static void release_message(const struct error *e) {
    struct message *m = message_of(e);
    if (__atomic_sub_fetch(&m->extra_owners, 1, __ATOMIC_ACQ_REL) < 0) free(m);
}

static void d_error_destroy(struct error *self) { release_message(self); }
static void d_error_delete(struct error *self) {
    release_message(self);
    free(self);
}
static const char *d_error_what(const struct error *self) { return self->text; }
static struct error *d_error_assign(struct error *self, const struct error *other) {
    char *old = self->text;
    retain_message(other);
    self->text = other->text;
    release_message(&(struct error){.text = old});
    return self;
}

#define ERROR(tag, mangled, parent)                                    \
    static const char ts_##tag[] = mangled;                            \
    static const struct dx_si_type_info ti_##tag = {                   \
        {&dx_cxx_si_typeinfo_vtable[2], (uintptr_t)ts_##tag}, &parent, \
    };                                                                 \
    CLASS_EXPORTS(tag, mangled, ti_##tag, d_error_destroy, d_error_delete, d_error_what); \
    MEMBER_EXPORTS(mangled, d_error_destroy, d_error_delete)

#define CXX_STRING_REF(ns) "RKNSt3__112basic_stringIcNS" ns "_11char_traitsIcEENS" ns "_9allocatorIcEEEE"

/* The two roots have out-of-line constructors; the rest build on them. */
#define ERROR_ROOT(tag, mangled)                                             \
    ERROR(tag, mangled, dx_cxx_ti_exception);                                \
    static void tag##_from_chars(struct error *self, const char *text) {     \
        self->vtable = &vt_##tag[2];                                         \
        set_message(self, text, strlen(text));                               \
    }                                                                        \
    static void tag##_from_string(struct error *self, const struct cxx_string *s) { \
        self->vtable = &vt_##tag[2];                                         \
        set_message(self, cxx_str_cdata(s), cxx_str_size(s));                \
    }                                                                        \
    static void tag##_copy(struct error *self, const struct error *other) {  \
        self->vtable = &vt_##tag[2];                                         \
        retain_message(other);                                               \
        self->text = other->text;                                            \
    }                                                                        \
    DX_EXPORT("__ZN" mangled "C1EPKc", tag##_from_chars);                    \
    DX_EXPORT("__ZN" mangled "C2EPKc", tag##_from_chars);                    \
    DX_EXPORT("__ZN" mangled "C1E" CXX_STRING_REF("0"), tag##_from_string);  \
    DX_EXPORT("__ZN" mangled "C2E" CXX_STRING_REF("0"), tag##_from_string);  \
    DX_EXPORT("__ZN" mangled "C1ERKS_", tag##_copy);                         \
    DX_EXPORT("__ZN" mangled "C2ERKS_", tag##_copy);                         \
    DX_EXPORT("__ZN" mangled "aSERKS_", d_error_assign);                     \
    DX_EXPORT("__ZNK" mangled "4whatEv", d_error_what)

ERROR_ROOT(logic_error, "St11logic_error");
ERROR(domain_error, "St12domain_error", ti_logic_error.base);
ERROR(invalid_argument, "St16invalid_argument", ti_logic_error.base);
ERROR(length_error, "St12length_error", ti_logic_error.base);
ERROR(out_of_range, "St12out_of_range", ti_logic_error.base);
ERROR_ROOT(runtime_error, "St13runtime_error");
ERROR(range_error, "St11range_error", ti_runtime_error.base);
ERROR(overflow_error, "St14overflow_error", ti_runtime_error.base);
ERROR(underflow_error, "St15underflow_error", ti_runtime_error.base);

/* ---- throwing them ---- */

static _Noreturn void throw_simple(void **vtable, const struct dx_si_type_info *type) {
    void **object = dx_cxa_allocate_exception(sizeof *object);
    *object = &vtable[2];
    dx_cxa_throw(object, type, d_exception_destroy);
}
static _Noreturn void throw_error(void **vtable, const struct dx_si_type_info *type, const char *what) {
    struct error *object = dx_cxa_allocate_exception(sizeof *object);
    object->vtable = &vtable[2];
    set_message(object, what, strlen(what));
    dx_cxa_throw(object, type, (void (*)(void *))d_error_destroy);
}

void dx_cxx_throw_bad_alloc(void) { throw_simple(vt_bad_alloc, &ti_bad_alloc); }
void dx_cxx_throw_bad_cast(void) { throw_simple(vt_bad_cast, &ti_bad_cast); }
DX_EXPORT("___cxa_bad_cast", dx_cxx_throw_bad_cast);
static void d_bad_typeid(void) { throw_simple(vt_bad_typeid, &ti_bad_typeid); }
DX_EXPORT("___cxa_bad_typeid", d_bad_typeid);
static void d_bad_array_new_length(void) { throw_simple(vt_bad_array_new_length, &ti_bad_array_new_length); }
DX_EXPORT("___cxa_throw_bad_array_new_length", d_bad_array_new_length);

void dx_cxx_throw_length_error(const char *what) { throw_error(vt_length_error, &ti_length_error, what); }
void dx_cxx_throw_out_of_range(const char *what) { throw_error(vt_out_of_range, &ti_out_of_range, what); }
void dx_cxx_throw_invalid_argument(const char *what) {
    throw_error(vt_invalid_argument, &ti_invalid_argument, what);
}

static void d_vector_length(const void *self) { (void)self; dx_cxx_throw_length_error("vector"); }
static void d_vector_range(const void *self) { (void)self; dx_cxx_throw_out_of_range("vector"); }
static void d_string_length(const void *self) { (void)self; dx_cxx_throw_length_error("basic_string"); }
static void d_string_range(const void *self) { (void)self; dx_cxx_throw_out_of_range("basic_string"); }
DX_EXPORT("__ZNKSt3__120__vector_base_commonILb1EE20__throw_length_errorEv", d_vector_length);
DX_EXPORT("__ZNKSt3__120__vector_base_commonILb1EE20__throw_out_of_rangeEv", d_vector_range);
DX_EXPORT("__ZNKSt3__121__basic_string_commonILb1EE20__throw_length_errorEv", d_string_length);
DX_EXPORT("__ZNKSt3__121__basic_string_commonILb1EE20__throw_out_of_rangeEv", d_string_range);

static void d_throw_system_error(int code, const char *what) {
    dx_fatal("libc++: system_error(%d): %s", code, what ? what : "");
}
DX_EXPORT("__ZNSt3__120__throw_system_errorEiPKc", d_throw_system_error);
