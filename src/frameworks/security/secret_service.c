/* The key that protects the login keychain, kept by the desktop's Secret
 * Service (GNOME Keyring, KWallet, KeePassXC) and reached with the host's
 * libdbus, loaded when first needed. Each request has a connection of its
 * own, so a keyring that is locked or stopped counts from the next one on. */
#include <dlfcn.h>
#include <pthread.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "store.h"

/* ---- libdbus (ABI-stable since 1.0) ---- */

struct dbus_error { const char *name, *message; unsigned bits; void *more; };
struct dbus_iter { void *opaque[16]; };
#define DBUS_CALLS(X)                                                                                                        \
    X(void, dbus_error_init, (struct dbus_error *))                                                                          \
    X(void, dbus_error_free, (struct dbus_error *))                                                                          \
    X(void *, dbus_connection_open_private, (const char *, struct dbus_error *))                                            \
    X(unsigned, dbus_bus_register, (void *, struct dbus_error *))                                                           \
    X(void, dbus_bus_add_match, (void *, const char *, struct dbus_error *))                                                \
    X(void, dbus_connection_set_exit_on_disconnect, (void *, unsigned))                                                     \
    X(void, dbus_connection_set_change_sigpipe, (unsigned))                                                                 \
    X(void, dbus_connection_close, (void *))                                                                                \
    X(void, dbus_connection_unref, (void *))                                                                                \
    X(unsigned, dbus_connection_read_write, (void *, int))                                                                  \
    X(void *, dbus_connection_pop_message, (void *))                                                                        \
    X(void *, dbus_connection_send_with_reply_and_block, (void *, void *, int, struct dbus_error *))                       \
    X(void *, dbus_message_new_method_call, (const char *, const char *, const char *, const char *))                      \
    X(void, dbus_message_unref, (void *))                                                                                   \
    X(unsigned, dbus_message_is_signal, (void *, const char *, const char *))                                               \
    X(unsigned, dbus_message_has_path, (void *, const char *))                                                              \
    X(unsigned, dbus_message_iter_init, (void *, struct dbus_iter *))                                                       \
    X(void, dbus_message_iter_init_append, (void *, struct dbus_iter *))                                                    \
    X(int, dbus_message_iter_get_arg_type, (struct dbus_iter *))                                                            \
    X(void, dbus_message_iter_get_basic, (struct dbus_iter *, void *))                                                      \
    X(void, dbus_message_iter_get_fixed_array, (struct dbus_iter *, void *, int *))                                         \
    X(unsigned, dbus_message_iter_next, (struct dbus_iter *))                                                               \
    X(void, dbus_message_iter_recurse, (struct dbus_iter *, struct dbus_iter *))                                            \
    X(unsigned, dbus_message_iter_append_basic, (struct dbus_iter *, int, const void *))                                    \
    X(unsigned, dbus_message_iter_append_fixed_array, (struct dbus_iter *, int, const void *, int))                         \
    X(unsigned, dbus_message_iter_open_container, (struct dbus_iter *, int, const char *, struct dbus_iter *))              \
    X(unsigned, dbus_message_iter_close_container, (struct dbus_iter *, struct dbus_iter *))
static struct {
#define FIELD(result, name, arguments) result (*name) arguments;
    DBUS_CALLS(FIELD)
#undef FIELD
} d;
static bool loaded;
static void load(void) {
    void *library = dlopen("libdbus-1.so.3", RTLD_NOW | RTLD_LOCAL);
    loaded = library != NULL;
#define FIND(result, name, arguments) if (loaded) loaded = (*(void **)&d.name = dlsym(library, #name)) != NULL;
    DBUS_CALLS(FIND)
#undef FIND
    if (loaded) d.dbus_connection_set_change_sigpipe(false); /* the program's own business */
    else dx_log(0, "security: a Secret Service is asked with libdbus-1.so.3, which is not on this machine");
}

#define SERVICE "org.freedesktop.secrets"
#define ROOT "/org/freedesktop/secrets"
#define SECRET "org.freedesktop.Secret."
enum { PATHS = 16, PATH_SIZE = 256, PATIENCE = 25000 /* ms, for what asks nobody */, STEPS = 8 };
enum { NO_OBJECT = 2 }; /* beside SERVICE_ABSENT and the errors */
typedef char object_path[PATH_SIZE];
struct paths { int count; object_path list[PATHS]; };
struct bus { void *connection; object_path session; };

