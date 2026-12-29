/* libedit's readline, whose two streams are variables: the program's are
 * Darwin's, so they are kept here and handed over before each call that may
 * read or write, or that sets the library up. */
#include <stdbool.h>

#include "dx.h"
#include "dx_stdio.h"
#include "hostlib.h"

static d_FILE *d_rl_instream, *d_rl_outstream;
DX_EXPORT("_rl_instream", &d_rl_instream);
DX_EXPORT("_rl_outstream", &d_rl_outstream);

#define HOST(name) ({ static void *f_; if (!f_) f_ = dx_host_library_call("edit", name); f_; })

static void before(void) {
    FILE **in = HOST("rl_instream"), **out = HOST("rl_outstream");
    if (in && d_rl_instream) *in = dx_file_host(d_rl_instream);
    if (out && d_rl_outstream) *out = dx_file_host(d_rl_outstream);
}
/* The library takes the standard streams when it is given none. */
static void after(void) {
    if (!d_rl_instream) d_rl_instream = dx_stdin;
    if (!d_rl_outstream) d_rl_outstream = dx_stdout;
}
#define STREAMS(type, name, params, ...)         \
    static type d_##name params {                \
        type(*fn) params = HOST(#name);          \
        before();                                \
        type r = fn(__VA_ARGS__);                \
        after();                                 \
        return r;                                \
    }                                            \
    DX_FN(name)
#define STREAMS_VOID(name, params, ...)          \
    static void d_##name params {                \
        void(*fn) params = HOST(#name);          \
        before();                                \
        fn(__VA_ARGS__);                         \
        after();                                 \
    }                                            \
    DX_FN(name)
STREAMS(int, rl_initialize, (void), );
STREAMS(char *, readline, (const char *prompt), prompt);
STREAMS(int, rl_reset_terminal, (const char *name), name);
STREAMS(int, rl_read_init_file, (const char *path), path);
STREAMS(int, rl_parse_and_bind, (const char *line), line);
STREAMS(int, rl_bind_key, (int key, int (*command)(int, int)), key, command);
STREAMS(int, rl_insert_text, (const char *text), text);
STREAMS(int, add_history, (const char *line), line);
STREAMS(int, read_history, (const char *path), path);
STREAMS(int, write_history, (const char *path), path);
STREAMS_VOID(rl_callback_handler_install, (const char *prompt, void (*done)(char *)), prompt, done);
STREAMS_VOID(rl_callback_read_char, (void), );
STREAMS_VOID(rl_prep_terminal, (int meta), meta);
STREAMS_VOID(using_history, (void), );

/* The library's own interface takes its streams at the start. */
static void *d_el_init(const char *program, d_FILE *in, d_FILE *out, d_FILE *error) {
    void *(*fn)(const char *, FILE *, FILE *, FILE *) = HOST("el_init");
    return fn(program, dx_file_host(in), dx_file_host(out), dx_file_host(error));
}
DX_FN(el_init);
