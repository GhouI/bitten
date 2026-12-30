/* Dispatch I/O channels.
 *
 * A channel runs its reads one after another and its writes one after
 * another, each on a private serial queue, so a read that waits does not
 * hold up a write. Handlers get what there is as soon as the low-water mark
 * is reached and the file has nothing more to give at once, or the
 * high-water mark is. Channels made from one another share the file: it is
 * the channels' until the last of them is closed or gone, when their cleanup
 * handlers run. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <unistd.h>

#include "data.h"

enum { IO_STREAM, IO_RANDOM };
enum { IO_STOP = 1 };              /* close flag */
enum { IO_STRICT_INTERVAL = 1 };
enum { IO_CHUNK = 65536 };

struct io_cleanup {
    struct io_cleanup *next;
    struct dispatch_queue *queue;
    struct dx_block *block;
    int error;
};

struct io_file {
    atomic_uint refs;
    int fd, error;
    bool owned;                    /* opened here, by path */
    off_t start;                   /* where a random-access channel counts from */
    pthread_mutex_t lock;
    struct io_cleanup *cleanups;
};

struct dispatch_io {
    struct dispatch_object object;
    unsigned long type;
    struct io_file *file;
    struct dispatch_queue *lanes[2];   /* reads, writes */
    int stop;                          /* eventfd, readable once stopped */
    atomic_bool closed, stopped;
    _Atomic(size_t) low, high;
    _Atomic(uint64_t) interval;
    _Atomic(unsigned long) interval_flags;
};

struct io_op {
    struct dispatch_io *io;
    off_t offset;
    size_t length;
    struct dispatch_data *data;
    struct dispatch_queue *queue;
    struct dx_block *handler;
    bool writing, refused;
};

/* ---- the file ---- */

static void run_cleanup(void *arg) {
    struct io_cleanup *c = arg;
    ((void (*)(void *, int))c->block->invoke)(c->block, c->error);
    dx_block_release(c->block);
    free(c);
}

static void file_release(struct io_file *file) {
    if (atomic_fetch_sub_explicit(&file->refs, 1, memory_order_acq_rel) != 1) return;
    if (file->owned && file->fd >= 0) close(file->fd);
    for (struct io_cleanup *c = file->cleanups, *next; c; c = next) {
        next = c->next;
        struct dispatch_queue *queue = c->queue;
        c->error = file->error;
        dispatch_submit(queue, c, run_cleanup);
        dispatch_object_release(queue);
    }
    pthread_mutex_destroy(&file->lock);
    free(file);
}

static struct io_file *file_new(int fd, int error, bool owned) {
    struct io_file *file = dispatch_alloc(sizeof *file);
    atomic_init(&file->refs, 1);
    pthread_mutex_init(&file->lock, NULL);
    file->owned = owned;
    file->fd = fd;
    file->error = error;
    off_t at = fd >= 0 ? lseek(fd, 0, SEEK_CUR) : -1;
    file->start = at > 0 ? at : 0;
    return file;
}

/* ---- channels ---- */

static void io_dispose(struct dispatch_object *object) {
    struct dispatch_io *io = (struct dispatch_io *)object;
    for (int i = 0; i < 2; i++) dispatch_object_release(io->lanes[i]);
    close(io->stop);
    if (!atomic_load(&io->closed)) file_release(io->file);
}

static struct dispatch_io *channel(unsigned long type, struct io_file *file, struct dispatch_queue *queue, const void *cleanup) {
    struct dispatch_io *io = dispatch_alloc(sizeof *io);
    dispatch_object_init(&io->object, DISPATCH_IO, "OS_dispatch_io", "OS_dispatch_object", io_dispose);
    io->type = type;
    io->file = file;
    io->stop = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
    io->lanes[0] = dispatch_serial_queue("com.apple.libdispatch-io.read", NULL);
    io->lanes[1] = dispatch_serial_queue("com.apple.libdispatch-io.write", NULL);
    atomic_init(&io->low, 1);
    atomic_init(&io->high, SIZE_MAX);
    if (cleanup) {
        struct io_cleanup *c = dispatch_alloc(sizeof *c);
        c->queue = queue ? queue : dispatch_default_queue();
        c->block = dispatch_copy_block(cleanup);
        dispatch_object_retain(c->queue);
        pthread_mutex_lock(&file->lock);
        c->next = file->cleanups;
        file->cleanups = c;
        pthread_mutex_unlock(&file->lock);
    }
    return io;
}

