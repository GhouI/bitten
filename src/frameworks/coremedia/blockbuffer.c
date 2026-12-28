/* CMBlockBuffer: a run of bytes assembled from separate pieces of memory, some
 * of them owned, some borrowed from other block buffers. */
#include "cm.h"

enum {
    ASSURE_MEMORY_NOW = 1, ALWAYS_COPY = 2, PERMIT_EMPTY = 8,
    kStructureAllocationFailed = -12700, kBlockAllocationFailed = -12701, kBadCustomBlockSource = -12702,
    kBadOffset = -12703, kBadLength = -12704, kBadPointer = -12705, kEmptyBuffer = -12706,
    kUnallocatedBlock = -12707,
};
#pragma pack(push, 4)
struct block_source {
    uint32_t version;
    void *(*allocate)(void *context, size_t size);
    void (*release)(void *context, void *memory, size_t size);
    void *context;
};
#pragma pack(pop)

struct piece {
    /* Memory of its own... */
    uint8_t *memory;
    size_t size;
    const void *allocator;
    struct block_source source;
    /* ...or part of another buffer. */
    struct cm_block *other;
    size_t offset, length;
};
struct cm_block {
    struct cf_object base;
    struct cv_attachments attachments;
    struct piece *pieces;
    size_t count, capacity, length;
};

static void block_destroy(void *object) {
    struct cm_block *b = object;
    for (size_t i = 0; i < b->count; i++) {
        struct piece *p = &b->pieces[i];
        if (p->other) d_CFRelease(p->other);
        else if (!p->memory) continue;
        else if (p->source.release) p->source.release(p->source.context, p->memory, p->size);
        else if (!p->source.allocate && p->allocator != d_kCFAllocatorNull) {
            void (*give_back)(const void *, void *) = dx_registry_lookup("_CFAllocatorDeallocate");
            give_back(p->allocator, p->memory);
        }
    }
    free(b->pieces);
    cv_attachments_destroy(&b->attachments);
}
static const struct cf_ops block_ops = {.destroy = block_destroy};
CF_TYPE_ID(CMBlockBuffer, CF_CM_BLOCK_BUFFER);

static int32_t assure(struct piece *p) {
    if (p->other || p->memory) return 0;
    void *(*allocate)(const void *, CFIndex, uint64_t) = dx_registry_lookup("_CFAllocatorAllocate");
    p->memory = p->source.allocate ? p->source.allocate(p->source.context, p->size)
                                   : allocate(p->allocator, (CFIndex)p->size, 0);
    return p->memory ? 0 : kBlockAllocationFailed;
}
static int32_t d_CMBlockBufferAssureBlockMemory(struct cm_block *b) {
    if (!b) return kBadPointer;
    int32_t status = 0;
    for (size_t i = 0; i < b->count && !status; i++)
        status = b->pieces[i].other ? d_CMBlockBufferAssureBlockMemory(b->pieces[i].other) : assure(&b->pieces[i]);
    return status;
}
DX_FN(CMBlockBufferAssureBlockMemory);

static int32_t append(struct cm_block *b, struct piece p) {
    void *pieces;
    if (!cf_grow(b->pieces, &b->capacity, b->count + 1, sizeof p, &pieces)) return kStructureAllocationFailed;
    b->pieces = pieces;
    b->pieces[b->count++] = p;
    b->length += p.length;
    return 0;
}

static int32_t d_CMBlockBufferCreateEmpty(const void *allocator, uint32_t capacity, uint32_t flags,
                                          struct cm_block **out) {
    if (!out) return kBadPointer;
    *out = cf_alloc(allocator, sizeof **out, CF_CM_BLOCK_BUFFER, &block_ops);
    if (!*out) return kStructureAllocationFailed;
    cv_attachments_init(&(*out)->attachments);
    return 0;
}
DX_FN(CMBlockBufferCreateEmpty);

