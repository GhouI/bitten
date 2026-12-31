/* Weak references to native Swift objects. */
#define _GNU_SOURCE
#include <pthread.h>
#include <malloc.h>

#include "heap.h"

struct weak_record {
    struct weak_record *next; /* hash chain, while the object is alive */
    sw_heap_object *object;   /* NULL once deinit has started */
    size_t refs;              /* weak slots pointing here, +1 while object is set */
};
#define WEAK_BUCKETS 1024
static struct weak_record *weak_table[WEAK_BUCKETS];
static pthread_mutex_t weak_lock = PTHREAD_MUTEX_INITIALIZER;
static size_t weak_bucket(const void *o) { return ((uintptr_t)o >> 4) % WEAK_BUCKETS; }

/* Under weak_lock. NULL if the object is already deiniting. */
static struct weak_record *weak_record_for(sw_heap_object *o) {
    for (struct weak_record *r = weak_table[weak_bucket(o)]; r; r = r->next)
        if (r->object == o) return r;
    uint64_t w = rc_load(o);
    do {
        if (w & RC_DEINITING) return NULL;
    } while (!rc_cas(o, &w, w | RC_HAS_WEAK));
    struct weak_record *r = malloc(sizeof *r);
    r->object = o;
    r->refs = 1;
    r->next = weak_table[weak_bucket(o)];
    weak_table[weak_bucket(o)] = r;
    return r;
}

static void weak_record_drop(struct weak_record *r) {
    if (!--r->refs) free(r);
}

void sw_weak_object_deiniting(sw_heap_object *o) {
    pthread_mutex_lock(&weak_lock);
    for (struct weak_record **pp = &weak_table[weak_bucket(o)]; *pp; pp = &(*pp)->next)
        if ((*pp)->object == o) {
            struct weak_record *r = *pp;
            *pp = r->next;
            r->object = NULL;
            weak_record_drop(r);
            break;
        }
    pthread_mutex_unlock(&weak_lock);
}

/* A slot's record, marked by its lowest bit. swift_unknownObjectWeak...
 * reads the same slots (objc.c): code that knows the class may set a
 * reference that code generic over it loads, and the mark tells this from
 * a reference to an Objective-C object. */
static struct weak_record *record_of(const sw_weak_ref *ref) { return (struct weak_record *)(ref->bits & ~SW_WEAK_NATIVE); }
static void set_record(sw_weak_ref *ref, struct weak_record *r) { ref->bits = r ? (uintptr_t)r | SW_WEAK_NATIVE : 0; }

sw_weak_ref *d_swift_weakInit(sw_weak_ref *ref, sw_heap_object *o) {
    struct weak_record *r = NULL;
    if (valid(o) && !rc_immortal(rc_load(o))) {
        pthread_mutex_lock(&weak_lock);
        r = weak_record_for(o);
        if (r) r->refs++;
        pthread_mutex_unlock(&weak_lock);
    } else if (valid(o)) {
        /* immortal objects never die: a record that is never cut suffices */
        r = malloc(sizeof *r);
        r->next = NULL;
        r->object = o;
        r->refs = 1;
    }
    set_record(ref, r);
    return ref;
}
DX_FN(swift_weakInit);

void d_swift_weakDestroy(sw_weak_ref *ref) {
    struct weak_record *r = record_of(ref);
    ref->bits = 0;
    if (!r) return;
    pthread_mutex_lock(&weak_lock);
    weak_record_drop(r);
    pthread_mutex_unlock(&weak_lock);
}
DX_FN(swift_weakDestroy);

static sw_weak_ref *d_swift_weakAssign(sw_weak_ref *ref, sw_heap_object *o) {
    sw_weak_ref fresh;
    d_swift_weakInit(&fresh, o);
    d_swift_weakDestroy(ref);
    ref->bits = fresh.bits;
    return ref;
}
DX_FN(swift_weakAssign);

sw_heap_object *d_swift_weakLoadStrong(sw_weak_ref *ref) {
    struct weak_record *r = record_of(ref);
    if (!r) return NULL;
    pthread_mutex_lock(&weak_lock);
    sw_heap_object *o = r->object;
    if (o && !sw_try_retain(o)) o = NULL;
    pthread_mutex_unlock(&weak_lock);
    return o;
}
DX_FN(swift_weakLoadStrong);

static sw_heap_object *d_swift_weakTakeStrong(sw_weak_ref *ref) {
    sw_heap_object *o = d_swift_weakLoadStrong(ref);
    d_swift_weakDestroy(ref);
    return o;
}
DX_FN(swift_weakTakeStrong);

sw_weak_ref *d_swift_weakCopyInit(sw_weak_ref *dst, sw_weak_ref *src) {
    struct weak_record *r = record_of(src);
    if (r) {
        pthread_mutex_lock(&weak_lock);
        if (r->object) r->refs++;
        else r = NULL; /* already nil: no need to share the record */
        pthread_mutex_unlock(&weak_lock);
    }
    set_record(dst, r);
    return dst;
}
DX_FN(swift_weakCopyInit);

static sw_weak_ref *d_swift_weakTakeInit(sw_weak_ref *dst, sw_weak_ref *src) {
    dst->bits = src->bits;
    return dst;
}
DX_FN(swift_weakTakeInit);

static sw_weak_ref *d_swift_weakCopyAssign(sw_weak_ref *dst, sw_weak_ref *src) {
    if (dst == src) return dst;
    sw_weak_ref fresh;
    d_swift_weakCopyInit(&fresh, src);
    d_swift_weakDestroy(dst);
    dst->bits = fresh.bits;
    return dst;
}
DX_FN(swift_weakCopyAssign);

static sw_weak_ref *d_swift_weakTakeAssign(sw_weak_ref *dst, sw_weak_ref *src) {
    if (dst == src) return dst;
    d_swift_weakDestroy(dst);
    dst->bits = src->bits;
    return dst;
}
DX_FN(swift_weakTakeAssign);

static size_t d_swift_weakRetainCount(sw_heap_object *o) {
    if (!valid(o) || !(rc_load(o) & RC_HAS_WEAK)) return 0;
    size_t n = 0;
    pthread_mutex_lock(&weak_lock);
    for (struct weak_record *r = weak_table[weak_bucket(o)]; r; r = r->next)
        if (r->object == o) n = r->refs - 1;
    pthread_mutex_unlock(&weak_lock);
    return n;
}
DX_FN(swift_weakRetainCount);