static struct dispatch_io *d_dispatch_io_create(unsigned long type, int fd, struct dispatch_queue *queue, const void *cleanup) {
    if (type > IO_RANDOM) return NULL;
    int error = fcntl(fd, F_GETFD) < 0 ? dx_errno_to_darwin(errno) : 0;
    return channel(type, file_new(error ? -1 : fd, error, false), queue, cleanup);
}
DX_FN(dispatch_io_create);

static struct dispatch_io *d_dispatch_io_create_with_path(unsigned long type, const char *path, int flags, unsigned mode,
                                                          struct dispatch_queue *queue, const void *cleanup) {
    if (type > IO_RANDOM || !path || path[0] != '/') return NULL;
    int (*guest_open)(const char *, int, ...) = dx_registry_lookup("_open");
    int fd = guest_open ? guest_open(path, flags | 0x1000000 /* O_CLOEXEC */, mode) : -1;
    int *(*guest_errno)(void) = dx_registry_lookup("___error");
    int error = fd >= 0 ? 0 : guest_errno ? *guest_errno() : dx_errno_to_darwin(ENOENT);
    return channel(type, file_new(fd, error, true), queue, cleanup);
}
DX_FN(dispatch_io_create_with_path);

static struct dispatch_io *d_dispatch_io_create_with_io(unsigned long type, struct dispatch_io *from,
                                                        struct dispatch_queue *queue, const void *cleanup) {
    if (type > IO_RANDOM || !from || atomic_load(&from->closed)) return NULL;
    atomic_fetch_add_explicit(&from->file->refs, 1, memory_order_relaxed);
    return channel(type, from->file, queue, cleanup);
}
DX_FN(dispatch_io_create_with_io);

static int d_dispatch_io_get_descriptor(struct dispatch_io *io) { return atomic_load(&io->closed) ? -1 : io->file->fd; }
DX_FN(dispatch_io_get_descriptor);

static void d_dispatch_io_set_high_water(struct dispatch_io *io, size_t high) {
    if (!high) high = 1;
    atomic_store(&io->high, high);
    if (atomic_load(&io->low) > high) atomic_store(&io->low, high);
}
DX_FN(dispatch_io_set_high_water);
static void d_dispatch_io_set_low_water(struct dispatch_io *io, size_t low) {
    if (!low) low = 1;
    atomic_store(&io->low, low);
    if (atomic_load(&io->high) < low) atomic_store(&io->high, low);
}
DX_FN(dispatch_io_set_low_water);
static void d_dispatch_io_set_interval(struct dispatch_io *io, uint64_t interval, unsigned long flags) {
    atomic_store(&io->interval, interval);
    atomic_store(&io->interval_flags, flags);
}
DX_FN(dispatch_io_set_interval);

/* ---- reading and writing ---- */

struct io_report {
    struct dx_block *handler;
    struct dispatch_data *data;
    int error;
    bool done;
};
static void run_report(void *arg) {
    struct io_report *r = arg;
    ((void (*)(void *, bool, void *, int))r->handler->invoke)(r->handler, r->done, r->data, r->error);
    if (r->done) dx_block_release(r->handler);
    if (r->data) dispatch_object_release(r->data);
    free(r);
}
/* Takes over `data`. */
static void report(struct io_op *op, bool done, struct dispatch_data *data, int error) {
    struct io_report *r = dispatch_alloc(sizeof *r);
    *r = (struct io_report){op->handler, data, error, done};
    dispatch_submit(op->queue, r, run_report);
}

