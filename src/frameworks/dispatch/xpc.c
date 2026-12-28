/* XPC objects, and connections to services by name. bitten has no launchd
 * and no service of macOS's own, so every connection turns out to be to a
 * service that is not there: its handler is given
 * XPC_ERROR_CONNECTION_INVALID, as on a Mac. */
#include <stdlib.h>
#include <string.h>

#include "internal.h"

struct xpc_type { char unused; };
struct xpc_object {
    struct dispatch_object object;
    const struct xpc_type *type;
};

#define TYPES(X) X(dictionary) X(array) X(string) X(date) X(connection) X(error) X(bool) X(int64) X(uint64) X(double) X(data)
#define TYPE(name) static struct xpc_type type_##name; DX_EXPORT("__xpc_type_" #name, &type_##name);
TYPES(TYPE)

struct xpc_string { struct xpc_object base; char *text; };
struct xpc_date { struct xpc_object base; int64_t nanoseconds; }; /* since 1970 */
struct xpc_entry { char *key; void *value; };
struct xpc_dictionary {
    struct xpc_object base;
    pthread_mutex_t lock;
    struct xpc_entry *entries;
    size_t count;
};

static void *xpc_alloc(size_t size, const struct xpc_type *type, const char *class_name, void (*dispose)(struct dispatch_object *)) {
    struct xpc_object *object = dispatch_alloc(size);
    dispatch_object_init(&object->object, DISPATCH_XPC, class_name, "OS_xpc_object", dispose);
    object->type = type;
    return object;
}
static void nothing(struct dispatch_object *object) { (void)object; }

static void *d_xpc_retain(void *object) {
    dispatch_object_retain(object);
    return object;
}
DX_FN(xpc_retain);
static void d_xpc_release(void *object) { dispatch_object_release(object); }
DX_FN(xpc_release);
static const void *d_xpc_get_type(const struct xpc_object *object) { return object->type; }
DX_FN(xpc_get_type);

/* ---- errors ---- */

static struct xpc_dictionary error_invalid = {.base = {.object = DISPATCH_STATIC_OBJECT(DISPATCH_XPC), .type = &type_error}};
static struct xpc_dictionary error_interrupted = {.base = {.object = DISPATCH_STATIC_OBJECT(DISPATCH_XPC), .type = &type_error}};
static struct xpc_dictionary error_termination = {.base = {.object = DISPATCH_STATIC_OBJECT(DISPATCH_XPC), .type = &type_error}};
DX_EXPORT("__xpc_error_connection_invalid", &error_invalid);
DX_EXPORT("__xpc_error_connection_interrupted", &error_interrupted);
DX_EXPORT("__xpc_error_termination_imminent", &error_termination);
static const char *const key_description = "XPCErrorDescription";
DX_EXPORT("__xpc_error_key_description", &key_description);

/* ---- values ---- */

static void string_dispose(struct dispatch_object *object) { free(((struct xpc_string *)object)->text); }
static void *d_xpc_string_create(const char *text) {
    struct xpc_string *s = xpc_alloc(sizeof *s, &type_string, "OS_xpc_string", string_dispose);
    if (!(s->text = strdup(text))) dx_fatal("xpc: allocation failed");
    return s;
}
DX_FN(xpc_string_create);
static const char *d_xpc_string_get_string_ptr(const struct xpc_string *s) { return s && s->base.type == &type_string ? s->text : NULL; }
DX_FN(xpc_string_get_string_ptr);

static void *d_xpc_date_create_from_current(void) {
    struct xpc_date *date = xpc_alloc(sizeof *date, &type_date, "OS_xpc_date", nothing);
    date->nanoseconds = (int64_t)dispatch_now(CLOCK_REALTIME);
    return date;
}
DX_FN(xpc_date_create_from_current);
static int64_t d_xpc_date_get_value(const struct xpc_date *date) { return date && date->base.type == &type_date ? date->nanoseconds : 0; }
DX_FN(xpc_date_get_value);