/* The session's bus, without starting one. */
static bool address(char *out, size_t size) {
    const char *given = getenv("DBUS_SESSION_BUS_ADDRESS"), *folder = getenv("XDG_RUNTIME_DIR");
    if (given) return (size_t)snprintf(out, size, "%s", given) < size && *given;
    char path[108];
    struct stat st;
    if (!folder || *folder != '/' || (size_t)snprintf(path, sizeof path, "%s/bus", folder) >= sizeof path) return false;
    if (stat(path, &st) || !S_ISSOCK(st.st_mode) || st.st_uid != getuid()) return false;
    return (size_t)snprintf(out, size, "unix:path=%s", path) < size;
}
static void leave(struct bus *b) {
    if (!b->connection) return;
    d.dbus_connection_close(b->connection);
    d.dbus_connection_unref(b->connection);
}
static bool join(struct bus *b) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    char where[1024];
    *b = (struct bus){0};
    if (!address(where, sizeof where)) return false;
    pthread_once(&once, load);
    if (!loaded) return false;
    struct dbus_error error;
    d.dbus_error_init(&error);
    b->connection = d.dbus_connection_open_private(where, &error);
    if (b->connection) {
        d.dbus_connection_set_exit_on_disconnect(b->connection, false);
        if (!d.dbus_bus_register(b->connection, &error)) {
            leave(b);
            b->connection = NULL;
        }
    }
    d.dbus_error_free(&error);
    return b->connection;
}

/* ---- messages ---- */

static void *request(const char *path, const char *interface, const char *method, struct dbus_iter *arguments) {
    void *m = d.dbus_message_new_method_call(SERVICE, path, interface, method);
    if (!m) dx_fatal("out of memory");
    d.dbus_message_iter_init_append(m, arguments);
    return m;
}
static void add_text(struct dbus_iter *to, int type, const char *text) { d.dbus_message_iter_append_basic(to, type, &text); }
/* The reply, with `result` at its first value, or NULL and why. */
static void *ask(struct bus *b, void *message, struct dbus_iter *result, int32_t *status) {
    struct dbus_error error;
    d.dbus_error_init(&error);
    void *reply = d.dbus_connection_send_with_reply_and_block(b->connection, message, PATIENCE, &error);
    d.dbus_message_unref(message);
    *status = 0;
    if (reply) d.dbus_message_iter_init(reply, result);
    else {
        static const char spawn[] = "org.freedesktop.DBus.Error.Spawn.";
        const char *name = error.name ? error.name : "";
        bool absent = !strcmp(name, "org.freedesktop.DBus.Error.ServiceUnknown") || !strcmp(name, "org.freedesktop.DBus.Error.NameHasNoOwner") ||
                      !strncmp(name, spawn, sizeof spawn - 1);
        bool missing = !strcmp(name, "org.freedesktop.DBus.Error.UnknownMethod") || !strcmp(name, "org.freedesktop.DBus.Error.UnknownObject") ||
                       !strcmp(name, SECRET "Error.NoSuchObject");
        *status = absent ? SERVICE_ABSENT : missing ? NO_OBJECT : !strcmp(name, SECRET "Error.IsLocked") ? INTERACTION_NOT_ALLOWED : NOT_AVAILABLE;
        dx_log(1, "security: the Secret Service answered %s", name);
    }
    d.dbus_error_free(&error);
    return reply;
}
/* An object's path, and past it; "/" stands for none. */
static bool take_path(struct dbus_iter *from, object_path out) {
    const char *path = "/";
    *out = 0;
    if (d.dbus_message_iter_get_arg_type(from) != 'o') return false;
    d.dbus_message_iter_get_basic(from, &path);
    d.dbus_message_iter_next(from);
    if (!strcmp(path, "/") || strlen(path) >= PATH_SIZE) return false;
    strcpy(out, path);
    return true;
}
static void take_paths(struct dbus_iter *from, struct paths *out) {
    struct dbus_iter each;
    out->count = 0;
    if (d.dbus_message_iter_get_arg_type(from) != 'a') return;
    d.dbus_message_iter_recurse(from, &each);
    while (out->count < PATHS && d.dbus_message_iter_get_arg_type(&each) == 'o')
        if (take_path(&each, out->list[out->count])) out->count++;
    d.dbus_message_iter_next(from);
}
static void add_attributes(struct dbus_iter *to) {
    static const char *const pairs[][2] = {{"xdg:schema", "org.bitten.Keychain"}, {"application", "bitten"}};
    struct dbus_iter all, one;
    d.dbus_message_iter_open_container(to, 'a', "{ss}", &all);
    for (int i = 0; i < 2; i++) {
        d.dbus_message_iter_open_container(&all, 'e', NULL, &one);
        add_text(&one, 's', pairs[i][0]);
        add_text(&one, 's', pairs[i][1]);
        d.dbus_message_iter_close_container(&all, &one);
    }
    d.dbus_message_iter_close_container(to, &all);
}
/* {name: value} of properties: a label and, for an item, the attributes. */
static void add_properties(struct dbus_iter *to, const char *label_name, const char *label, const char *attributes_name) {
    struct dbus_iter all, one, value;
    d.dbus_message_iter_open_container(to, 'a', "{sv}", &all);
    d.dbus_message_iter_open_container(&all, 'e', NULL, &one);
    add_text(&one, 's', label_name);
    d.dbus_message_iter_open_container(&one, 'v', "s", &value);
    add_text(&value, 's', label);
    d.dbus_message_iter_close_container(&one, &value);
    d.dbus_message_iter_close_container(&all, &one);
    if (attributes_name) {
        d.dbus_message_iter_open_container(&all, 'e', NULL, &one);
        add_text(&one, 's', attributes_name);
        d.dbus_message_iter_open_container(&one, 'v', "a{ss}", &value);
        add_attributes(&value);
        d.dbus_message_iter_close_container(&one, &value);
        d.dbus_message_iter_close_container(&all, &one);
    }
    d.dbus_message_iter_close_container(to, &all);
}