/* 1 when the file is ready, 0 after `time` milliseconds, -1 once stopped. */
static int wait_ready(struct dispatch_io *io, short events, int time) {
    struct pollfd p[2] = {{.fd = io->file->fd, .events = events}, {.fd = io->stop, .events = POLLIN}};
    int n;
    do n = poll(p, 2, time); while (n < 0 && errno == EINTR);
    return atomic_load(&io->stopped) ? -1 : p[0].revents ? 1 : 0;
}
static int until(struct dispatch_io *io) {
    uint64_t ms = atomic_load(&io->interval) / 1000000;
    return !atomic_load(&io->interval) || ms > INT_MAX ? -1 : ms ? (int)ms : 1;
}

static void do_read(struct io_op *op) {
    struct dispatch_io *io = op->io;
    int fd = io->file->fd, error = io->file->error;
    struct dispatch_data *have = dispatch_data_none();
    size_t total = 0, held = 0;
    off_t at = io->file->start + op->offset;
    while (!error && total < op->length) {
        size_t low = atomic_load(&io->low), high = atomic_load(&io->high);
        int ready = wait_ready(io, POLLIN, held >= low ? 0 : until(io));
        if (ready < 0) { error = dx_errno_to_darwin(ECANCELED); break; }
        if (!ready) {
            if (held || (held < low && atomic_load(&io->interval_flags) & IO_STRICT_INTERVAL)) {
                report(op, false, have, 0);
                have = dispatch_data_none(), held = 0;
            }
            continue;
        }
        size_t want = op->length - total;
        if (want > high - held) want = high - held;
        if (want > IO_CHUNK) want = IO_CHUNK;
        void *buffer = dispatch_alloc(want);
        ssize_t n = io->type == IO_RANDOM ? pread(fd, buffer, want, at) : read(fd, buffer, want);
        if (n <= 0) {
            int why = errno;
            free(buffer);
            if (n < 0 && (why == EINTR || why == EAGAIN)) continue;
            /* the other end of a terminal is gone: its end */
            if (n < 0 && !(why == EIO && isatty(fd))) error = dx_errno_to_darwin(why);
            break;
        }
        have = dispatch_data_append(have, buffer, (size_t)n);
        total += (size_t)n, held += (size_t)n, at += n;
        if (held >= high && total < op->length) {
            report(op, false, have, 0);
            have = dispatch_data_none(), held = 0;
        }
    }
    report(op, true, have, error);
}

static void do_write(struct io_op *op) {
    struct dispatch_io *io = op->io;
    int fd = io->file->fd, error = io->file->error;
    struct dispatch_data *all = dispatch_data_flat(op->data);
    const unsigned char *bytes = dispatch_data_bytes(all);
    size_t size = dispatch_data_size(all), written = 0, since = 0;
    off_t at = io->file->start + op->offset;
    sigset_t pipe_signal, old, pending;
    sigemptyset(&pipe_signal);
    sigaddset(&pipe_signal, SIGPIPE);
    pthread_sigmask(SIG_BLOCK, &pipe_signal, &old);
    sigpending(&pending);
    while (!error && written < size) {
        int ready = wait_ready(io, POLLOUT, until(io));
        if (ready < 0) { error = dx_errno_to_darwin(ECANCELED); break; }
        if (!ready) {
            if (since || atomic_load(&io->interval_flags) & IO_STRICT_INTERVAL) {
                report(op, false, dispatch_data_part(all, written, size - written), 0);
                since = 0;
            }
            continue;
        }
        size_t high = atomic_load(&io->high), want = size - written;
        if (want > high - since) want = high - since;
        if (want > IO_CHUNK) want = IO_CHUNK;
        ssize_t n = io->type == IO_RANDOM ? pwrite(fd, bytes + written, want, at) : write(fd, bytes + written, want);
        if (n < 0) {
            if (errno == EINTR || errno == EAGAIN) continue;
            error = dx_errno_to_darwin(errno);
            if (errno == EPIPE && !sigismember(&pending, SIGPIPE)) {
                struct timespec now = {0};
                while (sigtimedwait(&pipe_signal, NULL, &now) < 0 && errno == EINTR) {}
            }
            break;
        }
        written += (size_t)n, since += (size_t)n, at += n;
        if (since >= high && written < size) {
            report(op, false, dispatch_data_part(all, written, size - written), 0);
            since = 0;
        }
    }
    pthread_sigmask(SIG_SETMASK, &old, NULL);
    report(op, true, written < size ? dispatch_data_part(all, written, size - written) : NULL, error);
    dispatch_object_release(all);
}

