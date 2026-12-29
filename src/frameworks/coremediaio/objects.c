/* CoreMediaIO's object tree, which is where cameras and the screens of
 * attached phones appear. There are none, so it is the system object alone,
 * whose lists of devices and plug-ins are empty. */
#include <stdatomic.h>

#include "../corefoundation/cf.h"

#pragma GCC diagnostic ignored "-Wmultichar"
enum { SYSTEM_OBJECT = 1, UnknownProperty = 'who?', BadObject = '!obj', BadPropertySize = '!siz', IllegalOperation = 'nope' };
struct address { uint32_t selector, scope, element; };

/* Whether to show attached phones' screens and the like, which programs turn on. */
static _Atomic uint32_t allow_screens, allow_wireless;
static _Atomic uint32_t *settable(uint32_t selector) {
    return selector == 'yes ' ? &allow_screens : selector == 'wscd' ? &allow_wireless : NULL;
}
/* The size of a property's value, or an error. */
static int32_t value_of(uint32_t object, const struct address *a, uint32_t *value, uint32_t *size) {
    if (object != SYSTEM_OBJECT) return BadObject;
    if (!a) return IllegalOperation;
    _Atomic uint32_t *setting = settable(a->selector);
    *size = sizeof *value;
    *value = setting ? *setting : 0;
    switch (a->selector) {
    case 'yes ': case 'wscd':
    case 'dIn ': case 'dOut': return 0; /* the default devices: object 0, for none */
    case 'dev#': case 'plg#': *size = 0; return 0;
    default: return UnknownProperty;
    }
}
static Boolean d_CMIOObjectHasProperty(uint32_t object, const struct address *a) {
    uint32_t value, size;
    return !value_of(object, a, &value, &size);
}
DX_FN(CMIOObjectHasProperty);
static int32_t d_CMIOObjectIsPropertySettable(uint32_t object, const struct address *a, Boolean *out) {
    uint32_t value, size;
    int32_t status = value_of(object, a, &value, &size);
    if (!status && !out) return IllegalOperation;
    if (!status) *out = settable(a->selector) != NULL;
    return status;
}
DX_FN(CMIOObjectIsPropertySettable);
static int32_t d_CMIOObjectGetPropertyDataSize(uint32_t object, const struct address *a, uint32_t qualifier_size,
                                               const void *qualifier, uint32_t *out) {
    uint32_t value, size;
    int32_t status = value_of(object, a, &value, &size);
    if (!status && !out) return IllegalOperation;
    if (!status) *out = size;
    return status;
}
DX_FN(CMIOObjectGetPropertyDataSize);
static int32_t d_CMIOObjectGetPropertyData(uint32_t object, const struct address *a, uint32_t qualifier_size, const void *qualifier,
                                           uint32_t capacity, uint32_t *used, void *data) {
    uint32_t value, size;
    int32_t status = value_of(object, a, &value, &size);
    if (status) return status;
    if (capacity < size) return BadPropertySize;
    if (size && !data) return IllegalOperation;
    if (size) __builtin_memcpy(data, &value, size);
    if (used) *used = size;
    return 0;
}
DX_FN(CMIOObjectGetPropertyData);
static int32_t d_CMIOObjectSetPropertyData(uint32_t object, const struct address *a, uint32_t qualifier_size, const void *qualifier,
                                           uint32_t given, const void *data) {
    uint32_t value, size;
    int32_t status = value_of(object, a, &value, &size);
    if (status) return status;
    if (!settable(a->selector) || !data) return IllegalOperation;
    if (given != sizeof value) return BadPropertySize;
    __builtin_memcpy(&value, data, sizeof value);
    *settable(a->selector) = value;
    return 0;
}
DX_FN(CMIOObjectSetPropertyData);
/* No device comes or goes, so there is never news. */
static int32_t listen(uint32_t object, const struct address *a, const void *listener, const void *context) {
    return object != SYSTEM_OBJECT ? BadObject : a && listener ? 0 : IllegalOperation;
}
DX_EXPORT("_CMIOObjectAddPropertyListener", listen);
DX_EXPORT("_CMIOObjectRemovePropertyListener", listen);
static int32_t listen_block(uint32_t object, const struct address *a, void *queue, const void *block) { return listen(object, a, block, queue); }
DX_EXPORT("_CMIOObjectAddPropertyListenerBlock", listen_block);
DX_EXPORT("_CMIOObjectRemovePropertyListenerBlock", listen_block);
