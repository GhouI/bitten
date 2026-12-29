/* CUPS keeps errno's values, which differ between the systems, in one place. */
#include "dx.h"
#include "hostlib.h"

static int d_httpError(void *connection) {
    int (*host)(void *) = (int (*)(void *))dx_host_library_call("cups", "httpError");
    return host ? dx_errno_to_darwin(host(connection)) : 0;
}
DX_FN(httpError);
