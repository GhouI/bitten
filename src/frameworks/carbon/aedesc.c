/* Apple event descriptors as the C Apple Event Manager hands them out: a type
 * code and a private handle to a copy of the data. Lists and records are not
 * built here, and there is no other process to send an event to. */
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"

typedef int16_t OSErr;
enum { noErr = 0, paramErr = -50, memFullErr = -108, procNotFound = -600, errAEDescNotFound = -1701, errAENotAEDesc = -1704 };
#define TYPE_NULL 0x6e756c6cu /* 'null' */

struct ae_data {
    CFIndex size;
    uint8_t bytes[];
};
#pragma pack(push, 2)
struct ae_desc {
    uint32_t type;
    struct ae_data *data;
};
#pragma pack(pop)

static void d_AEInitializeDesc(struct ae_desc *desc) { *desc = (struct ae_desc){TYPE_NULL, NULL}; }
DX_FN(AEInitializeDesc);

static OSErr d_AECreateDesc(uint32_t type, const void *bytes, CFIndex size, struct ae_desc *out) {
    if (!out || size < 0 || (size && !bytes)) return paramErr;
    struct ae_data *data = NULL;
    if (type != TYPE_NULL) {
        if (!(data = malloc(sizeof *data + (size_t)size))) return memFullErr;
        data->size = size;
        if (size) memcpy(data->bytes, bytes, (size_t)size);
    }
    *out = (struct ae_desc){type, data};
    return noErr;
}
DX_FN(AECreateDesc);

static OSErr d_AEDisposeDesc(struct ae_desc *desc) {
    if (!desc) return paramErr;
    free(desc->data);
    d_AEInitializeDesc(desc);
    return noErr;
}
DX_FN(AEDisposeDesc);

static OSErr d_AEDuplicateDesc(const struct ae_desc *desc, struct ae_desc *out) {
    if (!desc) return paramErr;
    return d_AECreateDesc(desc->type, desc->data ? desc->data->bytes : NULL, desc->data ? desc->data->size : 0, out);
}
DX_FN(AEDuplicateDesc);

static CFIndex d_AEGetDescDataSize(const struct ae_desc *desc) { return desc && desc->data ? desc->data->size : 0; }
DX_FN(AEGetDescDataSize);

static OSErr d_AEGetDescData(const struct ae_desc *desc, void *out, CFIndex capacity) {
    if (!desc || capacity < 0 || (capacity && !out)) return paramErr;
    CFIndex size = d_AEGetDescDataSize(desc);
    if (size > capacity) size = capacity;
    if (size) memcpy(out, desc->data->bytes, (size_t)size);
    return noErr;
}
DX_FN(AEGetDescData);

static OSErr d_AEReplaceDescData(uint32_t type, const void *bytes, CFIndex size, struct ae_desc *desc) {
    struct ae_desc fresh;
    OSErr error = desc ? d_AECreateDesc(type, bytes, size, &fresh) : paramErr;
    if (error) return error;
    free(desc->data);
    *desc = fresh;
    return noErr;
}
DX_FN(AEReplaceDescData);

/* Events here are Foundation's objects: their descriptors carry no parameters. */
static OSErr d_AEGetParamPtr(const struct ae_desc *event, uint32_t keyword, uint32_t wanted, uint32_t *type,
                             void *out, CFIndex capacity, CFIndex *size) {
    return event ? errAEDescNotFound : paramErr;
}
DX_FN(AEGetParamPtr);

/* No application that takes Apple events is ever running. */
static int32_t d_AEDeterminePermissionToAutomateTarget(const struct ae_desc *target, uint32_t event_class,
                                                       uint32_t event_id, Boolean ask) {
    return target ? procNotFound : paramErr;
}
DX_FN(AEDeterminePermissionToAutomateTarget);

/* The event cannot be delivered, for the same reason. */
static int32_t d_AESendMessage(const struct ae_desc *event, struct ae_desc *reply, int32_t mode, long timeout) {
    if (!event) return paramErr;
    if (reply) d_AEInitializeDesc(reply);
    return procNotFound;
}
DX_FN(AESendMessage);
