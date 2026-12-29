/* CFMessagePort (CFMachPort is in coregraphics/eventtap.c). No other process is reachable through a
 * message port. */
#define _GNU_SOURCE

#include "cf_internal.h"

static void *d_CFMessagePortCreateLocal(const void *allocator, const struct cf_string *name,
                                        void *callout, void *context, Boolean *shouldFreeInfo) {
    (void)allocator; (void)name; (void)callout; (void)context;
    if (shouldFreeInfo) *shouldFreeInfo = 0;
    static const uint8_t tag[4] = {'M', 'P', 'L', 'C'};
    return (void *)d_CFDataCreate(NULL, tag, sizeof tag);
}
DX_FN(CFMessagePortCreateLocal);
static void *d_CFMessagePortCreateRemote(const void *allocator, const struct cf_string *name) {
    (void)allocator; (void)name;
    return NULL;
}
DX_FN(CFMessagePortCreateRemote);
static void *d_CFMessagePortCreateRunLoopSource(const void *allocator, void *local, CFIndex order) {
    if (!local) return NULL;
    void *(*create)(const void *, CFIndex, void *) = dx_global_lookup("_CFRunLoopSourceCreate");
    return create ? create(allocator, order, NULL) : NULL;
}
DX_FN(CFMessagePortCreateRunLoopSource);
static void d_CFMessagePortInvalidate(void *ms) { (void)ms; }
DX_FN(CFMessagePortInvalidate);
static Boolean d_CFMessagePortIsValid(void *ms) { return ms != NULL; }
DX_FN(CFMessagePortIsValid);
static int32_t d_CFMessagePortSendRequest(void *remote, int32_t msgid, const void *data,
                                          double sendTimeout, double rcvTimeout,
                                          const void *replyMode, void **returnData) {
    (void)remote; (void)msgid; (void)data; (void)sendTimeout; (void)rcvTimeout; (void)replyMode;
    if (returnData) *returnData = NULL;
    return -1; /* kCFMessagePortSendTimeout */
}
DX_FN(CFMessagePortSendRequest);
