/* Crash reports (crash.c), for signal.c and the loader. */
#ifndef BITTEN_CRASH_H
#define BITTEN_CRASH_H
#include <signal.h>
#include <stdbool.h>

int dx_is_fault(int host_signal);
void dx_crash_init(void);
void dx_crash_report(int host_signal, siginfo_t *info, void *ucontext);
void dx_exit_report(int status, void *frame);
/* signal.c: whether the program handles or ignores a signal (host number). */
bool dx_signal_has_action(int host_signal);

#endif