static void run_op(void *arg) {
    struct io_op *op = arg;
    struct dispatch_io *io = op->io;
    if (op->refused || atomic_load(&io->stopped)) {
        if (op->writing && op->data) dispatch_object_retain(op->data);
        report(op, true, op->writing ? op->data : dispatch_data_none(), dx_errno_to_darwin(ECANCELED));
    } else if (op->writing) {
        do_write(op);
    } else {
        do_read(op);
    }
    dispatch_object_release(op->queue);
    dispatch_object_release(op->data);
    dispatch_object_release(io);
    free(op);
}

static void submit(struct dispatch_io *io, off_t offset, size_t length, struct dispatch_data *data,
                   struct dispatch_queue *queue, const void *handler, bool writing) {
    struct io_op *op = dispatch_alloc(sizeof *op);
    *op = (struct io_op){io, offset, length, data, queue, dispatch_copy_block(handler), writing, atomic_load(&io->closed)};
    dispatch_object_retain(io);
    dispatch_object_retain(queue);
    dispatch_object_retain(data);
    dispatch_submit(io->lanes[writing], op, run_op);
}
static void d_dispatch_io_read(struct dispatch_io *io, off_t offset, size_t length, struct dispatch_queue *queue, const void *handler) {
    submit(io, offset, length, NULL, queue, handler, false);
}
DX_FN(dispatch_io_read);
static void d_dispatch_io_write(struct dispatch_io *io, off_t offset, struct dispatch_data *data, struct dispatch_queue *queue,
                                const void *handler) {
    submit(io, offset, 0, data, queue, handler, true);
}
DX_FN(dispatch_io_write);

/* ---- barriers and closing: once both lanes have come this far ---- */

struct io_meet {
    pthread_mutex_t lock;
    pthread_cond_t over;
    int here, left;
    bool done;
    struct dispatch_io *io;
    void *block;                   /* NULL to give the file up */
};
static void meet(void *arg) {
    struct io_meet *m = arg;
    pthread_mutex_lock(&m->lock);
    if (++m->here == 2) {
        if (m->block) dispatch_invoke_block(m->block);
        else file_release(m->io->file);
        m->done = true;
        pthread_cond_broadcast(&m->over);
    }
    while (!m->done) pthread_cond_wait(&m->over, &m->lock);
    bool last = ++m->left == 2;
    pthread_mutex_unlock(&m->lock);
    if (!last) return;
    if (m->block) dx_block_release(m->block);
    dispatch_object_release(m->io);
    pthread_mutex_destroy(&m->lock);
    pthread_cond_destroy(&m->over);
    free(m);
}
static void meet_on_both(struct dispatch_io *io, void *block) {
    struct io_meet *m = dispatch_alloc(sizeof *m);
    pthread_mutex_init(&m->lock, NULL);
    pthread_cond_init(&m->over, NULL);
    m->io = io;
    m->block = block;
    dispatch_object_retain(io);
    /* two barriers must reach the lanes in one order */
    static pthread_mutex_t order = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&order);
    for (int i = 0; i < 2; i++) dispatch_submit(io->lanes[i], m, meet);
    pthread_mutex_unlock(&order);
}
static void d_dispatch_io_barrier(struct dispatch_io *io, const void *block) { meet_on_both(io, dispatch_copy_block(block)); }
DX_FN(dispatch_io_barrier);

static void d_dispatch_io_close(struct dispatch_io *io, unsigned long flags) {
    if (flags & IO_STOP) {
        atomic_store(&io->stopped, true);
        eventfd_write(io->stop, 1);
    }
    if (!atomic_exchange(&io->closed, true)) meet_on_both(io, NULL);
}
DX_FN(dispatch_io_close);
