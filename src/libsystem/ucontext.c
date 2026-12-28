/* getcontext, setcontext, makecontext and swapcontext on Darwin's
 * ucontext_t. Programs reach these only with _XOPEN_SOURCE, whose
 * ucontext_t carries its register block inline after the header. */
#include <signal.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "darwin_abi.h"
#include "dx.h"

struct mcontext { /* the start of mcontext64: exception state, then registers */
    uint64_t es[2];
    uint64_t rax, rbx, rcx, rdx, rdi, rsi, rbp, rsp, r8, r9, r10, r11, r12, r13, r14, r15, rip, rflags, cs, fs, gs;
    uint32_t fpu_reserved[2];
    uint16_t fcw, fsw;
    uint32_t fpu_rest[5];
    uint32_t mxcsr;
};
struct context {
    int32_t onstack;
    uint32_t sigmask;
    void *stack;
    size_t stack_size;
    int32_t stack_flags;
    struct context *link;
    size_t mcsize;
    struct mcontext *mc;
    struct mcontext data;
};
_Static_assert(offsetof(struct context, mc) == 48 && offsetof(struct context, data) == 56, "Darwin ucontext_t");
_Static_assert(offsetof(struct mcontext, rip) == 144 && offsetof(struct mcontext, fcw) == 192 &&
               offsetof(struct mcontext, mxcsr) == 216, "Darwin mcontext64");

int dx_ctx_save_mask(struct context *c);
int dx_ctx_save_mask(struct context *c) {
    sigset_t h;
    pthread_sigmask(SIG_SETMASK, NULL, &h);
    c->sigmask = dx_sigset_from_host(&h);
    return 0;
}
void dx_ctx_load_mask(struct context *c);
void dx_ctx_load_mask(struct context *c) {
    sigset_t h;
    dx_sigset_to_host(c->sigmask, &h);
    pthread_sigmask(SIG_SETMASK, &h, NULL);
}

int dx_getcontext(struct context *c);
int dx_setcontext(const struct context *c);
int dx_swapcontext(struct context *save, const struct context *load);
void dx_ctx_return(void);

#define SAVE_CONTEXT                                              \
    "    lea 56(%rdi), %rax\n"                                    \
    "    mov %rax, 48(%rdi)\n"                                    \
    "    movq $712, 40(%rdi)\n"                                   \
    "    mov %rbx, 24(%rax)\n    mov %rdi, 48(%rax)\n"            \
    "    mov %rbp, 64(%rax)\n"                                    \
    "    lea 8(%rsp), %rcx\n    mov %rcx, 72(%rax)\n"             \
    "    mov %r12, 112(%rax)\n    mov %r13, 120(%rax)\n"          \
    "    mov %r14, 128(%rax)\n    mov %r15, 136(%rax)\n"          \
    "    mov (%rsp), %rcx\n    mov %rcx, 144(%rax)\n"             \
    "    fnstcw 192(%rax)\n    stmxcsr 216(%rax)\n"
__asm__(".text\n"
        ".globl dx_getcontext\n.type dx_getcontext,@function\n"
        "dx_getcontext:\n" SAVE_CONTEXT
        "    jmp dx_ctx_save_mask\n"
        ".globl dx_swapcontext\n.type dx_swapcontext,@function\n"
        "dx_swapcontext:\n" SAVE_CONTEXT
        "    push %rsi\n"
        "    call dx_ctx_save_mask\n"
        "    pop %rdi\n"
        "    jmp dx_setcontext\n"
        ".globl dx_setcontext\n.type dx_setcontext,@function\n"
        "dx_setcontext:\n"
        "    push %rdi\n"
        "    call dx_ctx_load_mask\n"
        "    pop %rdi\n"
        "    mov 48(%rdi), %rax\n"
        "    fldcw 192(%rax)\n    ldmxcsr 216(%rax)\n"
        "    mov 24(%rax), %rbx\n    mov 64(%rax), %rbp\n    mov 72(%rax), %rsp\n"
        "    mov 112(%rax), %r12\n    mov 120(%rax), %r13\n"
        "    mov 128(%rax), %r14\n    mov 136(%rax), %r15\n"
        "    mov 32(%rax), %rcx\n    mov 40(%rax), %rdx\n"
        "    mov 48(%rax), %rdi\n    mov 56(%rax), %rsi\n"
        "    mov 80(%rax), %r8\n    mov 88(%rax), %r9\n"
        "    mov 144(%rax), %r11\n"
        "    xor %eax, %eax\n"
        "    jmp *%r11\n"
        ".globl dx_ctx_return\n.type dx_ctx_return,@function\n"
        "dx_ctx_return:\n" /* a context's function returned; rbx holds its context */
        "    and $-16, %rsp\n"
        "    mov %rbx, %rdi\n"
        "    call dx_ctx_finish\n"
        "    ud2\n");

void dx_ctx_finish(struct context *c);
void dx_ctx_finish(struct context *c) {
    if (c->link) dx_setcontext(c->link);
    void (*leave)(void *) = dx_registry_lookup("_pthread_exit");
    leave(NULL);
}

static void d_makecontext(struct context *c, void (*fn)(void), int argc, ...) {
    struct mcontext *m = c->mc;
    int extra = argc > 6 ? argc - 6 : 0;
    uint64_t *sp = (uint64_t *)(((uintptr_t)c->stack + c->stack_size - (size_t)extra * 8) & ~15ull);
    uint64_t *regs[6] = {&m->rdi, &m->rsi, &m->rdx, &m->rcx, &m->r8, &m->r9};
    va_list ap;
    va_start(ap, argc);
    for (int i = 0; i < argc; i++) {
        uint64_t v = va_arg(ap, uint64_t);
        if (i < 6) *regs[i] = v;
        else sp[i - 6] = v;
    }
    va_end(ap);
    *--sp = (uint64_t)dx_ctx_return;
    m->rsp = (uint64_t)sp;
    m->rbp = 0;
    m->rbx = (uint64_t)c;
    m->rip = (uint64_t)fn;
}
DX_FN(makecontext);
DX_EXPORT("_getcontext", dx_getcontext);
DX_EXPORT("_setcontext", dx_setcontext);
DX_EXPORT("_swapcontext", dx_swapcontext);
