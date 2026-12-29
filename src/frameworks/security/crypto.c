#include "crypto.h"

#include <dlfcn.h>
#include <pthread.h>
#include <string.h>

#include "sec.h"

static struct crypto calls;
static bool found;
static void find(void) {
    void *library = dlopen("libcrypto.so.3", RTLD_NOW | RTLD_LOCAL);
    found = library != NULL;
#define FIND(result, name, arguments) if (found) found = (*(void **)&calls.name = dlsym(library, #name)) != NULL;
    CRYPTO_CALLS(FIND)
#undef FIND
    if (!found) dx_log(0, "security: keys need OpenSSL 3 (libcrypto.so.3), which is not on this machine");
}
const struct crypto *crypto_host(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, find);
    return found ? &calls : NULL;
}

struct cf_data *crypto_der(int (*encode)(const void *, uint8_t **), const void *object) {
    int size = encode(object, NULL);
    uint8_t *der = size > 0 ? malloc((size_t)size) : NULL, *end = der;
    if (!der) return NULL;
    struct cf_data *data = encode(object, &end) == size ? d_CFDataCreate(NULL, der, size) : NULL;
    explicit_bzero(der, (size_t)size);
    free(der);
    return data;
}

struct cf_data *crypto_drain(void *bio) {
    size_t n = calls.BIO_ctrl_pending(bio);
    uint8_t *bytes = malloc(n + 1);
    int got = bytes ? calls.BIO_read(bio, bytes, (int)n) : 0;
    struct cf_data *data = got > 0 ? d_CFDataCreate(NULL, bytes, got) : NULL;
    if (bytes) explicit_bzero(bytes, n);
    free(bytes);
    calls.BIO_free(bio);
    return data;
}
