/* Synchronous, file-descriptor-backed CFReadStream for local file URLs. */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <sys/stat.h>
#include <unistd.h>

#include "cf.h"

/* Values match Apple's CFStreamStatus in CFStream.h. */
enum {
    stream_not_open = 0,
    stream_opening = 1,
    stream_open = 2,
    stream_reading = 3,
    stream_writing = 4,
    stream_at_end = 5,
    stream_closed = 6,
    stream_error = 7
};

enum {
    stream_error_domain_custom = -1,
    stream_error_domain_posix = 1,
    stream_error_domain_osstatus = 2
};

typedef struct {
    CFIndex domain;
    int32_t error;
} cf_stream_error;

/* What the SSL settings of a network stream are called: their own names. */
#define SSL_KEYS(X) \
    X(kCFStreamSSLLevel) X(kCFStreamSSLAllowsExpiredCertificates) X(kCFStreamSSLAllowsExpiredRoots) X(kCFStreamSSLAllowsAnyRoot) \
    X(kCFStreamSSLValidatesCertificateChain) X(kCFStreamSSLPeerName) X(kCFStreamSSLCertificates) X(kCFStreamSSLIsServer)
#define X(name) static const struct cf_string *d_##name; DX_EXPORT("_" #name, &d_##name);
SSL_KEYS(X)
#undef X
static const struct cf_string *d_kCFStreamPropertyFileCurrentOffset;
DX_EXPORT("_kCFStreamPropertyFileCurrentOffset", &d_kCFStreamPropertyFileCurrentOffset);

__attribute__((constructor)) static void stream_init_keys(void) {
#define X(name) d_##name = d___CFStringMakeConstantString(#name);
    SSL_KEYS(X)
#undef X
    d_kCFStreamPropertyFileCurrentOffset = d___CFStringMakeConstantString("kCFStreamPropertyFileCurrentOffset");
}

struct cf_read_stream {
    struct cf_object base;
    const void *url;
    int fd;
    CFIndex status;
    int error_code; /* Darwin POSIX errno when an error occurred, else 0 */
    int64_t pending_offset;
    Boolean has_pending_offset;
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

static Boolean is_offset_key(const struct cf_string *key) {
    key = CF_STR(key);
    if (!key) return 0;
    if (d_CFEqual(key, d_kCFStreamPropertyFileCurrentOffset)) return 1;
    return d_CFEqual(key, d___CFStringMakeConstantString("NSStreamFileCurrentOffsetKey"));
}

static struct cf_read_stream *d_CFReadStreamCreateWithFile(const void *allocator, const void *url) {
    if (!url || d_CFGetTypeID(url) != CF_URL) return NULL;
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
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM) return 0;
    /* Opening an already-open, closed, or errored stream returns false without mutating status. */
    if (s->status != stream_not_open) return 0;

    uint8_t path[PATH_MAX];
    Boolean (*get_path)(const void *, Boolean, uint8_t *, CFIndex) =
        dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    if (!get_path || !get_path(s->url, 1, path, sizeof path)) {
        s->error_code = dx_errno_to_darwin(EINVAL);
        s->status = stream_error;
        return 0;
    }

    char mapped[PATH_MAX];
    const char *host_path = dx_path((const char *)path, mapped, sizeof mapped);
    int fd;
    do { fd = open(host_path, O_RDONLY | O_CLOEXEC); } while (fd < 0 && errno == EINTR);
    if (fd < 0) {
        s->error_code = dx_errno_to_darwin(errno);
        s->status = stream_error;
        return 0;
    }

    struct stat info;
    if (fstat(fd, &info) != 0) {
        int err = errno;
        close(fd);
        s->error_code = dx_errno_to_darwin(err);
        s->status = stream_error;
        return 0;
    }
    if (S_ISDIR(info.st_mode)) {
        close(fd);
        s->error_code = dx_errno_to_darwin(EISDIR);
        s->status = stream_error;
        return 0;
    }
    if (s->has_pending_offset && lseek(fd, (off_t)s->pending_offset, SEEK_SET) < 0) {
        int err = errno;
        close(fd);
        s->error_code = dx_errno_to_darwin(err);
        s->status = stream_error;
        return 0;
    }

    s->fd = fd;
    s->error_code = 0;
    s->status = stream_open;
    return 1;
}
DX_FN(CFReadStreamOpen);