/* ---- the service ---- */

/* Secrets cross the bus as they are: it is a socket of the user's own, and
 * who can listen there can ask for them as well. Never the first request:
 * GNOME Keyring can crash on one from a program it has not heard of yet. */
static int32_t open_session(struct bus *b) {
    if (*b->session) return 0;
    struct dbus_iter i, value;
    int32_t status;
    void *m = request(ROOT, SECRET "Service", "OpenSession", &i);
    add_text(&i, 's', "plain");
    d.dbus_message_iter_open_container(&i, 'v', "s", &value);
    add_text(&value, 's', "");
    d.dbus_message_iter_close_container(&i, &value);
    void *reply = ask(b, m, &i, &status);
    if (!reply) return status;
    d.dbus_message_iter_next(&i);
    if (!take_path(&i, b->session)) status = NOT_AVAILABLE;
    d.dbus_message_unref(reply);
    return status;
}
static int32_t search(struct bus *b, struct paths *open, struct paths *locked) {
    struct dbus_iter i;
    int32_t status;
    void *m = request(ROOT, SECRET "Service", "SearchItems", &i);
    add_attributes(&i);
    void *reply = ask(b, m, &i, &status);
    if (!reply) return status;
    take_paths(&i, open);
    take_paths(&i, locked);
    d.dbus_message_unref(reply);
    return 0;
}
/* The key is kept as text, which every keyring's window can show. */
static bool from_text(const char *text, int length, uint8_t key[STORE_KEY_SIZE]) {
    if (length != 2 * STORE_KEY_SIZE) return false;
    for (int i = 0; i < length; i++) {
        const char *digits = "0123456789abcdef", *at = text[i] ? strchr(digits, text[i]) : NULL;
        if (!at) return false;
        key[i / 2] = (uint8_t)(key[i / 2] << 4 | (at - digits));
    }
    return true;
}
static int32_t read_key(struct bus *b, const char *item, uint8_t key[STORE_KEY_SIZE], bool *good) {
    struct dbus_iter i, secret, bytes;
    int32_t status;
    *good = false;
    void *m = request(item, SECRET "Item", "GetSecret", &i);
    add_text(&i, 'o', b->session);
    void *reply = ask(b, m, &i, &status);
    if (!reply) return status;
    if (d.dbus_message_iter_get_arg_type(&i) == 'r') {
        const char *text = NULL;
        int length = 0;
        d.dbus_message_iter_recurse(&i, &secret); /* session, parameters, value, type */
        if (d.dbus_message_iter_next(&secret) && d.dbus_message_iter_next(&secret) && d.dbus_message_iter_get_arg_type(&secret) == 'a') {
            d.dbus_message_iter_recurse(&secret, &bytes);
            if (d.dbus_message_iter_get_arg_type(&bytes) == 'y') d.dbus_message_iter_get_fixed_array(&bytes, &text, &length);
            *good = from_text(text, length, key);
        }
    }
    d.dbus_message_unref(reply);
    return 0;
}

