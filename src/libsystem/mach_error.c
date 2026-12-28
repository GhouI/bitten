/* What Mach's error numbers mean. A number holds a system (6 bits), a
 * subsystem (12) and a code (14). */
#include <stdint.h>

#include "dx.h"
#include "dx_stdio.h"

static const char *const kernel[] = {
    "(os/kern) successful", "(os/kern) invalid address", "(os/kern) protection failure", "(os/kern) no space available",
    "(os/kern) invalid argument", "(os/kern) failure", "(os/kern) resource shortage", "(os/kern) not receiver",
    "(os/kern) no access", "(os/kern) memory failure", "(os/kern) memory error", "(os/kern) already in set",
    "(os/kern) not in set", "(os/kern) name exists", "(os/kern) aborted", "(os/kern) invalid name",
    "(os/kern) invalid task", "(os/kern) invalid right", "(os/kern) invalid value", "(os/kern) urefs overflow",
    "(os/kern) invalid capability", "(os/kern) right exists", "(os/kern) invalid host", "(os/kern) memory present",
};
static const char *const sending[] = {
    "(ipc/send) no error", "(ipc/send) send in progress", "(ipc/send) invalid data", "(ipc/send) invalid destination port",
    "(ipc/send) timed out", NULL, NULL, "(ipc/send) interrupted", "(ipc/send) msg too small",
    "(ipc/send) invalid reply port", "(ipc/send) invalid port right", "(ipc/send) invalid notify port",
    "(ipc/send) invalid memory", "(ipc/send) no msg buffer", NULL, "(ipc/send) invalid msg type",
    "(ipc/send) invalid msg header",
};
static const char *const receiving[] = {
    "(ipc/rcv) no error", "(ipc/rcv) receive in progress", "(ipc/rcv) invalid name", "(ipc/rcv) timed out",
    "(ipc/rcv) msg too large", "(ipc/rcv) interrupted", NULL, "(ipc/rcv) port changed", "(ipc/rcv) invalid notify port",
    "(ipc/rcv) port died", "(ipc/rcv) port in set",
};
static const char *const bootstrap[] = {
    "(ipc/send) no error", "Permission denied", "Unknown service name", "Service name already exists",
};

static const char *d_mach_error_string(int error) {
    uint32_t system = (uint32_t)error >> 26 & 0x3f, sub = (uint32_t)error >> 14 & 0xfff, code = (uint32_t)error & 0x3fff;
#define FROM(table, at) ((at) < sizeof table / sizeof *table ? table[at] : NULL)
    const char *text = NULL;
    if (!system && !sub && code >= 1100 && code < 1110) {
        static const uint8_t order[] = {1, 3, 2};
        if (code - 1100 < 3) text = bootstrap[order[code - 1100]];
    } else if (!system && !sub) text = FROM(kernel, code);
    else if (system == 4 && sub == 0) text = FROM(sending, code);
    else if (system == 4 && sub == 1) text = FROM(receiving, code);
    return text ? text : "unknown error code";
}
DX_FN(mach_error_string);
static const char *d_mach_error_type(int error) {
    uint32_t system = (uint32_t)error >> 26 & 0x3f, sub = (uint32_t)error >> 14 & 0xfff;
    return !system && !sub ? "(os/kern)" : system == 4 && !sub ? "(ipc/send)" : system == 4 && sub == 1 ? "(ipc/rcv)" : "(?/?)";
}
DX_FN(mach_error_type);
static void d_mach_error(const char *what, int error) {
    const char *text = d_mach_error_string(error);
    char number[32] = "";
    if (*text == 'u') snprintf(number, sizeof number, " (%x)", (unsigned)error);
    fprintf(dx_file_host(dx_stderr), "%s %s%s\n", what, text, number);
}
DX_FN(mach_error);