#define NUMBER(name, of)                                                                      \
    struct xpc_##name { struct xpc_object base; of value; };                                  \
    static void *d_xpc_##name##_create(of value) {                                            \
        struct xpc_##name *n = xpc_alloc(sizeof *n, &type_##name, "OS_xpc_" #name, nothing);  \
        n->value = value;                                                                     \
        return n;                                                                             \
    }                                                                                         \
    DX_FN(xpc_##name##_create);                                                               \
    static of d_xpc_##name##_get_value(const struct xpc_##name *n) {                        \
        return n && n->base.type == &type_##name ? n->value : 0;                              \
    }                                                                                         \
    DX_FN(xpc_##name##_get_value)
NUMBER(int64, int64_t);
NUMBER(uint64, uint64_t);
NUMBER(double, double);

/* The two booleans are one object each, which programs compare with. */
struct xpc_bool { struct xpc_object base; bool value; };
static struct xpc_bool bool_true = {.base = {.object = DISPATCH_STATIC_OBJECT(DISPATCH_XPC), .type = &type_bool}, .value = true};
static struct xpc_bool bool_false = {.base = {.object = DISPATCH_STATIC_OBJECT(DISPATCH_XPC), .type = &type_bool}};
DX_EXPORT("__xpc_bool_true", &bool_true);
DX_EXPORT("__xpc_bool_false", &bool_false);
static void *d_xpc_bool_create(bool value) { return value ? &bool_true : &bool_false; }
DX_FN(xpc_bool_create);
static bool d_xpc_bool_get_value(const struct xpc_bool *b) { return b && b->base.type == &type_bool && b->value; }
DX_FN(xpc_bool_get_value);

struct xpc_data { struct xpc_object base; size_t length; uint8_t *bytes; };
static void data_dispose(struct dispatch_object *object) { free(((struct xpc_data *)object)->bytes); }
static void *d_xpc_data_create(const void *bytes, size_t length) {
    struct xpc_data *d = xpc_alloc(sizeof *d, &type_data, "OS_xpc_data", data_dispose);
    if (!(d->bytes = malloc(length ? length : 1))) dx_fatal("xpc: allocation failed");
    if (bytes && length) memcpy(d->bytes, bytes, length);
    d->length = bytes ? length : 0;
    return d;
}
DX_FN(xpc_data_create);
static size_t d_xpc_data_get_length(const struct xpc_data *d) { return d && d->base.type == &type_data ? d->length : 0; }
DX_FN(xpc_data_get_length);
static const void *d_xpc_data_get_bytes_ptr(const struct xpc_data *d) {
    return d && d->base.type == &type_data && d->length ? d->bytes : NULL;
}
DX_FN(xpc_data_get_bytes_ptr);

/* ---- arrays ---- */

struct xpc_array {
    struct xpc_object base;
    pthread_mutex_t lock;
    void **values;
    size_t count;
};
static bool is_array(const struct xpc_array *a) { return a && a->base.type == &type_array; }
static void array_dispose(struct dispatch_object *object) {
    struct xpc_array *a = (struct xpc_array *)object;
    for (size_t i = 0; i < a->count; i++) dispatch_object_release(a->values[i]);
    free(a->values);
    pthread_mutex_destroy(&a->lock);
}
#define XPC_ARRAY_APPEND ((size_t)-1)
static void d_xpc_array_set_value(struct xpc_array *a, size_t at, void *value) {
    if (!is_array(a)) return;
    if (!value) dx_fatal("xpc_array_set_value: the value may not be NULL");
    dispatch_object_retain(value);
    pthread_mutex_lock(&a->lock);
    void *old = NULL;
    if (at == XPC_ARRAY_APPEND) {
        void **grown = realloc(a->values, (a->count + 1) * sizeof *grown);
        if (!grown) dx_fatal("xpc: allocation failed");
        a->values = grown;
        a->values[a->count++] = value;
    } else if (at < a->count) {
        old = a->values[at];
        a->values[at] = value;
    } else dx_fatal("xpc_array_set_value: index %zu beyond bounds (%zu)", at, a->count);
    pthread_mutex_unlock(&a->lock);
    dispatch_object_release(old);
}
DX_FN(xpc_array_set_value);
static void d_xpc_array_append_value(struct xpc_array *a, void *value) { d_xpc_array_set_value(a, XPC_ARRAY_APPEND, value); }
DX_FN(xpc_array_append_value);
static void *d_xpc_array_create(void *const *values, size_t count) {
    struct xpc_array *a = xpc_alloc(sizeof *a, &type_array, "OS_xpc_array", array_dispose);
    pthread_mutex_init(&a->lock, NULL);
    for (size_t i = 0; values && i < count; i++) d_xpc_array_append_value(a, values[i]);
    return a;
}
DX_FN(xpc_array_create);
static size_t d_xpc_array_get_count(const struct xpc_array *a) { return is_array(a) ? a->count : 0; }
DX_FN(xpc_array_get_count);
static void *d_xpc_array_get_value(struct xpc_array *a, size_t at) {
    if (!is_array(a)) return NULL;
    pthread_mutex_lock(&a->lock);
    void *value = at < a->count ? a->values[at] : NULL;
    pthread_mutex_unlock(&a->lock);
    return value;
}
DX_FN(xpc_array_get_value);
static bool d_xpc_array_apply(struct xpc_array *a, void *block) {
    for (size_t i = 0; i < d_xpc_array_get_count(a); i++)
        if (!((bool (*)(void *, size_t, void *))(void *)((struct dx_block *)block)->invoke)(block, i, d_xpc_array_get_value(a, i))) return false;
    return true;
}
DX_FN(xpc_array_apply);

/* ---- dictionaries ---- */

static bool readable(const struct xpc_dictionary *d) { return d && (d->base.type == &type_dictionary || d->base.type == &type_error); }

static void dictionary_dispose(struct dispatch_object *object) {
    struct xpc_dictionary *d = (struct xpc_dictionary *)object;
    for (size_t i = 0; i < d->count; i++) {
        free(d->entries[i].key);
        dispatch_object_release(d->entries[i].value);
    }
    free(d->entries);
    pthread_mutex_destroy(&d->lock);
}
static void d_xpc_dictionary_set_value(struct xpc_dictionary *d, const char *key, void *value) {
    if (!d || d->base.type != &type_dictionary) return;
    pthread_mutex_lock(&d->lock);
    size_t i = 0;
    while (i < d->count && strcmp(d->entries[i].key, key)) i++;
    void *old = NULL;
    dispatch_object_retain(value);
    if (i < d->count) {
        old = d->entries[i].value;
        d->entries[i].value = value;
        if (!value) {
            free(d->entries[i].key);
            d->entries[i] = d->entries[--d->count];
        }
    } else if (value) {
        struct xpc_entry *grown = realloc(d->entries, (d->count + 1) * sizeof *grown);
        char *copy = strdup(key);
        if (!grown || !copy) dx_fatal("xpc: allocation failed");
        d->entries = grown;
        d->entries[d->count++] = (struct xpc_entry){copy, value};
    }
    pthread_mutex_unlock(&d->lock);
    dispatch_object_release(old);
}
DX_FN(xpc_dictionary_set_value);
static void *d_xpc_dictionary_create(const char *const *keys, void *const *values, size_t count) {
    struct xpc_dictionary *d = xpc_alloc(sizeof *d, &type_dictionary, "OS_xpc_dictionary", dictionary_dispose);
    pthread_mutex_init(&d->lock, NULL);
    for (size_t i = 0; keys && values && i < count; i++) d_xpc_dictionary_set_value(d, keys[i], values[i]);
    return d;
}
DX_FN(xpc_dictionary_create);
static void *d_xpc_dictionary_get_value(struct xpc_dictionary *d, const char *key) {
    void *value = NULL;
    if (!readable(d)) return NULL;
    pthread_mutex_lock(&d->lock);
    for (size_t i = 0; i < d->count; i++)
        if (!strcmp(d->entries[i].key, key)) value = d->entries[i].value;
    pthread_mutex_unlock(&d->lock);
    return value;
}
DX_FN(xpc_dictionary_get_value);
static size_t d_xpc_dictionary_get_count(struct xpc_dictionary *d) {
    if (!readable(d)) return 0;
    pthread_mutex_lock(&d->lock);
    size_t count = d->count;
    pthread_mutex_unlock(&d->lock);
    return count;
}
DX_FN(xpc_dictionary_get_count);
/* Goes through the values there are at the start: the block may change them. */
static bool d_xpc_dictionary_apply(struct xpc_dictionary *d, void *block) {
    if (!readable(d)) return true;
    pthread_mutex_lock(&d->lock);
    size_t count = d->count;
    struct xpc_entry *entries = dispatch_alloc((count + 1) * sizeof *entries);
    for (size_t i = 0; i < count; i++) {
        entries[i] = (struct xpc_entry){strdup(d->entries[i].key), d->entries[i].value};
        dispatch_object_retain(entries[i].value);
    }
    pthread_mutex_unlock(&d->lock);
    bool more = true;
    for (size_t i = 0; i < count; i++) {
        more = more && ((bool (*)(void *, const char *, void *))(void *)((struct dx_block *)block)->invoke)(block, entries[i].key, entries[i].value);
        free(entries[i].key);
        dispatch_object_release(entries[i].value);
    }
    free(entries);
    return more;
}
DX_FN(xpc_dictionary_apply);
#define DICTIONARY_VALUE(name, of)                                                                   \
    static void d_xpc_dictionary_set_##name(struct xpc_dictionary *d, const char *key, of value) {   \
        void *object = d_xpc_##name##_create(value);                                                 \
        d_xpc_dictionary_set_value(d, key, object);                                                  \
        dispatch_object_release(object);                                                             \
    }                                                                                                \
    DX_FN(xpc_dictionary_set_##name);                                                                \
    static of d_xpc_dictionary_get_##name(struct xpc_dictionary *d, const char *key) {             \
        return d_xpc_##name##_get_value(d_xpc_dictionary_get_value(d, key));                         \
    }                                                                                                \
    DX_FN(xpc_dictionary_get_##name)
DICTIONARY_VALUE(int64, int64_t);
DICTIONARY_VALUE(uint64, uint64_t);
DICTIONARY_VALUE(double, double);
DICTIONARY_VALUE(bool, bool);
static void d_xpc_dictionary_set_string(struct xpc_dictionary *d, const char *key, const char *text) {
    void *value = d_xpc_string_create(text);
    d_xpc_dictionary_set_value(d, key, value);
    dispatch_object_release(value);
}
DX_FN(xpc_dictionary_set_string);
static const char *d_xpc_dictionary_get_string(struct xpc_dictionary *d, const char *key) {
    return d_xpc_string_get_string_ptr(d_xpc_dictionary_get_value(d, key));
}
DX_FN(xpc_dictionary_get_string);

/* ---- connections ---- */

struct xpc_connection {
    struct xpc_object base;
    char *name;
    pthread_mutex_t lock;
    struct dispatch_queue *queue; /* a serial one, targeting the program's */
    void *handler;
    bool resumed, told;
};
struct delivery { struct xpc_connection *connection; void *block, *event; };

static void connection_dispose(struct dispatch_object *object) {
    struct xpc_connection *c = (struct xpc_connection *)object;
    if (c->handler) dx_block_release(c->handler);
    dispatch_object_release(c->queue);
    pthread_mutex_destroy(&c->lock);
    free(c->name);
}
static void deliver(void *context) {
    struct delivery *d = context;
    if (d->event) ((void (*)(void *, void *))((struct dx_block *)d->block)->invoke)(d->block, d->event);
    else dispatch_invoke_block(d->block);
    dx_block_release(d->block);
    dispatch_object_release(d->connection);
    free(d);
}
static void submit(struct xpc_connection *c, const void *block, void *event) {
    struct delivery *d = dispatch_alloc(sizeof *d);
    dispatch_object_retain(c);
    *d = (struct delivery){c, dispatch_copy_block(block), event};
    dispatch_submit(c->queue, d, deliver);
}
/* Once started, the handler hears that nobody is there: once. */
static void tell(struct xpc_connection *c) {
    pthread_mutex_lock(&c->lock);
    if (c->resumed && c->handler && !c->told) {
        c->told = true;
        submit(c, c->handler, &error_invalid);
    }
    pthread_mutex_unlock(&c->lock);
}
static void *d_xpc_connection_create(const char *name, struct dispatch_queue *target) {
    struct xpc_connection *c = xpc_alloc(sizeof *c, &type_connection, "OS_xpc_connection", connection_dispose);
    c->name = name ? strdup(name) : NULL;
    c->queue = dispatch_serial_queue("com.apple.xpc.connection", target);
    pthread_mutex_init(&c->lock, NULL);
    return c;
}
DX_FN(xpc_connection_create);
static void *d_xpc_connection_create_mach_service(const char *name, struct dispatch_queue *target, uint64_t flags) {
    (void)flags;
    dx_log(1, "xpc: no service named %s", name);
    return d_xpc_connection_create(name, target);
}
DX_FN(xpc_connection_create_mach_service);
static const char *d_xpc_connection_get_name(const struct xpc_connection *c) { return c->name; }
DX_FN(xpc_connection_get_name);
static void d_xpc_connection_set_event_handler(struct xpc_connection *c, const void *block) {
    void *copy = dispatch_copy_block(block);
    pthread_mutex_lock(&c->lock);
    void *old = c->handler;
    c->handler = copy;
    pthread_mutex_unlock(&c->lock);
    if (old) dx_block_release(old);
    tell(c);
}
DX_FN(xpc_connection_set_event_handler);
static void d_xpc_connection_resume(struct xpc_connection *c) {
    pthread_mutex_lock(&c->lock);
    c->resumed = true;
    pthread_mutex_unlock(&c->lock);
    tell(c);
}
DX_FN(xpc_connection_resume);
DX_EXPORT("_xpc_connection_activate", d_xpc_connection_resume);
/* Cancelling is heard of like the service's absence, unless that was already. */
static void d_xpc_connection_cancel(struct xpc_connection *c) { d_xpc_connection_resume(c); }
DX_FN(xpc_connection_cancel);
static void d_xpc_connection_send_message(struct xpc_connection *c, void *message) { (void)c, (void)message; }
DX_FN(xpc_connection_send_message);
static void d_xpc_connection_send_barrier(struct xpc_connection *c, const void *block) { submit(c, block, NULL); }
DX_FN(xpc_connection_send_barrier);
static void d_xpc_connection_send_message_with_reply(struct xpc_connection *c, void *message, struct dispatch_queue *queue,
                                                     const void *block) {
    (void)message;
    struct delivery *d = dispatch_alloc(sizeof *d);
    dispatch_object_retain(c);
    *d = (struct delivery){c, dispatch_copy_block(block), &error_invalid};
    dispatch_submit(queue ? queue : c->queue, d, deliver);
}
DX_FN(xpc_connection_send_message_with_reply);
static void *d_xpc_connection_send_message_with_reply_sync(struct xpc_connection *c, void *message) {
    (void)c, (void)message;
    return &error_invalid;
}
DX_FN(xpc_connection_send_message_with_reply_sync);

__attribute__((constructor(110))) static void xpc_init(void) {
    dispatch_object_class("OS_xpc_object", "OS_dispatch_object");
    void *isa = dispatch_object_class("OS_xpc_error", "OS_xpc_object");
    struct xpc_dictionary *const errors[] = {&error_invalid, &error_interrupted, &error_termination};
    static const char *const texts[] = {"Connection invalid", "Connection interrupted", "Termination imminent"};
    for (int i = 0; i < 3; i++) {
        errors[i]->base.object.isa = isa;
        errors[i]->entries = dispatch_alloc(sizeof *errors[i]->entries);
        *errors[i]->entries = (struct xpc_entry){(char *)key_description, d_xpc_string_create(texts[i])};
        errors[i]->count = 1;
    }
    bool_true.base.object.isa = bool_false.base.object.isa = dispatch_object_class("OS_xpc_bool", "OS_xpc_object");
}
