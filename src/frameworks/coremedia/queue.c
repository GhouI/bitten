/* CMSimpleQueue: a fixed ring of pointers that one thread may fill while
 * another empties it, without locks. */
#include "cm.h"

enum { kQueueAllocationFailed = -12770, kQueueParameterMissing = -12771, kOutOfRange = -12772, kFull = -12773 };
struct cm_queue {
    struct cf_object base;
    int32_t capacity;
    uint64_t head, tail; /* counts of elements removed and added */
    const void **ring;
};
static void queue_destroy(void *object) { free(((struct cm_queue *)object)->ring); }
static const struct cf_ops queue_ops = {.destroy = queue_destroy};
CF_TYPE_ID(CMSimpleQueue, CF_CM_SIMPLE_QUEUE);

static int32_t d_CMSimpleQueueCreate(const void *allocator, int32_t capacity, struct cm_queue **out) {
    if (!out) return kQueueParameterMissing;
    *out = NULL;
    if (capacity <= 0) return kOutOfRange;
    struct cm_queue *q = cf_alloc(allocator, sizeof *q, CF_CM_SIMPLE_QUEUE, &queue_ops);
    if (!q) return kQueueAllocationFailed;
    q->capacity = capacity;
    if (!(q->ring = calloc((size_t)capacity, sizeof *q->ring))) {
        d_CFRelease(q);
        return kQueueAllocationFailed;
    }
    *out = q;
    return 0;
}
DX_FN(CMSimpleQueueCreate);
static int32_t d_CMSimpleQueueGetCount(struct cm_queue *q) {
    return q ? (int32_t)(__atomic_load_n(&q->tail, __ATOMIC_ACQUIRE) - __atomic_load_n(&q->head, __ATOMIC_ACQUIRE)) : 0;
}
DX_FN(CMSimpleQueueGetCount);
static int32_t d_CMSimpleQueueGetCapacity(struct cm_queue *q) { return q ? q->capacity : 0; }
DX_FN(CMSimpleQueueGetCapacity);
static int32_t d_CMSimpleQueueEnqueue(struct cm_queue *q, const void *element) {
    if (!q || !element) return kQueueParameterMissing;
    uint64_t tail = q->tail;
    if (d_CMSimpleQueueGetCount(q) >= q->capacity) return kFull;
    q->ring[tail % (uint64_t)q->capacity] = element;
    __atomic_store_n(&q->tail, tail + 1, __ATOMIC_RELEASE);
    return 0;
}
DX_FN(CMSimpleQueueEnqueue);
static const void *d_CMSimpleQueueGetHead(struct cm_queue *q) {
    return d_CMSimpleQueueGetCount(q) ? q->ring[q->head % (uint64_t)q->capacity] : NULL;
}
DX_FN(CMSimpleQueueGetHead);
static const void *d_CMSimpleQueueDequeue(struct cm_queue *q) {
    const void *element = d_CMSimpleQueueGetHead(q);
    if (element) __atomic_store_n(&q->head, q->head + 1, __ATOMIC_RELEASE);
    return element;
}
DX_FN(CMSimpleQueueDequeue);
static int32_t d_CMSimpleQueueReset(struct cm_queue *q) {
    if (!q) return kQueueParameterMissing;
    __atomic_store_n(&q->head, q->tail, __ATOMIC_RELEASE);
    return 0;
}
DX_FN(CMSimpleQueueReset);
