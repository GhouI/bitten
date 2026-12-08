/* Synchronous, descriptor-backed CFReadStream for local file URLs. */
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include "cf.h"

enum { stream_not_open = 0, stream_open = 2, stream_at_end = 5,
       stream_closed = 6, stream_error = 7 };
struct cf_read_stream {
    struct cf_object base;
    const void *url;
    int fd;
    CFIndex status;
};

static void stream_close_fd(struct cf_read_stream *s) {
    if (s->fd >= 0) close(s->fd);
    s->fd = -1;
}

static void stream_destroy(void *object) {
    struct cf_read_stream *s = object;
    stream_close_fd(s);
    d_CFRelease(s->url);
}

static const struct cf_ops stream_ops = { .destroy = stream_destroy };
CF_TYPE_ID(CFReadStream, CF_READ_STREAM);

static struct cf_read_stream *d_CFReadStreamCreateWithFile(const void *allocator, const void *url) {
    if (d_CFGetTypeID(url) != CF_URL) return NULL;
    struct cf_read_stream *s = cf_alloc(allocator, sizeof *s, CF_READ_STREAM, &stream_ops);
    if (s) {
        s->url = d_CFRetain(url);
        s->fd = -1;
        s->status = stream_not_open;
    }
    return s;
}
DX_FN(CFReadStreamCreateWithFile);

static Boolean d_CFReadStreamOpen(struct cf_read_stream *s) {
    if (!s) return 0;
    if (s->status != stream_not_open)
        return s->status == stream_open || s->status == stream_at_end;
    uint8_t path[PATH_MAX];
    Boolean (*get_path)(const void *, Boolean, uint8_t *, CFIndex) =
        dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    if (get_path(s->url, 1, path, sizeof path)) {
        int fd = open((const char *)path, O_RDONLY | O_CLOEXEC);
        if (fd >= 0) {
            struct stat info;
            if (fstat(fd, &info) == 0 && !S_ISDIR(info.st_mode)) {
                s->fd = fd;
                s->status = stream_open;
                return 1;
            }
            close(fd);
        }
    }
    s->status = stream_error;
    return 0;
}
DX_FN(CFReadStreamOpen);

static CFIndex d_CFReadStreamRead(struct cf_read_stream *s, uint8_t *buffer, CFIndex length) {
    if (!s || length < 0 || (length && !buffer)) return -1;
    if (s->status == stream_at_end) return 0;
    if (s->status != stream_open) return -1;
    if (!length) return 0;
    ssize_t n;
    do { n = read(s->fd, buffer, (size_t)length); } while (n < 0 && errno == EINTR);
    if (n == 0) s->status = stream_at_end;
    if (n < 0) s->status = stream_error;
    return n;
}
DX_FN(CFReadStreamRead);

static void d_CFReadStreamClose(struct cf_read_stream *s) {
    if (!s) return;
    stream_close_fd(s);
    s->status = stream_closed;
}
DX_FN(CFReadStreamClose);

static CFIndex d_CFReadStreamGetStatus(const struct cf_read_stream *s) {
    return s ? s->status : stream_error;
}
DX_FN(CFReadStreamGetStatus);
