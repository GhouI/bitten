/* XPC objects, and a connection to a service that is not there. */
#include "darwin.h"

typedef void *xpc;
extern const char _xpc_type_dictionary[], _xpc_type_string[], _xpc_type_connection[], _xpc_type_error[], _xpc_type_date[];
extern const char _xpc_type_array[], _xpc_type_bool[], _xpc_type_int64[], _xpc_type_data[], _xpc_bool_true[];
extern const char _xpc_error_connection_invalid[];
extern const char *const _xpc_error_key_description;
xpc xpc_dictionary_create(const char *const *, const xpc *, size_t), xpc_dictionary_get_value(xpc, const char *);
void xpc_dictionary_set_value(xpc, const char *, xpc), xpc_dictionary_set_string(xpc, const char *, const char *);
const char *xpc_dictionary_get_string(xpc, const char *), *xpc_connection_get_name(xpc);
size_t xpc_dictionary_get_count(xpc);
xpc xpc_string_create(const char *), xpc_date_create_from_current(void), xpc_retain(xpc);
void xpc_release(xpc);
const void *xpc_get_type(xpc);
xpc xpc_connection_create_mach_service(const char *, void *, uint64_t);
void xpc_connection_set_event_handler(xpc, void (^)(xpc)), xpc_connection_resume(xpc), xpc_connection_cancel(xpc);
void xpc_connection_send_message(xpc, xpc), xpc_connection_send_barrier(xpc, void (^)(void));
void xpc_connection_send_message_with_reply(xpc, xpc, void *, void (^)(xpc));
xpc xpc_connection_send_message_with_reply_sync(xpc, xpc);
void *dispatch_semaphore_create(long);
long dispatch_semaphore_signal(void *), dispatch_semaphore_wait(void *, uint64_t);
uint64_t dispatch_time(uint64_t, int64_t);

xpc xpc_array_create(const xpc *, size_t), xpc_array_get_value(xpc, size_t), xpc_bool_create(_Bool), xpc_int64_create(int64_t);
xpc xpc_uint64_create(uint64_t), xpc_double_create(double), xpc_data_create(const void *, size_t);
void xpc_array_set_value(xpc, size_t, xpc), xpc_dictionary_set_bool(xpc, const char *, _Bool);
size_t xpc_array_get_count(xpc), xpc_data_get_length(xpc);
const void *xpc_data_get_bytes_ptr(xpc);
_Bool xpc_bool_get_value(xpc), xpc_dictionary_get_bool(xpc, const char *);
int64_t xpc_int64_get_value(xpc);
uint64_t xpc_uint64_get_value(xpc);
double xpc_double_get_value(xpc);
_Bool xpc_array_apply(xpc, _Bool (^)(size_t, xpc)), xpc_dictionary_apply(xpc, _Bool (^)(const char *, xpc));