/* Has the service put its question to the user, and waits for the answer. */
static int32_t prompt(struct bus *b, const char *path, bool interact) {
    struct dbus_iter i;
    int32_t status;
    if (!interact) {
        void *reply = ask(b, request(path, SECRET "Prompt", "Dismiss", &i), &i, &status);
        if (reply) d.dbus_message_unref(reply);
        return INTERACTION_NOT_ALLOWED;
    }
    struct dbus_error error;
    d.dbus_error_init(&error);
    d.dbus_bus_add_match(b->connection, "type='signal',interface='" SECRET "Prompt',member='Completed'", &error);
    d.dbus_bus_add_match(b->connection, "type='signal',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='" SERVICE "'", &error);
    d.dbus_error_free(&error);
    void *m = request(path, SECRET "Prompt", "Prompt", &i);
    add_text(&i, 's', "");
    void *reply = ask(b, m, &i, &status);
    if (!reply) return status;
    d.dbus_message_unref(reply);
    for (;;) {
        while ((m = d.dbus_connection_pop_message(b->connection))) {
            bool answered = d.dbus_message_is_signal(m, SECRET "Prompt", "Completed") && d.dbus_message_has_path(m, path);
            bool gone = d.dbus_message_is_signal(m, "org.freedesktop.DBus", "NameOwnerChanged");
            unsigned dismissed = true;
            if (answered && d.dbus_message_iter_init(m, &i) && d.dbus_message_iter_get_arg_type(&i) == 'b') d.dbus_message_iter_get_basic(&i, &dismissed);
            d.dbus_message_unref(m);
            if (answered) return dismissed ? USER_CANCELED : 0;
            if (gone) return NOT_AVAILABLE;
        }
        if (!d.dbus_connection_read_write(b->connection, -1)) return NOT_AVAILABLE;
    }
}
static int32_t unlock(struct bus *b, const struct paths *objects, bool interact) {
    struct dbus_iter i, list;
    struct paths done;
    object_path question;
    int32_t status;
    void *m = request(ROOT, SECRET "Service", "Unlock", &i);
    d.dbus_message_iter_open_container(&i, 'a', "o", &list);
    for (int k = 0; k < objects->count; k++) add_text(&list, 'o', objects->list[k]);
    d.dbus_message_iter_close_container(&i, &list);
    void *reply = ask(b, m, &i, &status);
    if (!reply) return status;
    take_paths(&i, &done);
    bool asks = take_path(&i, question);
    d.dbus_message_unref(reply);
    return asks ? prompt(b, question, interact) : done.count ? 0 : INTERACTION_NOT_ALLOWED;
}
/* The collection that new items go to; its count is 0 when there is none. */
static int32_t default_collection(struct bus *b, struct paths *collection, bool *locked) {
    struct dbus_iter i, value;
    int32_t status;
    void *m = request(ROOT, SECRET "Service", "ReadAlias", &i);
    add_text(&i, 's', "default");
    void *reply = ask(b, m, &i, &status);
    if (!reply) return status;
    collection->count = take_path(&i, collection->list[0]);
    d.dbus_message_unref(reply);
    if (!collection->count) return 0;
    m = request(collection->list[0], "org.freedesktop.DBus.Properties", "Get", &i);
    add_text(&i, 's', SECRET "Collection");
    add_text(&i, 's', "Locked");
    if (!(reply = ask(b, m, &i, &status))) return status;
    unsigned is = false;
    if (d.dbus_message_iter_get_arg_type(&i) == 'v') {
        d.dbus_message_iter_recurse(&i, &value);
        if (d.dbus_message_iter_get_arg_type(&value) == 'b') d.dbus_message_iter_get_basic(&value, &is);
    }
    *locked = is;
    d.dbus_message_unref(reply);
    return 0;
}
/* What creates something answers with it, or with a question to the user. */
static int32_t created(struct bus *b, void *message, bool interact) {
    struct dbus_iter i;
    object_path made, question;
    int32_t status;
    void *reply = ask(b, message, &i, &status);
    if (!reply) return status;
    take_path(&i, made);
    bool asks = take_path(&i, question);
    d.dbus_message_unref(reply);
    return asks ? prompt(b, question, interact) : *made ? 0 : NOT_AVAILABLE;
}
static int32_t create_collection(struct bus *b, bool interact) {
    struct dbus_iter i;
    void *m = request(ROOT, SECRET "Service", "CreateCollection", &i);
    add_properties(&i, SECRET "Collection.Label", "Default", NULL);
    add_text(&i, 's', "default");
    return created(b, m, interact);
}
static int32_t create_key(struct bus *b, const char *collection, bool interact) {
    uint8_t key[STORE_KEY_SIZE];
    char text[2 * STORE_KEY_SIZE + 1];
    if (getentropy(key, sizeof key)) return NOT_AVAILABLE;
    for (int k = 0; k < STORE_KEY_SIZE; k++) sprintf(text + 2 * k, "%02x", key[k]);
    struct dbus_iter i, secret, bytes;
    const char *value = text;
    unsigned replace = false;
    void *m = request(collection, SECRET "Collection", "CreateItem", &i);
    add_properties(&i, SECRET "Item.Label", "bitten keychain key", SECRET "Item.Attributes");
    d.dbus_message_iter_open_container(&i, 'r', NULL, &secret);
    add_text(&secret, 'o', b->session);
    d.dbus_message_iter_open_container(&secret, 'a', "y", &bytes);
    d.dbus_message_iter_close_container(&secret, &bytes);
    d.dbus_message_iter_open_container(&secret, 'a', "y", &bytes);
    d.dbus_message_iter_append_fixed_array(&bytes, 'y', &value, 2 * STORE_KEY_SIZE);
    d.dbus_message_iter_close_container(&secret, &bytes);
    add_text(&secret, 's', "text/plain");
    d.dbus_message_iter_close_container(&i, &secret);
    d.dbus_message_iter_append_basic(&i, 'b', &replace);
    explicit_bzero(key, sizeof key);
    explicit_bzero(text, sizeof text);
    return created(b, m, interact);
}

