/* PCSC, the smart card service, on a machine without a card reader: a
 * context can be had, and it lists no readers. */
#include <stdint.h>
#include <string.h>

#include "dx.h"

enum {
    SUCCESS = 0,
    INVALID_HANDLE = (int32_t)0x80100003,
    INVALID_PARAMETER = (int32_t)0x80100004,
    UNKNOWN_READER = (int32_t)0x80100009,
    TIMEOUT = (int32_t)0x8010000a,
    NO_READERS_AVAILABLE = (int32_t)0x8010002e,
};

struct protocol { uint32_t protocol, length; };
#define PROTOCOL(name, number) \
    static const struct protocol name = {number, sizeof(struct protocol)}; \
    DX_EXPORT("_" #name, &name);
PROTOCOL(g_rgSCardT0Pci, 1)
PROTOCOL(g_rgSCardT1Pci, 2)
PROTOCOL(g_rgSCardRawPci, 4)

static int32_t next_context;

static int32_t d_SCardEstablishContext(uint32_t scope, const void *reserved1, const void *reserved2, int32_t *context) {
    (void)scope; (void)reserved1; (void)reserved2;
    if (!context) return INVALID_PARAMETER;
    *context = __atomic_add_fetch(&next_context, 1, __ATOMIC_RELAXED);
    return SUCCESS;
}
DX_FN(SCardEstablishContext);
static int32_t valid(int32_t context) {
    return context > 0 && context <= __atomic_load_n(&next_context, __ATOMIC_RELAXED) ? SUCCESS : INVALID_HANDLE;
}
DX_EXPORT("_SCardIsValidContext", valid);
DX_EXPORT("_SCardReleaseContext", valid);
DX_EXPORT("_SCardCancel", valid);

static int32_t d_SCardListReaders(int32_t context, const char *groups, char *readers, uint32_t *length) {
    (void)groups; (void)readers;
    if (valid(context)) return INVALID_HANDLE;
    if (!length) return INVALID_PARAMETER;
    *length = 0;
    return NO_READERS_AVAILABLE;
}
DX_FN(SCardListReaders);
/* No reader's state ever changes. */
static int32_t d_SCardGetStatusChange(int32_t context, uint32_t timeout, void *states, uint32_t count) {
    (void)timeout; (void)states; (void)count;
    return valid(context) ? INVALID_HANDLE : TIMEOUT;
}
DX_FN(SCardGetStatusChange);
static int32_t d_SCardConnect(int32_t context, const char *reader, uint32_t share, uint32_t protocols, int32_t *card,
                              uint32_t *active) {
    (void)reader; (void)share; (void)protocols;
    if (card) *card = 0;
    if (active) *active = 0;
    return valid(context) ? INVALID_HANDLE : UNKNOWN_READER;
}
DX_FN(SCardConnect);

/* So there is no card to pass to the rest. */
static int32_t no_card(int32_t card) { (void)card; return INVALID_HANDLE; }
DX_EXPORT("_SCardReconnect", no_card);
DX_EXPORT("_SCardDisconnect", no_card);
DX_EXPORT("_SCardBeginTransaction", no_card);
DX_EXPORT("_SCardEndTransaction", no_card);
DX_EXPORT("_SCardStatus", no_card);
DX_EXPORT("_SCardTransmit", no_card);
DX_EXPORT("_SCardControl", no_card);
DX_EXPORT("_SCardGetAttrib", no_card);
DX_EXPORT("_SCardSetAttrib", no_card);

static const char *d_pcsc_stringify_error(int32_t error) {
    switch (error) {
    case SUCCESS: return "Command successful.";
    case INVALID_HANDLE: return "Invalid handle.";
    case INVALID_PARAMETER: return "Invalid parameter given.";
    case UNKNOWN_READER: return "Unknown reader specified.";
    case TIMEOUT: return "Command timeout.";
    case NO_READERS_AVAILABLE: return "Cannot find a smart card reader.";
    default: return "Unknown error.";
    }
}
DX_FN(pcsc_stringify_error);
