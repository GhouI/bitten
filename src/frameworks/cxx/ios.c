/* libc++ process-wide allocator for stream-local storage indices. */
#include <stdatomic.h>

#include "dx.h"

static atomic_int next_word_index;

static int d_ios_base_xalloc(void) {
    return atomic_fetch_add_explicit(&next_word_index, 1, memory_order_relaxed);
}
DX_EXPORT("__ZNSt3__18ios_base6xallocEv", d_ios_base_xalloc);
