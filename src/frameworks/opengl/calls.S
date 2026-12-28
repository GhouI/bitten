/* Every OpenGL function a program imports: a jump through a table that the
 * first context fills with the host's functions. Darwin and Linux pass
 * arguments alike on x86-64, so nothing needs translating. */
	.text
#define GL(name)                                  \
	.globl bitten_##name;                     \
	.type bitten_##name, @function;           \
	.p2align 3;                               \
bitten_##name:                                    \
	jmp *bitten_slot_##name(%rip);
#include "names.h"
#undef GL

	.data
	.globl bitten_gl_slots
	.p2align 3
bitten_gl_slots:
#define GL(name)                                  \
bitten_slot_##name:                               \
	.quad dx_gl_missing;
#include "names.h"
#undef GL
	.section .note.GNU-stack,"",@progbits