/* Goes on from what is found until there is a key: a new one counts once
 * the service has given it back. */
static int32_t find_keys(struct bus *b, bool interact, bool create, uint8_t keys[STORE_KEYS][STORE_KEY_SIZE], int *count) {
    struct paths open, locked, collection;
    bool shut = false;
    int32_t status = 0;
    for (int step = 0; (!status || status == NO_OBJECT) && step < STEPS; step++) {
        if (status) usleep(5000u << step); /* another program's new key is found before it can be read */
        if ((status = search(b, &open, &locked))) continue;
        for (int k = 0; !status && k < open.count && *count < STORE_KEYS; k++) {
            bool good = false;
            if (!(status = open_session(b))) status = read_key(b, open.list[k], keys[*count], &good);
            *count += good;
        }
        if (status == NO_OBJECT) continue;
        if (status || *count) return status;
        if (locked.count) {
            status = unlock(b, &locked, interact);
            continue;
        }
        if ((status = default_collection(b, &collection, &shut))) continue;
        if (collection.count && shut) status = unlock(b, &collection, interact); /* its items may not have shown */
        else if (!create) return 0;
        else if (!collection.count && !interact) status = INTERACTION_NOT_ALLOWED; /* it would need a password */
        else if (!collection.count) status = create_collection(b, interact);
        else if (!(status = open_session(b))) status = create_key(b, collection.list[0], interact);
    }
    return status && status != NO_OBJECT ? status : NOT_AVAILABLE;
}
int32_t sec_service_keys(bool interact, bool create, uint8_t keys[STORE_KEYS][STORE_KEY_SIZE], int *count) {
    static pthread_mutex_t one_question = PTHREAD_MUTEX_INITIALIZER;
    struct bus b;
    *count = 0;
    if (!join(&b)) return SERVICE_ABSENT;
    if (interact) pthread_mutex_lock(&one_question);
    int32_t status = find_keys(&b, interact, create, keys, count);
    if (interact) pthread_mutex_unlock(&one_question);
    leave(&b);
    return status;
}