static CFIndex d_CFReadStreamRead(struct cf_read_stream *s, uint8_t *buffer, CFIndex length) {
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM || length < 0 || (length && !buffer)) return -1;
    if (s->status == stream_at_end) return 0;
    if (s->status != stream_open || s->fd < 0) return -1;
    if (!length) return 0;

    ssize_t n;
    do { n = read(s->fd, buffer, (size_t)length); } while (n < 0 && errno == EINTR);
    if (n == 0) {
        s->status = stream_at_end;
    } else if (n < 0) {
        s->error_code = dx_errno_to_darwin(errno);
        s->status = stream_error;
        return -1;
    }
    return (CFIndex)n;
}
DX_FN(CFReadStreamRead);

static void d_CFReadStreamClose(struct cf_read_stream *s) {
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM) return;
    stream_close_fd(s);
    s->status = stream_closed;
}
DX_FN(CFReadStreamClose);

static CFIndex d_CFReadStreamGetStatus(const struct cf_read_stream *s) {
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM) return stream_error;
    return s->status;
}
DX_FN(CFReadStreamGetStatus);

static Boolean d_CFReadStreamHasBytesAvailable(const struct cf_read_stream *s) {
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM) return 0;
    if (s->status != stream_open || s->fd < 0) return 0;
    struct stat info;
    if (fstat(s->fd, &info) == 0 && S_ISREG(info.st_mode)) {
        off_t pos = lseek(s->fd, 0, SEEK_CUR);
        return pos >= 0 && pos < info.st_size;
    }
    struct pollfd pfd = { .fd = s->fd, .events = POLLIN };
    int r;
    do { r = poll(&pfd, 1, 0); } while (r < 0 && errno == EINTR);
    return r > 0 && (pfd.revents & (POLLIN | POLLHUP)) != 0;
}
DX_FN(CFReadStreamHasBytesAvailable);

static struct cf_error *d_CFReadStreamCopyError(const struct cf_read_stream *s) {
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM || !s->error_code) return NULL;
    return d_CFErrorCreate(s->base.allocator, d_kCFErrorDomainPOSIX, s->error_code, NULL);
}
DX_FN(CFReadStreamCopyError);

static cf_stream_error d_CFReadStreamGetError(const struct cf_read_stream *s) {
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM || !s->error_code)
        return (cf_stream_error){ 0, 0 };
    return (cf_stream_error){ stream_error_domain_posix, s->error_code };
}
DX_FN(CFReadStreamGetError);

static const void *d_CFReadStreamCopyProperty(const struct cf_read_stream *s,
                                              const struct cf_string *property) {
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM || !property) return NULL;
    if (is_offset_key(property)) {
        if (s->fd >= 0) {
            off_t off = lseek(s->fd, 0, SEEK_CUR);
            if (off < 0) return NULL;
            int64_t val = (int64_t)off;
            return d_CFNumberCreate(s->base.allocator, 4 /* kCFNumberSInt64Type */, &val);
        }
        if (s->status == stream_not_open) {
            int64_t val = s->has_pending_offset ? s->pending_offset : 0;
            return d_CFNumberCreate(s->base.allocator, 4 /* kCFNumberSInt64Type */, &val);
        }
    }
    return NULL;
}
DX_FN(CFReadStreamCopyProperty);

static Boolean d_CFReadStreamSetProperty(struct cf_read_stream *s,
                                         const struct cf_string *property,
                                         const void *value) {
    if (!s || d_CFGetTypeID(s) != CF_READ_STREAM || !property) return 0;
    if (is_offset_key(property)) {
        if (!value || d_CFGetTypeID(value) != CF_NUMBER) return 0;
        int64_t offset = 0;
        if (!d_CFNumberGetValue(value, 4 /* kCFNumberSInt64Type */, &offset) || offset < 0)
            return 0;
        if (s->status == stream_not_open) {
            s->pending_offset = offset;
            s->has_pending_offset = 1;
            return 1;
        }
        if (s->fd >= 0 && (s->status == stream_open || s->status == stream_at_end)) {
            if (lseek(s->fd, (off_t)offset, SEEK_SET) < 0) return 0;
            if (s->status == stream_at_end) s->status = stream_open;
            return 1;
        }
    }
    return 0;
}
DX_FN(CFReadStreamSetProperty);
