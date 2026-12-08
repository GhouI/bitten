/* libc++ ios_base's iword/pword return mutable, independent per-stream words.
 * Use side storage so the words work with both guest stream implementations
 * and the smaller built-in standard-stream objects. */
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

struct stream_words {
    void *stream;
    struct stream_words *next;
    long *iwords;
    size_t icap;
    void **pwords;
    size_t pcap;
};

static pthread_mutex_t words_lock = PTHREAD_MUTEX_INITIALIZER;
static struct stream_words *streams;

static struct stream_words *find_or_create(void *stream) {
    for (struct stream_words *w = streams; w; w = w->next)
        if (w->stream == stream) return w;
    struct stream_words *w = calloc(1, sizeof(*w));
    if (w) {
        w->stream = stream;
        w->next = streams;
        streams = w;
    }
    return w;
}

static void *grow_words(void *old, size_t *capacity, size_t need, size_t width) {
    if (need <= *capacity) return old;
    size_t next = *capacity * 2;
    if (next < need) next = need;
    if (next > SIZE_MAX / width) return NULL;
    void *p = realloc(old, next * width);
    if (!p) return NULL;
    memset((char *)p + *capacity * width, 0, (next - *capacity) * width);
    *capacity = next;
    return p;
}

static void set_badbit(void *self) {
    /* Darwin x86-64 libc++ ios_base::__rdstate_ and badbit. */
    *(uint32_t *)((char *)self + 0x20) |= 1u;
}

static long *d_ios_base_iword(void *self, int index) {
    long *words = NULL;
    if (index >= 0) {
        pthread_mutex_lock(&words_lock);
        struct stream_words *w = find_or_create(self);
        if (w) {
            words = grow_words(w->iwords, &w->icap, (size_t)index + 1, sizeof(*words));
            if (words) w->iwords = words;
        }
        pthread_mutex_unlock(&words_lock);
    }
    if (words) return &words[index];
    set_badbit(self);
    static _Thread_local long error_word;
    error_word = 0;
    return &error_word;
}
DX_EXPORT("__ZNSt3__18ios_base5iwordEi", d_ios_base_iword);

static void **d_ios_base_pword(void *self, int index) {
    void **words = NULL;
    if (index >= 0) {
        pthread_mutex_lock(&words_lock);
        struct stream_words *w = find_or_create(self);
        if (w) {
            words = grow_words(w->pwords, &w->pcap, (size_t)index + 1, sizeof(*words));
            if (words) w->pwords = words;
        }
        pthread_mutex_unlock(&words_lock);
    }
    if (words) return &words[index];
    set_badbit(self);
    static _Thread_local void *error_word;
    error_word = NULL;
    return &error_word;
}
DX_EXPORT("__ZNSt3__18ios_base5pwordEi", d_ios_base_pword);

void dx_cxx_ios_free_words(void *self) {
    pthread_mutex_lock(&words_lock);
    struct stream_words **slot = &streams;
    while (*slot && (*slot)->stream != self) slot = &(*slot)->next;
    struct stream_words *w = *slot;
    if (w) {
        *slot = w->next;
        free(w->iwords);
        free(w->pwords);
        free(w);
    }
    pthread_mutex_unlock(&words_lock);
}
DX_EXPORT("__ZNSt3__18ios_baseD1Ev", dx_cxx_ios_free_words);
DX_EXPORT("__ZNSt3__18ios_baseD2Ev", dx_cxx_ios_free_words);
