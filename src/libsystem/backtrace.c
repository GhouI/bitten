/* Read-only, best-effort x86-64 frame-pointer walk for Darwin diagnostics.
 * This is not a Mach-O unwinder: it cannot traverse arbitrary frameless
 * functions, change machine state, or unwind a thrown exception. */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdint.h>

#include "dx.h"

struct dx_unwind_context { uintptr_t ip; };
struct dx_stack_frame { uintptr_t older, return_ip; };
typedef int (*dx_unwind_visitor)(struct dx_unwind_context *, void *);

static int d_unwind_backtrace(dx_unwind_visitor visit, void *arg) {
    enum { end_of_stack = 5 };
    struct dx_unwind_context context = { (uintptr_t)__builtin_return_address(0) };
    if (!context.ip) return end_of_stack;
    int result = visit(&context, arg);
    if (result) return result;

    pthread_attr_t attr;
    if (pthread_getattr_np(pthread_self(), &attr)) return end_of_stack;
    void *stack;
    size_t size;
    int error = pthread_attr_getstack(&attr, &stack, &size);
    pthread_attr_destroy(&attr);
    if (error || size < sizeof(struct dx_stack_frame)) return end_of_stack;
    uintptr_t low = (uintptr_t)stack;
    uintptr_t last = low + size - sizeof(struct dx_stack_frame);

    uintptr_t prior = (uintptr_t)__builtin_frame_address(0);
    uintptr_t frame = ((const struct dx_stack_frame *)prior)->older;
    while (frame > prior && frame >= low && frame <= last &&
           frame % _Alignof(struct dx_stack_frame) == 0) {
        const struct dx_stack_frame *fp = (const struct dx_stack_frame *)frame;
        if (!fp->return_ip) break;
        context.ip = fp->return_ip;
        result = visit(&context, arg);
        if (result) return result;
        prior = frame;
        frame = fp->older;
    }
    return end_of_stack;
}
DX_EXPORT("__Unwind_Backtrace", d_unwind_backtrace);

static uintptr_t d_unwind_get_ip(const struct dx_unwind_context *context) {
    return context->ip;
}
DX_EXPORT("__Unwind_GetIP", d_unwind_get_ip);
