/* What aebuild.c needs of aedesc.c: descriptors, and lists and records of them. */
#ifndef DX_AEDESC_H
#define DX_AEDESC_H
#include "carbon.h"

struct ae_data;
#pragma pack(push, 2)
struct ae_desc {
    uint32_t type;
    struct ae_data *data;
};
#pragma pack(pop)
#define FOUR(s) CODE((uint8_t)(s)[0], (uint8_t)(s)[1], (uint8_t)(s)[2], (uint8_t)(s)[3])

void d_AEInitializeDesc(struct ae_desc *desc);
OSErr d_AECreateDesc(uint32_t type, const void *bytes, CFIndex size, struct ae_desc *out);
OSErr d_AEDisposeDesc(struct ae_desc *desc);
OSErr d_AEDuplicateDesc(const struct ae_desc *desc, struct ae_desc *out);
OSErr d_AECoerceDesc(const struct ae_desc *desc, uint32_t wanted, struct ae_desc *out);
OSErr d_AEPutDesc(struct ae_desc *list, long index, const struct ae_desc *desc);
OSErr d_AEPutParamDesc(struct ae_desc *event, uint32_t key, const struct ae_desc *desc);
OSErr d_AEPutParamPtr(struct ae_desc *event, uint32_t key, uint32_t type, const void *bytes, CFIndex size);
OSErr d_AECreateAppleEvent(uint32_t class, uint32_t id, const struct ae_desc *target, int16_t return_id, int32_t transaction, struct ae_desc *out);
#endif