static int32_t d_CMBlockBufferAppendMemoryBlock(struct cm_block *b, void *memory, size_t size,
                                                const void *allocator, const struct block_source *source,
                                                size_t offset, size_t length, uint32_t flags) {
    if (!b) return kBadPointer;
    if (!size) return kBadLength;
    if (offset > size) return kBadOffset;
    if (length > size - offset) return kBadLength;
    if (source && (source->version || (!memory && !source->allocate))) return kBadCustomBlockSource;
    if (!memory && !source && allocator == d_kCFAllocatorNull) return kUnallocatedBlock;
    struct piece p = {.memory = memory, .size = size, .allocator = allocator, .offset = offset, .length = length};
    if (source) p.source = *source;
    int32_t status = flags & ASSURE_MEMORY_NOW ? assure(&p) : 0;
    return status ? status : append(b, p);
}
DX_FN(CMBlockBufferAppendMemoryBlock);

static int32_t d_CMBlockBufferAppendBufferReference(struct cm_block *b, struct cm_block *other, size_t offset,
                                                    size_t length, uint32_t flags) {
    if (!b || !other || b == other) return kBadPointer;
    if (!other->length && !(flags & PERMIT_EMPTY)) return kEmptyBuffer;
    if (offset > other->length) return kBadOffset;
    if (length > other->length - offset) return kBadLength;
    if (!length) length = other->length - offset;
    int32_t status = append(b, (struct piece){.other = other, .offset = offset, .length = length});
    if (!status) d_CFRetain(other);
    return status;
}
DX_FN(CMBlockBufferAppendBufferReference);

static int32_t finish(int32_t status, struct cm_block **out) {
    if (status && *out) {
        d_CFRelease(*out);
        *out = NULL;
    }
    return status;
}
static int32_t d_CMBlockBufferCreateWithMemoryBlock(
    const void *structure_allocator, void *memory, size_t size, const void *block_allocator,
    const struct block_source *source, size_t offset, size_t length, uint32_t flags, struct cm_block **out) {
    int32_t status = d_CMBlockBufferCreateEmpty(structure_allocator, 1, 0, out);
    if (status) return status;
    return finish(d_CMBlockBufferAppendMemoryBlock(*out, memory, size, block_allocator, source, offset, length, flags), out);
}
DX_FN(CMBlockBufferCreateWithMemoryBlock);
static int32_t d_CMBlockBufferCreateWithBufferReference(const void *allocator, struct cm_block *other, size_t offset,
                                                        size_t length, uint32_t flags, struct cm_block **out) {
    int32_t status = d_CMBlockBufferCreateEmpty(allocator, 1, 0, out);
    if (status) return status;
    return finish(d_CMBlockBufferAppendBufferReference(*out, other, offset, length, flags), out);
}
DX_FN(CMBlockBufferCreateWithBufferReference);

/* The memory at an offset and how many bytes follow it in one piece. */
static int32_t locate(struct cm_block *b, size_t offset, uint8_t **memory, size_t *run) {
    for (size_t i = 0; i < b->count; i++) {
        struct piece *p = &b->pieces[i];
        if (offset >= p->length) {
            offset -= p->length;
            continue;
        }
        if (p->other) {
            int32_t status = locate(p->other, p->offset + offset, memory, run);
            if (!status && *run > p->length - offset) *run = p->length - offset;
            return status;
        }
        if (!p->memory) return kUnallocatedBlock;
        *memory = p->memory + p->offset + offset;
        *run = p->length - offset;
        return 0;
    }
    return kBadOffset;
}

static size_t d_CMBlockBufferGetDataLength(struct cm_block *b) { return b ? b->length : 0; }
DX_FN(CMBlockBufferGetDataLength);
static Boolean d_CMBlockBufferIsEmpty(struct cm_block *b) { return !b || !b->length; }
DX_FN(CMBlockBufferIsEmpty);
static int32_t d_CMBlockBufferGetDataPointer(struct cm_block *b, size_t offset, size_t *run_out, size_t *total,
                                             uint8_t **out) {
    uint8_t *memory;
    size_t run;
    if (!b) return kBadPointer;
    int32_t status = locate(b, offset, &memory, &run);
    if (status) return status;
    if (out) *out = memory;
    if (run_out) *run_out = run;
    if (total) *total = b->length;
    return 0;
}
DX_FN(CMBlockBufferGetDataPointer);
static Boolean d_CMBlockBufferIsRangeContiguous(struct cm_block *b, size_t offset, size_t length) {
    uint8_t *memory;
    size_t run;
    if (!b || offset > b->length || length > b->length - offset || locate(b, offset, &memory, &run)) return 0;
    return run >= (length ? length : b->length - offset);
}
DX_FN(CMBlockBufferIsRangeContiguous);

