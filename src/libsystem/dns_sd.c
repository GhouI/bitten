/* DNS Service Discovery (dns_sd.h). On macOS these are messages to
 * mDNSResponder, and no such daemon is here: they answer what they answer on
 * a Mac where it is not running. */
#include <stddef.h>
#include <stdint.h>

#include "dx.h"

enum { BAD_PARAMETER = -65540, SERVICE_NOT_RUNNING = -65563 };

static int32_t not_running(void **service) {
    if (!service) return BAD_PARAMETER;
    *service = NULL;
    return SERVICE_NOT_RUNNING;
}
DX_EXPORT("_DNSServiceBrowse", not_running);
DX_EXPORT("_DNSServiceResolve", not_running);
DX_EXPORT("_DNSServiceRegister", not_running);
DX_EXPORT("_DNSServiceGetAddrInfo", not_running);
DX_EXPORT("_DNSServiceQueryRecord", not_running);
DX_EXPORT("_DNSServiceCreateConnection", not_running);
/* So there is never a connection to read from, or to close. */
static int32_t d_DNSServiceProcessResult(void *service) { (void)service; return BAD_PARAMETER; }
DX_FN(DNSServiceProcessResult);
static int d_DNSServiceRefSockFD(void *service) { (void)service; return -1; }
DX_FN(DNSServiceRefSockFD);
static void d_DNSServiceRefDeallocate(void *service) { (void)service; }
DX_FN(DNSServiceRefDeallocate);