static void values(void) {
    xpc n = xpc_int64_create(-5), u = xpc_uint64_create(~0ull), f = xpc_double_create(2.5), data = xpc_data_create("abc", 3);
    CHECK(xpc_int64_get_value(n) == -5 && xpc_uint64_get_value(u) == ~0ull && xpc_double_get_value(f) == 2.5);
    CHECK(xpc_get_type(n) == _xpc_type_int64 && xpc_int64_get_value(u) == 0); /* another type has no such value */
    CHECK(xpc_get_type(data) == _xpc_type_data && xpc_data_get_length(data) == 3 && !memcmp(xpc_data_get_bytes_ptr(data), "abc", 3));
    CHECK(xpc_bool_create(1) == (xpc)_xpc_bool_true && xpc_get_type(xpc_bool_create(0)) == _xpc_type_bool && !xpc_bool_get_value(xpc_bool_create(0)));
    xpc list = xpc_array_create(&n, 1);
    xpc_array_set_value(list, -1, u); /* XPC_ARRAY_APPEND */
    xpc_array_set_value(list, 0, f);
    xpc_release(n), xpc_release(u), xpc_release(f);
    CHECK(xpc_get_type(list) == _xpc_type_array && xpc_array_get_count(list) == 2);
    CHECK(xpc_double_get_value(xpc_array_get_value(list, 0)) == 2.5 && !xpc_array_get_value(list, 2));
    __block int seen = 0;
    CHECK(!xpc_array_apply(list, ^_Bool(size_t i, xpc value) { seen++; return i < 0; }) && seen == 1);
    CHECK(xpc_array_apply(list, ^_Bool(size_t i, xpc value) { seen += value == xpc_array_get_value(list, i); return 1; }) && seen == 3);
    xpc d = xpc_dictionary_create(NULL, NULL, 0);
    xpc_dictionary_set_value(d, "list", list);
    xpc_dictionary_set_value(d, "data", data);
    xpc_dictionary_set_bool(d, "yes", 1);
    xpc_release(list), xpc_release(data);
    CHECK(xpc_dictionary_get_bool(d, "yes") && !xpc_dictionary_get_bool(d, "list"));
    seen = 0;
    CHECK(xpc_dictionary_apply(d, ^_Bool(const char *key, xpc value) { seen++; xpc_dictionary_set_value(d, key, NULL); return 1; }));
    CHECK(seen == 3 && xpc_dictionary_get_count(d) == 0);
    xpc_release(d);
}

int main(void) {
    values();
    xpc a = xpc_string_create("one");
    const char *keys[] = {"a"};
    xpc d = xpc_dictionary_create(keys, &a, 1);
    CHECK(xpc_get_type(d) == _xpc_type_dictionary && xpc_get_type(a) == _xpc_type_string);
    xpc_release(a); /* the dictionary keeps it */
    CHECK(xpc_dictionary_get_count(d) == 1 && !strcmp(xpc_dictionary_get_string(d, "a"), "one"));
    xpc_dictionary_set_string(d, "a", "two");
    xpc_dictionary_set_string(d, "b", "three");
    CHECK(xpc_dictionary_get_count(d) == 2 && !strcmp(xpc_dictionary_get_string(d, "a"), "two"));
    xpc_dictionary_set_value(d, "a", NULL);
    CHECK(xpc_dictionary_get_count(d) == 1 && !xpc_dictionary_get_value(d, "a") && !xpc_dictionary_get_string(d, "c"));
    xpc date = xpc_date_create_from_current();
    CHECK(xpc_get_type(date) == _xpc_type_date);
    xpc_release(date);

    void *done = dispatch_semaphore_create(0);
    uint64_t soon = dispatch_time(0, 5000000000ll);
    __block int told = 0;
    xpc c = xpc_connection_create_mach_service("test.nobody", NULL, 0);
    CHECK(xpc_get_type(c) == _xpc_type_connection && !strcmp(xpc_connection_get_name(c), "test.nobody"));
    xpc_connection_set_event_handler(c, ^(xpc event) {
        told += event == (xpc)_xpc_error_connection_invalid && xpc_get_type(event) == _xpc_type_error;
    });
    xpc_connection_send_message(c, d);
    CHECK(told == 0); /* nothing before it is resumed */
    xpc_connection_resume(c);
    xpc_connection_send_barrier(c, ^{ dispatch_semaphore_signal(done); });
    CHECK(!dispatch_semaphore_wait(done, soon) && told == 1);
    xpc_connection_send_message_with_reply(c, d, NULL, ^(xpc reply) {
        if (!strcmp(xpc_dictionary_get_string(reply, _xpc_error_key_description), "Connection invalid")) dispatch_semaphore_signal(done);
    });
    CHECK(!dispatch_semaphore_wait(done, soon));
    CHECK(xpc_connection_send_message_with_reply_sync(c, d) == (xpc)_xpc_error_connection_invalid);
    xpc_connection_cancel(c);
    xpc_connection_send_barrier(c, ^{ dispatch_semaphore_signal(done); });
    CHECK(!dispatch_semaphore_wait(done, soon) && told == 1); /* told once only */
    xpc_release(c);
    xpc_release(d);
    printf("xpc ok\n");
    return 0;
}
