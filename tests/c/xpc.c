/* XPC objects, and a connection to a service that is not there. */
#include "darwin.h"

typedef void *xpc;
extern const char _xpc_type_dictionary[], _xpc_type_string[], _xpc_type_connection[], _xpc_type_error[], _xpc_type_date[];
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

int main(void) {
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