enum { READ, WRITE, FILL };
static int32_t transfer(struct cm_block *b, size_t offset, size_t length, uint8_t *bytes, int what) {
    if (!b || !bytes) return kBadPointer;
    if (offset > b->length) return kBadOffset;
    if (length > b->length - offset) return kBadLength;
    while (length) {
        uint8_t *memory;
        size_t run;
        int32_t status = locate(b, offset, &memory, &run);
        if (status) return status;
        if (run > length) run = length;
        if (what == READ) memcpy(bytes, memory, run);
        else if (what == WRITE) memcpy(memory, bytes, run);
        else memset(memory, *bytes, run);
        if (what != FILL) bytes += run;
        offset += run;
        length -= run;
    }
    return 0;
}
static int32_t d_CMBlockBufferCopyDataBytes(struct cm_block *b, size_t offset, size_t length, void *out) {
    return transfer(b, offset, length, out, READ);
}
DX_FN(CMBlockBufferCopyDataBytes);
static int32_t d_CMBlockBufferReplaceDataBytes(const void *bytes, struct cm_block *b, size_t offset, size_t length) {
    int32_t status = d_CMBlockBufferAssureBlockMemory(b);
    return status ? status : transfer(b, offset, length, (uint8_t *)bytes, WRITE);
}
DX_FN(CMBlockBufferReplaceDataBytes);
static int32_t d_CMBlockBufferFillDataBytes(char byte, struct cm_block *b, size_t offset, size_t length) {
    int32_t status = d_CMBlockBufferAssureBlockMemory(b);
    if (b && !length && offset <= b->length) length = b->length - offset;
    return status ? status : transfer(b, offset, length, (uint8_t *)&byte, FILL);
}
DX_FN(CMBlockBufferFillDataBytes);
/* A pointer into the buffer where the range is in one piece, else a copy in `temporary`. */
static int32_t d_CMBlockBufferAccessDataBytes(struct cm_block *b, size_t offset, size_t length, void *temporary,
                                              uint8_t **out) {
    uint8_t *memory;
    size_t run;
    if (!b || !out) return kBadPointer;
    int32_t status = locate(b, offset, &memory, &run);
    if (status) return status;
    if (run < length) {
        if ((status = transfer(b, offset, length, temporary, READ))) return status;
        memory = temporary;
    }
    *out = memory;
    return 0;
}
DX_FN(CMBlockBufferAccessDataBytes);

static int32_t d_CMBlockBufferCreateContiguous(const void *structure_allocator, struct cm_block *source,
                                               const void *block_allocator, const struct block_source *custom,
                                               size_t offset, size_t length, uint32_t flags, struct cm_block **out) {
    if (!source || !out) return kBadPointer;
    *out = NULL;
    if (offset > source->length) return kBadOffset;
    if (!length) length = source->length - offset;
    if (length > source->length - offset) return kBadLength;
    if (!(flags & ALWAYS_COPY) && d_CMBlockBufferIsRangeContiguous(source, offset, length))
        return d_CMBlockBufferCreateWithBufferReference(structure_allocator, source, offset, length, 0, out);
    int32_t status = d_CMBlockBufferCreateWithMemoryBlock(structure_allocator, NULL, length, block_allocator, custom,
                                                          0, length, ASSURE_MEMORY_NOW, out);
    if (status) return status;
    return finish(transfer(source, offset, length, (*out)->pieces[0].memory, READ), out);
}
DX_FN(CMBlockBufferCreateContiguous);
