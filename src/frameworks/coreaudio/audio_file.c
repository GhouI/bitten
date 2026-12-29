/* AudioFile: the packets of a file of sound and what is known of them, at a
 * URL or through a program's own functions. Files of linear PCM are written
 * too, and are whole after every write unless the program puts that off; and
 * MPEG-4 files of AAC, which are whole when they are closed, as on a Mac,
 * unless the program wants it otherwise. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdbool.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "aac.h"
#include "audio_file.h"
#include "sound_file.h"

enum {
    ParamError = -50, MemFull = -108, NotOpen = -38, EndOfFile = -39, PositionError = -40, FileNotFound = -43, DiskFull = -34,
    Unspecified = FOURCC('w', 'h', 't', '?'), UnsupportedProperty = FOURCC('p', 't', 'y', '?'), BadSize = FOURCC('!', 's', 'i', 'z'),
    NoPermission = FOURCC('p', 'r', 'm', '?'), NotSupported = FOURCC('o', 'p', '?', '?'), BadPacket = FOURCC('p', 'c', 'k', '?'),
    ReadPermission = 1, WritePermission = 2, ReadWritePermission = 3, EraseFile = 1, DontPageAlign = 2,
};
typedef int32_t (*read_proc)(void *context, int64_t at, uint32_t bytes, void *to, uint32_t *got);
typedef int32_t (*write_proc)(void *context, int64_t at, uint32_t bytes, const void *from, uint32_t *done);
typedef int64_t (*size_proc)(void *context);
typedef int32_t (*set_size_proc)(void *context, int64_t size);
struct audio_file {
    struct sound_source source;
    struct sound_file sound;
    int fd; /* of a file that was opened here, or -1 */
    bool made, page;         /* its header is ours, and has room to change */
    bool deferred, unsaid;   /* sizes are written at the end, and are not yet */
    set_size_proc set_size;  /* of a program's own file that is made */
    /* of an MPEG-4 file that is made, whose places grow: */
    bool movie;
    int64_t room, reached;   /* for packets, and the end of all that was written */
    int64_t tail;            /* frames after the last that is heard */
};

static int32_t read_descriptor(void *context, int64_t at, uint32_t bytes, void *to, uint32_t *got) {
    const struct audio_file *f = context;
    ssize_t n;
    do n = pread(f->fd, to, bytes, at);
    while (n < 0 && errno == EINTR);
    *got = n > 0 ? (uint32_t)n : 0;
    return n < 0 ? Unspecified : 0;
}
static int32_t write_descriptor(void *context, int64_t at, uint32_t bytes, const void *from, uint32_t *done) {
    const struct audio_file *f = context;
    ssize_t n;
    do n = pwrite(f->fd, from, bytes, at);
    while (n < 0 && errno == EINTR);
    *done = n > 0 ? (uint32_t)n : 0;
    return n >= 0 ? 0 : errno == ENOSPC || errno == EDQUOT ? DiskFull : Unspecified;
}
/* What is heard of the packets there are. */
static void count_frames(struct audio_file *f) {
    const int64_t frames = f->sound.packets * AAC_FRAMES - f->sound.lead - f->tail;
    f->sound.frames = frames > 0 ? frames : 0;
}
static int32_t put_tables(struct audio_file *f, uint32_t *size) {
    const int64_t end = f->sound.start + f->sound.bytes;
    uint32_t done = 0;
    while (f->sound.broken && f->sound.breaks[f->sound.broken - 1].packet >= f->sound.packets) f->sound.broken--; /* those of packets that are not there */
    uint8_t *tables = sound_movie_tables(&f->sound, size);
    if (!tables) return MemFull;
    int32_t status = sound_write(&f->source, end, *size, tables, &done);
    if (end + done > f->reached) f->reached = end + done;
    free(tables);
    return status;
}
/* The tables, after the packets. When there is no more room the last packets
 * give theirs, for without its tables the file is worth nothing. */
static int32_t finish_movie(struct audio_file *f) {
    struct sound_file *s = &f->sound;
    uint32_t size = 0;
    int32_t status = put_tables(f, &size), again = status;
    if (status == MemFull) return status;
    if (status) {
        for (; s->packets && s->start + s->bytes + size > f->reached; f->tail -= AAC_FRAMES) s->bytes -= s->places[--s->packets].bytes;
        if (f->tail < 0) f->tail = 0;
        count_frames(f);
        again = put_tables(f, &size);
    }
    if (!again) again = sound_movie_write_size(&f->source, s);
    const int64_t end = s->start + s->bytes + size;
    if (!again && f->reached > end) {
        again = f->set_size ? f->set_size(f->source.context, end) : ftruncate(f->fd, end) ? Unspecified : 0;
        f->reached = end;
    }
    if (!again) f->unsaid = false;
    return status ? status : again;
}
static int32_t say_sizes(struct audio_file *f) {
    if (f->movie) return f->unsaid ? finish_movie(f) : 0;
    int32_t status = f->unsaid ? sound_write_sizes(&f->source, &f->sound) : 0;
    if (!status) f->unsaid = false;
    return status;
}
int32_t d_AudioFileClose(struct audio_file *f) {
    if (!f) return ParamError;
    int32_t status = say_sizes(f);
    sound_file_free(&f->sound);
    if (f->fd >= 0 && close(f->fd) && errno != EINTR && !status) status = errno == ENOSPC || errno == EDQUOT ? DiskFull : Unspecified;
    free(f);
    return status;
}
DX_FN(AudioFileClose);
static int32_t d_AudioFileOptimize(struct audio_file *f) { /* the sound is in one piece as it is, and only an MPEG-4 file's tables come after it */
    return !f ? ParamError : f->source.write ? say_sizes(f) : NoPermission;
}
DX_FN(AudioFileOptimize);
static int32_t opened(struct audio_file *f, struct audio_file **out) {
    int32_t status = sound_file_open(&f->source, &f->sound);
    if (!status && !f->sound.size_at && f->source.write) { /* a kind of file that is only read */
        f->source.write = NULL;
        if (f->fd >= 0) status = NotSupported; /* which was asked for; functions are only there */
    }
    if (status) d_AudioFileClose(f);
    else *out = f;
    return status;
}
/* The file at a URL, not yet looked into. */
static int32_t at_url(const void *url, int flags, struct audio_file **out) {
    Boolean (*path_of)(const void *, Boolean, uint8_t *, CFIndex) = dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    char path[4096], mapped[4096];
    struct stat st;
    if (!url || !path_of(url, 1, (uint8_t *)path, sizeof path)) return ParamError;
    int fd = open(dx_path(path, mapped, sizeof mapped), flags | O_CLOEXEC, 0666);
    if (fd < 0) return errno == ENOENT || errno == ENOTDIR ? FileNotFound : errno == EACCES || errno == EPERM || errno == EROFS || errno == EEXIST ? NoPermission :
                       errno == ENOSPC || errno == EDQUOT ? DiskFull : Unspecified;
    struct audio_file *f = fstat(fd, &st) || !S_ISREG(st.st_mode) ? NULL : calloc(1, sizeof *f);
    if (!f) {
        close(fd);
        return Unspecified;
    }
    f->fd = fd;
    f->source = (struct sound_source){read_descriptor, f, st.st_size, (flags & O_ACCMODE) == O_RDONLY ? NULL : write_descriptor};
    *out = f;
    return 0;
}
int32_t d_AudioFileOpenURL(const void *url, int8_t permissions, uint32_t hint, struct audio_file **out) {
    (void)hint; /* what is in the file says it better */
    struct audio_file *f;
    if (!out) return ParamError;
    *out = NULL;
    if (permissions < ReadPermission || permissions > ReadWritePermission) return ParamError;
    int32_t status = at_url(url, permissions == ReadPermission ? O_RDONLY : O_RDWR, &f);
    return status ? status : opened(f, out);
}
DX_FN(AudioFileOpenURL);
static int32_t d_AudioFileOpenWithCallbacks(void *context, read_proc read, write_proc write, size_proc size, set_size_proc set_size, uint32_t hint,
                                            struct audio_file **out) {
    (void)set_size; (void)hint;
    if (!out) return ParamError;
    *out = NULL;
    if (!read || !size) return ParamError;
    struct audio_file *f = calloc(1, sizeof *f);
    if (!f) return MemFull;
    f->fd = -1;
    f->source = (struct sound_source){read, context, size(context), write};
    return opened(f, out);
}
DX_FN(AudioFileOpenWithCallbacks);

/* ---- writing ------------------------------------------------------------------------- */

static int32_t read_header(void *context, int64_t at, uint32_t bytes, void *to, uint32_t *got) {
    const struct sound_header *h = context;
    *got = at < h->size ? (h->size - (uint32_t)at < bytes ? h->size - (uint32_t)at : bytes) : 0;
    memcpy(to, h->bytes + at, *got);
    return 0;
}
/* Gives a file its header, before the samples it has. What is known of the
 * file is read from there, as it will be by others. */
static int32_t put_header(struct audio_file *f, struct sound_header *h) {
    struct sound_file is;
    uint32_t done;
    int32_t status = sound_file_open(&(struct sound_source){read_header, h, h->size, NULL}, &is);
    if (status) return status;
    if (f->sound.bytes && is.start != f->sound.start) return NotSupported; /* they would have to move */
    if ((status = sound_write(&f->source, 0, h->size, h->bytes, &done))) return status;
    is.bytes = f->sound.bytes;
    is.packets = is.frames = f->sound.packets;
    f->sound = is;
    f->unsaid = true;
    return f->deferred ? 0 : say_sizes(f);
}
/* A file of packets, whose tables are yet to come. */
static int32_t start_movie(struct audio_file *f, const struct sound_header *h, uint32_t type, const AudioStreamBasicDescription *format) {
    const uint32_t channels = format->mChannelsPerFrame;
    uint8_t config[2];
    struct sound_file *s = &f->sound;
    *s = (struct sound_file){.type = type, .format = {format->mSampleRate, FOURCC('a', 'a', 'c', ' '), 0, 0, AAC_FRAMES, 0, channels, 0, 0},
                             .start = h->size, .layout = {ca_aac_layout(channels)}, .tracks = 1, .last = true};
    if (!(s->cookie = malloc(sizeof config + AAC_AROUND_CONFIG)) || !(s->places = malloc((size_t)(f->room = 256) * sizeof *s->places))) return MemFull;
    aac_config(format->mSampleRate, channels, config);
    s->cookie_size = aac_cookie(config, sizeof config, AAC_PACKET_PER_CHANNEL * channels, 0, s->cookie);
    int32_t status = sound_write(&f->source, 0, h->size, h->bytes, &(uint32_t){0});
    f->reached = h->size;
    f->movie = f->deferred = f->unsaid = !status;
    return status;
}
static int32_t start(struct audio_file *f, struct sound_header *h, uint32_t type, const AudioStreamBasicDescription *format) {
    return sound_is_movie(type) ? start_movie(f, h, type, format) : put_header(f, h);
}
int32_t ca_sound_create(const void *url, uint32_t type, const AudioStreamBasicDescription *format, const void *layout, uint32_t layout_size, uint32_t flags,
                        struct audio_file **out) {
    struct sound_header h;
    struct audio_file *f;
    if (!out) return ParamError;
    *out = NULL;
    if (!format) return ParamError;
    /* nothing is erased for what cannot be written */
    int32_t status = sound_header_make(&h, type, format, layout, layout_size, !(flags & DontPageAlign));
    if (!status) status = at_url(url, O_RDWR | O_CREAT | (flags & EraseFile ? 0 : O_EXCL), &f);
    if (status) return status;
    f->made = true;
    f->page = !(flags & DontPageAlign);
    status = ftruncate(f->fd, 0) ? Unspecified : start(f, &h, type, format);
    if (status) d_AudioFileClose(f);
    else *out = f;
    return status;
}
static int32_t d_AudioFileCreateWithURL(const void *url, uint32_t type, const AudioStreamBasicDescription *format, uint32_t flags, struct audio_file **out) {
    return ca_sound_create(url, type, format, NULL, 0, flags, out);
}
DX_FN(AudioFileCreateWithURL);
static int32_t d_AudioFileInitializeWithCallbacks(void *context, read_proc read, write_proc write, size_proc size, set_size_proc set_size, uint32_t type,
                                                  const AudioStreamBasicDescription *format, uint32_t flags, struct audio_file **out) {
    struct sound_header h;
    if (!out) return ParamError;
    *out = NULL;
    if (!read || !write || !size || !set_size || !format) return ParamError;
    int32_t status = sound_header_make(&h, type, format, NULL, 0, !(flags & DontPageAlign));
    if (status) return status;
    struct audio_file *f = calloc(1, sizeof *f);
    if (!f) return MemFull;
    *f = (struct audio_file){.source = {read, context, 0, write}, .fd = -1, .made = true, .page = !(flags & DontPageAlign), .set_size = set_size};
    if (!(status = set_size(context, 0))) status = start(f, &h, type, format);
    if (status) d_AudioFileClose(f);
    else *out = f;
    return status;
}
DX_FN(AudioFileInitializeWithCallbacks);

/* Samples over those that are there or right after them; *bytes are those that
 * were written. */
static int32_t put(struct audio_file *f, int64_t at, uint32_t *bytes, const void *from) {
    struct sound_file *s = &f->sound;
    const uint32_t want = *bytes;
    *bytes = 0;
    if (!f->source.write) return NoPermission;
    if (at < 0 || at > s->bytes) return PositionError;
    if (at + want > s->bytes) {
        if (!s->last) return NotSupported; /* what comes after them would be lost */
        if (!sound_has_room(s, at + want)) return PositionError;
    }
    int32_t status = sound_write(&f->source, s->start + at, want, from, bytes), said = 0;
    if (at + *bytes > s->bytes) {
        s->bytes = at + *bytes;
        s->packets = s->frames = s->bytes / s->largest;
        f->unsaid = true;
        if (!f->deferred) said = say_sizes(f);
    }
    return status ? status : said;
}
static int32_t d_AudioFileWriteBytes(struct audio_file *f, Boolean cache, int64_t at, uint32_t *bytes, const void *from) {
    (void)cache;
    if (!f || !bytes || !from) return ParamError;
    if (f->movie) { /* it would not say where a packet ends */
        *bytes = 0;
        return NotSupported;
    }
    return put(f, at, bytes, from);
}
DX_FN(AudioFileWriteBytes);
/* Packets of any size, after those that are there. */
static int32_t put_packets(struct audio_file *f, uint32_t bytes, const struct ca_packet *descriptions, int64_t first, uint32_t *packets, const uint8_t *from) {
    enum { MOST = 1 << 28 }; /* the size of the tables has 32 bits */
    struct sound_file *s = &f->sound;
    const uint32_t want = *packets;
    int32_t status = 0, said = 0;
    *packets = 0;
    if (first < 0 || first > s->packets) return BadPacket;
    if (first < s->packets) return NotSupported; /* what comes after it would have to move */
    if (want && !descriptions) return ParamError;
    if (want > MOST - s->packets) return PositionError;
    for (uint32_t i = 0; i < want; i++) {
        const struct ca_packet *p = &descriptions[i];
        if (p->start < 0 || p->start > bytes || !p->bytes || p->bytes > bytes - p->start || (p->frames && p->frames != AAC_FRAMES)) return ParamError;
    }
    if (first + want > f->room) {
        const int64_t room = (first + want) * 2;
        struct sound_place *more = realloc(s->places, (size_t)room * sizeof *more);
        if (!more) return MemFull;
        s->places = more;
        f->room = room;
    }
    while (*packets < want && !status) {
        const struct ca_packet *p = &descriptions[*packets];
        uint32_t together = p->bytes, n = 1, done;
        for (; *packets + n < want && p[n].start == p->start + together && p[n].bytes <= UINT32_MAX - together; n++) together += p[n].bytes;
        const int64_t at = s->start + s->bytes;
        status = sound_write(&f->source, at, together, from + p->start, &done);
        if (at + done > f->reached) f->reached = at + done;
        for (; n-- && p->bytes <= done; done -= p++->bytes, ++*packets) {
            s->places[s->packets++] = (struct sound_place){s->start + s->bytes, p->bytes};
            s->bytes += p->bytes;
            if (p->bytes > s->largest) s->largest = p->bytes;
        }
    }
    count_frames(f);
    if (want) f->unsaid = true;
    if (!f->deferred) said = say_sizes(f);
    if (s->packets < first + *packets) *packets = s->packets > first ? (uint32_t)(s->packets - first) : 0; /* some made room for the tables */
    return status ? status : said;
}
int32_t d_AudioFileWritePackets(struct audio_file *f, Boolean cache, uint32_t bytes, const struct ca_packet *descriptions, int64_t first, uint32_t *packets,
                                const void *from) {
    (void)cache;
    if (!f || !packets || !from) return ParamError;
    if (f->movie) return put_packets(f, bytes, descriptions, first, packets, from);
    /* packets of PCM are all alike */
    const uint32_t want = *packets, each = f->sound.largest;
    *packets = 0;
    if (!f->source.write) return NoPermission;
    if (first < 0 || first > f->sound.packets) return BadPacket;
    if ((uint64_t)want * each > bytes) return ParamError;
    bytes = want * each;
    int32_t status = put(f, first * each, &bytes, from);
    *packets = bytes / each;
    return status;
}
DX_FN(AudioFileWritePackets);
/* The speakers the channels are for. */
static int32_t set_layout(struct audio_file *f, const void *layout, uint32_t size) {
    struct sound_header h;
    if (!f->made) return NotSupported;
    int32_t status = sound_header_make(&h, f->sound.type, &f->sound.format, layout, size, f->page);
    return status || f->movie ? status : put_header(f, &h);
}
/* A decoder's cookie, whole or the configuration that is in it. */
static int32_t set_cookie(struct audio_file *f, const uint8_t *cookie, uint32_t size) {
    enum { STREAM = 3 };
    struct sound_file *s = &f->sound;
    struct aac_stream is;
    if (!f->movie) return UnsupportedProperty;
    if (size > UINT16_MAX || !aac_read_cookie(cookie, size, &is) || is.full_rate || is.rate != s->format.mSampleRate || is.channels != s->format.mChannelsPerFrame) return SoundFormatUnknown;
    const bool whole = *cookie == STREAM;
    if (!whole && size > AAC_LONGEST_CONFIG) return SoundFormatUnknown;
    uint8_t *made = malloc(size + AAC_AROUND_CONFIG);
    if (!made) return MemFull;
    if (whole) memcpy(made, cookie, s->cookie_size = size);
    else s->cookie_size = aac_cookie(cookie, size, AAC_PACKET_PER_CHANNEL * is.channels, 0, made);
    free(s->cookie);
    s->cookie = made;
    return 0;
}
/* The frames that the encoder put before the sound and after it, which are
 * said before the first packet or after the last. */
struct packet_table { int64_t frames; int32_t before, after; };
static int32_t set_table(struct audio_file *f, const struct packet_table *t) {
    const int64_t all = f->sound.packets * AAC_FRAMES;
    if (!f->movie) return UnsupportedProperty;
    if (t->frames < 0 || t->before < 0 || t->after < 0 || (all && (t->frames > all || t->frames + t->before + t->after != all))) return ParamError;
    f->sound.lead = t->before;
    f->tail = t->after;
    count_frames(f);
    return 0;
}
static int32_t set_delay(struct audio_file *f, int64_t frames) {
    if (!f->movie) return UnsupportedProperty;
    if (frames < 0) return ParamError;
    f->sound.delay = frames;
    f->unsaid = true;
    return f->deferred ? 0 : say_sizes(f);
}
static int32_t set_break(struct audio_file *f, const struct sound_break *b) {
    enum { MOST = 1 << 27 }; /* so that their size has 32 bits */
    struct sound_file *s = &f->sound;
    if (!f->movie) return UnsupportedProperty;
    if (b->packet < 1 || b->packet < s->packets || (s->broken && b->packet <= s->breaks[s->broken - 1].packet)) return BadPacket;
    const int64_t before = sound_time(s, (b->packet - 1) * AAC_FRAMES);
    if (b->at <= before) return ParamError;
    if (b->at - before > INT32_MAX || s->broken == MOST) return PositionError; /* many readers take a packet's time for a signed number */
    return sound_break_at(s, b->packet, b->at) ? 0 : MemFull;
}

/* ---- reading ------------------------------------------------------------------------- */

static uint32_t packet_bytes(const struct sound_file *s, int64_t packet) { return s->places ? s->places[packet].bytes : s->largest; }
static int64_t packet_offset(const struct sound_file *s, int64_t packet) { return s->places ? s->places[packet].offset : s->start + packet * s->largest; }

/* Whole packets, as many of *packets as there are and as fit in *bytes. The
 * end of the file is an error only when nothing is left: programs that give
 * up on any error would lose the last packets. */
static int32_t read_packets(struct audio_file *f, uint32_t *bytes, struct ca_packet *descriptions, int64_t first, uint32_t *packets, void *to) {
    const struct sound_file *s = &f->sound;
    uint32_t want = *packets, room = *bytes, n = 0, used = 0, got = 0;
    *packets = *bytes = 0;
    if (first < 0) return PositionError;
    if (first >= s->packets) return want ? EndOfFile : 0;
    if (want > s->packets - first) want = (uint32_t)(s->packets - first);
    while (n < want) {
        /* those that follow each other in the file are read at once */
        int64_t from = packet_offset(s, first + n), end = from;
        uint32_t whole = n;
        for (; whole < want && packet_offset(s, first + whole) == end; whole++) {
            uint32_t size = packet_bytes(s, first + whole), at = used + (uint32_t)(end - from);
            if (size > room - at) {
                want = whole;
                break;
            }
            if (descriptions && s->places) descriptions[whole] = (struct ca_packet){at, 0, size};
            end += size;
        }
        if (whole == n) break;
        int32_t status = sound_read(&f->source, from, (uint32_t)(end - from), (uint8_t *)to + used, &got);
        if (status) return status;
        if (got < end - from) return SoundDamaged; /* the file is shorter than it was */
        used += got;
        n = whole;
    }
    *packets = n;
    *bytes = used;
    return 0;
}
int32_t d_AudioFileReadPacketData(struct audio_file *f, Boolean cache, uint32_t *bytes, struct ca_packet *descriptions, int64_t first, uint32_t *packets, void *to) {
    (void)cache;
    if (!f || !bytes || !packets || !to) return ParamError;
    return read_packets(f, bytes, descriptions, first, packets, to);
}
DX_FN(AudioFileReadPacketData);
/* The older one, whose caller says nothing of the room there is. */
static int32_t d_AudioFileReadPackets(struct audio_file *f, Boolean cache, uint32_t *bytes, struct ca_packet *descriptions, int64_t first, uint32_t *packets, void *to) {
    (void)cache;
    uint32_t size = UINT32_MAX;
    if (!f || !packets || !to) return ParamError;
    int32_t status = read_packets(f, &size, descriptions, first, packets, to);
    if (bytes) *bytes = size;
    return status;
}
DX_FN(AudioFileReadPackets);

/* The packet that has a byte of the sound, counted without what is between packets. */
static int64_t packet_of_byte(const struct sound_file *s, int64_t byte, int64_t *starts) {
    if (!s->places) {
        *starts = byte / s->largest * s->largest;
        return byte / s->largest;
    }
    int64_t packet = 0, at = 0;
    while (packet < s->packets && byte - at >= s->places[packet].bytes) at += s->places[packet++].bytes;
    *starts = at;
    return packet;
}
static int32_t d_AudioFileReadBytes(struct audio_file *f, Boolean cache, int64_t at, uint32_t *bytes, void *to) {
    (void)cache;
    if (!f || !bytes || !to) return ParamError;
    const struct sound_file *s = &f->sound;
    uint32_t want = *bytes;
    *bytes = 0;
    if (at < 0) return PositionError;
    if (at < s->bytes) {
        int64_t starts, packet = packet_of_byte(s, at, &starts);
        uint32_t skip = (uint32_t)(at - starts);
        while (*bytes < want && packet < s->packets) {
            uint32_t n = s->places ? s->places[packet].bytes - skip : s->bytes - at < UINT32_MAX ? (uint32_t)(s->bytes - at) : UINT32_MAX, got;
            if (n > want - *bytes) n = want - *bytes;
            int32_t status = sound_read(&f->source, packet_offset(s, packet) + skip, n, (uint8_t *)to + *bytes, &got);
            *bytes += got;
            if (status || got < n) return status ? status : SoundDamaged;
            if (!s->places) break;
            packet++;
            skip = 0;
        }
    }
    return *bytes < want ? EndOfFile : 0;
}
DX_FN(AudioFileReadBytes);

/* ---- what is known of the sound ---------------------------------------------------------- */

struct frame_packet { int64_t frame, packet; uint32_t offset; };
struct roll { int64_t packet, before; };
struct byte_packet { int64_t byte, packet; uint32_t offset, estimated; };
struct format_item { AudioStreamBasicDescription format; uint32_t layout; };
union value {
    uint32_t number;
    int64_t large;
    double real;
    const void *object;
    AudioStreamBasicDescription format;
    struct format_item item;
    struct packet_table table;
    struct frame_packet frame;
    struct byte_packet byte;
    struct roll roll;
};
static const void *info(double seconds) {
    char text[32];
    struct cf_dict *d = d_CFDictionaryCreateMutable(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    snprintf(text, sizeof text, "%.3f", seconds);
    struct cf_string *said = d_CFStringCreateWithCString(NULL, text, CF_ASCII);
    d_CFDictionarySetValue(d, d___CFStringMakeConstantString("approximate duration in seconds"), said);
    d_CFRelease(said);
    return d;
}
/* A property, in *v or where *data then points, and its size. What asks for a
 * place in the file has it in *v already; `make` is false when only the size
 * is wanted. */
static int32_t property(const struct audio_file *f, uint32_t id, bool make, union value *v, const void **data, uint32_t *size) {
    const struct sound_file *s = &f->sound;
    const uint32_t each = s->format.mFramesPerPacket;
    const double seconds = (double)s->frames / s->format.mSampleRate;
    *data = v;
    *size = sizeof v->number;
    switch (id) {
    case FOURCC('f', 'f', 'm', 't'): v->number = s->type; return 0;
    case FOURCC('d', 'f', 'm', 't'): v->format = s->format; *size = sizeof v->format; return 0;
    case FOURCC('f', 'l', 's', 't'):
        *v = (union value){.item = {s->format, s->layout[0]}};
        *size = sizeof v->item;
        return 0;
    case FOURCC('o', 'p', 't', 'm'): v->number = 1; return 0; /* the sound is in one piece */
    case FOURCC('d', 's', 'z', 'u'): v->number = f->deferred; return 0;
    case FOURCC('m', 'g', 'i', 'c'): *data = s->cookie; *size = s->cookie_size; return s->cookie ? 0 : UnsupportedProperty;
    case FOURCC('c', 'm', 'a', 'p'): *data = s->layout; *size = sizeof s->layout; return s->layout[0] ? 0 : UnsupportedProperty;
    case FOURCC('b', 'c', 'n', 't'): v->large = s->bytes; break;
    case FOURCC('p', 'c', 'n', 't'): v->large = s->packets; break;
    case FOURCC('d', 'o', 'f', 'f'): v->large = s->start; break;
    case FOURCC('p', 's', 'z', 'e'): v->number = s->largest; return 0;
    case FOURCC('p', 'k', 'u', 'b'): v->number = f->movie ? AAC_PACKET_PER_CHANNEL * s->format.mChannelsPerFrame : s->largest; return 0;
    case FOURCC('e', 'd', 'u', 'r'): v->real = seconds; break;
    case FOURCC('b', 'r', 'a', 't'):
        v->number = seconds > 0 ? (uint32_t)((double)s->bytes * 8 / seconds + 0.5) : 0;
        return 0;
    case FOURCC('s', 'b', 't', 'd'): v->number = s->format.mBitsPerChannel; return v->number ? 0 : UnsupportedProperty;
    case FOURCC('a', 't', 'c', 't'): v->number = s->tracks; return 0;
    case SoundHasPictures: v->number = s->pictures; return 0;
    case SoundDelay: v->large = s->delay; break;
    case SoundBreaks: *data = s->breaks; *size = (uint32_t)(s->broken * (int64_t)sizeof *s->breaks); return s->broken ? 0 : UnsupportedProperty;
    case FOURCC('i', 'n', 'f', 'o'):
        *size = sizeof v->object;
        if (make) v->object = info(seconds);
        return 0;
    case FOURCC('p', 'n', 'f', 'o'):
        if (!s->places || s->type == SoundADTS) return UnsupportedProperty;
        v->table = (struct packet_table){s->frames, (int32_t)s->lead, (int32_t)(s->packets * each - s->lead - s->frames)};
        *size = sizeof v->table;
        return 0;
    case FOURCC('p', 'k', 'f', 'r'):
        v->frame.frame = v->frame.packet * each;
        *size = sizeof v->frame;
        return 0;
    case FOURCC('f', 'r', 'p', 'k'):
        *size = sizeof v->frame;
        if (v->frame.frame < 0) return ParamError;
        v->frame.packet = v->frame.frame / each;
        v->frame.offset = (uint32_t)(v->frame.frame % each);
        return 0;
    case FOURCC('p', 'k', 'r', 'l'):
        *size = sizeof v->roll;
        if (v->roll.packet < 0 || v->roll.packet > s->packets) return BadPacket;
        v->roll.before = sound_roll(s, v->roll.packet);
        return 0;
    case FOURCC('p', 'k', 'b', 'y'): {
        int64_t at = 0, packet = v->byte.packet;
        *size = sizeof v->byte;
        if (packet < 0 || packet > s->packets) return BadPacket;
        if (s->places) for (int64_t i = 0; i < packet; i++) at += s->places[i].bytes;
        else at = packet * s->largest;
        v->byte = (struct byte_packet){at, packet, 0, 0};
        return 0;
    }
    case FOURCC('b', 'y', 'p', 'k'): {
        int64_t starts, byte = v->byte.byte;
        *size = sizeof v->byte;
        if (byte < 0) return ParamError;
        v->byte.packet = packet_of_byte(s, byte, &starts);
        v->byte.offset = (uint32_t)(byte - starts);
        v->byte.estimated = 0;
        return 0;
    }
    default: return UnsupportedProperty;
    }
    *size = sizeof v->large;
    return 0;
}
int32_t d_AudioFileGetPropertyInfo(struct audio_file *f, uint32_t id, uint32_t *size, uint32_t *writable) {
    union value v = {0};
    const void *data;
    uint32_t n;
    if (!f) return ParamError;
    int32_t status = property(f, id, false, &v, &data, &n);
    if (status) return status;
    if (size) *size = n;
    if (writable) *writable = f->source.write && ((id == FOURCC('c', 'm', 'a', 'p') && f->made) || id == FOURCC('d', 's', 'z', 'u') ||
                                                  (f->movie && (id == FOURCC('m', 'g', 'i', 'c') || id == FOURCC('p', 'n', 'f', 'o'))));
    return 0;
}
DX_FN(AudioFileGetPropertyInfo);
int32_t d_AudioFileGetProperty(struct audio_file *f, uint32_t id, uint32_t *size, void *out) {
    union value v = {0};
    const void *data;
    uint32_t n;
    if (!f || !size || !out) return ParamError;
    int32_t status = property(f, id, false, &v, &data, &n);
    if (status) return status;
    if (*size < n) return BadSize;
    if (data == &v) memcpy(&v, out, n);
    if ((status = property(f, id, true, &v, &data, &(uint32_t){0}))) return status;
    memcpy(out, data, *size = n);
    return 0;
}
DX_FN(AudioFileGetProperty);
int32_t d_AudioFileSetProperty(struct audio_file *f, uint32_t id, uint32_t size, const void *data) {
    uint32_t number;
    double seconds;
    int64_t frames;
    struct packet_table table;
    if (!f || !data) return ParamError;
    if (id != FOURCC('u', 'a', 't', 'k') && !f->source.write) return NoPermission;
    if (id == FOURCC('c', 'm', 'a', 'p')) return set_layout(f, data, size);
    if (id == FOURCC('m', 'g', 'i', 'c') || id == FOURCC('p', 'n', 'f', 'o')) {
        if (id == FOURCC('p', 'n', 'f', 'o') && size != sizeof table) return BadSize;
        if (id == FOURCC('p', 'n', 'f', 'o')) memcpy(&table, data, sizeof table);
        const int32_t status = id == FOURCC('m', 'g', 'i', 'c') ? set_cookie(f, data, size) : set_table(f, &table);
        if (status) return status;
        f->unsaid = true;
        return f->deferred ? 0 : say_sizes(f);
    }
    if (id == SoundDelay) {
        if (size != sizeof frames) return BadSize;
        memcpy(&frames, data, sizeof frames);
        return set_delay(f, frames);
    }
    if (id == SoundBreaks) {
        struct sound_break one;
        if (size != sizeof one) return BadSize;
        memcpy(&one, data, sizeof one);
        return set_break(f, &one);
    }
    if (id == FOURCC('r', 's', 'r', 'v')) return size == sizeof seconds ? 0 : BadSize; /* tables that PCM does not have, and that go after the sound of the others */
    if (id != FOURCC('u', 'a', 't', 'k') && id != FOURCC('d', 's', 'z', 'u')) return UnsupportedProperty;
    if (size != sizeof number) return BadSize;
    memcpy(&number, data, sizeof number);
    if (id == FOURCC('u', 'a', 't', 'k')) return number ? NotSupported : 0;
    f->deferred = number;
    return number ? 0 : say_sizes(f);
}
DX_FN(AudioFileSetProperty);

/* ---- what kinds of file there are ----------------------------------------------------- */

static const struct kind { uint32_t type; const char *name, *extensions, *identifiers, *media; } kinds[] = {
    {SoundWAVE, "WAVE", "wav wave", "com.microsoft.waveform-audio", "audio/wav audio/x-wav audio/wave audio/vnd.wave"},
    {SoundM4A, "Apple MPEG-4 Audio", "m4a", "com.apple.m4a-audio", "audio/x-m4a audio/m4a audio/mp4"},
    {SoundM4B, "Apple MPEG-4 AudioBooks", "m4b", "com.apple.protected-mpeg-4-audio-b", "audio/x-m4b"},
    {SoundMPEG4, "MPEG-4 Audio", "mp4 mpg4", "public.mpeg-4 public.mpeg-4-audio", "audio/mp4 video/mp4"},
    {SoundADTS, "AAC ADTS", "aac adts", "public.aac-audio", "audio/aac audio/aacp audio/x-aac"},
    {SoundMP3, "MPEG Layer 3", "mp3 mpga", "public.mp3", "audio/mpeg audio/mp3 audio/mpeg3 audio/x-mp3 audio/x-mpeg audio/x-mpeg3 audio/mpg audio/x-mpg"},
    {SoundAIFF, "AIFF", "aif aiff", "public.aiff-audio", "audio/aiff audio/x-aiff"},
    {SoundAIFC, "AIFC", "aifc aif aiff", "public.aifc-audio", "audio/aiff audio/x-aiff"},
    {SoundCAF, "CAF", "caf", "com.apple.coreaudio-format", "audio/x-caf"},
};
enum { KINDS = sizeof kinds / sizeof *kinds };
/* The words of a list, added to an array; or whether a string is one of them. */
static bool words(const char *list, struct cf_array *to, const struct cf_string *is) {
    for (size_t n; *list; list += n + (list[n] == ' ')) {
        n = strcspn(list, " ");
        struct cf_string *word = d_CFStringCreateWithBytes(NULL, (const uint8_t *)list, (CFIndex)n, CF_ASCII, 0);
        bool same = is && !d_CFStringCompare(word, is, 1 /* any case */);
        if (to) d_CFArrayAppendValue(to, word);
        d_CFRelease(word);
        if (same) return true;
    }
    return false;
}
static const char *list_of(const struct kind *k, uint32_t id) {
    switch (id) {
    case FOURCC('a', 'l', 'x', 't'): case FOURCC('f', 'e', 'x', 't'): case FOURCC('t', 'e', 'x', 't'): return k->extensions;
    case FOURCC('a', 'u', 't', 'i'): case FOURCC('f', 'u', 't', 'i'): case FOURCC('t', 'u', 't', 'i'): return k->identifiers;
    case FOURCC('a', 'm', 'i', 'm'): case FOURCC('f', 'm', 'i', 'm'): case FOURCC('t', 'm', 'i', 'm'): return k->media;
    }
    return NULL;
}
/* What a type of file can be made with: how the samples are, for however many
 * channels at whatever rate. */
enum { MOST_FORMATS = 12 };
static uint32_t formats_of(uint32_t type, AudioStreamBasicDescription formats[MOST_FORMATS]) {
    uint32_t n = 0;
    if (sound_is_movie(type)) {
        formats[n++] = (AudioStreamBasicDescription){.mFormatID = FOURCC('a', 'a', 'c', ' '), .mFramesPerPacket = AAC_FRAMES};
        return n;
    }
    for (uint32_t bits = 8; bits <= 64; bits += bits < 32 ? 8 : 32)
        for (uint32_t kind = 0; kind < 8; kind++) { /* the flags of real, high byte first and signed */
            AudioStreamBasicDescription f = {44100, kAudioFormatLinearPCM, kind | kAudioFormatFlagIsPacked, bits / 8, 1, bits / 8, 1, bits, 0};
            if ((kind & kAudioFormatFlagIsFloat && kind & kAudioFormatFlagIsSignedInt) || 
                (bits == 8 && !(kind & kAudioFormatFlagIsBigEndian) == (type == SoundAIFF || type == SoundAIFC)) /* there is no order, but files say one */ || !sound_can_store(type, &f)) continue;
            formats[n++] = (AudioStreamBasicDescription){.mFormatID = f.mFormatID, .mFormatFlags = f.mFormatFlags, .mBitsPerChannel = bits};
        }
    return n;
}
union listed { uint32_t types[KINDS]; AudioStreamBasicDescription formats[MOST_FORMATS]; };
/* What there is a list of goes into *listed, in place of which *object is made
 * for the rest; *size is the value's. */
static int32_t global(uint32_t id, uint32_t given, const void *of, bool make, union listed *listed, const void **object, uint32_t *size) {
    uint32_t type = 0, n = 0, *types = listed->types;
    *object = NULL;
    *size = sizeof *object;
    if (of && given == sizeof type) memcpy(&type, of, sizeof type);
    switch (id) {
    case FOURCC('a', 'f', 'w', 'f'):
        for (int i = 0; i < KINDS; i++) if (formats_of(kinds[i].type, (AudioStreamBasicDescription[MOST_FORMATS]){0})) types[n++] = kinds[i].type;
        break;
    case FOURCC('f', 'm', 'i', 'd'):
        for (int i = 0; i < KINDS; i++) if (kinds[i].type == type) types[n++] = type == SoundM4A || type == SoundM4B || type == SoundMPEG4 || type == SoundADTS ? FOURCC('a', 'a', 'c', ' ') : type == SoundMP3 ? FOURCC('.', 'm', 'p', '3') : kAudioFormatLinearPCM;
        if (!n) return SoundTypeUnknown;
        break;
    case FOURCC('s', 'd', 'i', 'd'): {
        uint32_t both[2]; /* a type and a format */
        if (!of || given != sizeof both) return BadSize;
        memcpy(both, of, sizeof both);
        n = both[1] == (sound_is_movie(both[0]) ? FOURCC('a', 'a', 'c', ' ') : kAudioFormatLinearPCM) ? formats_of(both[0], listed->formats) : 0;
        *size = n * (uint32_t)sizeof *listed->formats;
        return n ? 0 : SoundFormatUnknown;
    }
    case FOURCC('a', 'f', 'r', 'f'):
        for (; n < KINDS; n++) types[n] = kinds[n].type;
        break;
    case FOURCC('t', 'e', 'x', 't'): case FOURCC('t', 'u', 't', 'i'): case FOURCC('t', 'm', 'i', 'm'): {
        const void *is;
        if (!of || given != sizeof is) return BadSize;
        memcpy(&is, of, sizeof is);
        for (int i = 0; i < KINDS; i++) if (words(list_of(&kinds[i], id), NULL, CF_STR((const struct cf_string *)is))) types[n++] = kinds[i].type;
        break;
    }
    case FOURCC('f', 't', 'n', 'm'):
        for (int i = 0; i < KINDS; i++) if (kinds[i].type == type) {
            if (make) *object = d_CFStringCreateWithCString(NULL, kinds[i].name, CF_ASCII);
            return 0;
        }
        return SoundTypeUnknown;
    case FOURCC('a', 'l', 'x', 't'): case FOURCC('a', 'u', 't', 'i'): case FOURCC('a', 'm', 'i', 'm'):
    case FOURCC('f', 'e', 'x', 't'): case FOURCC('f', 'u', 't', 'i'): case FOURCC('f', 'm', 'i', 'm'): {
        bool all = id >> 24 == 'a', any = all;
        for (int i = 0; i < KINDS; i++) any |= kinds[i].type == type;
        if (!any) return SoundTypeUnknown;
        if (!make) return 0;
        struct cf_array *list = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
        for (int i = 0; i < KINDS; i++) if (all || kinds[i].type == type) words(list_of(&kinds[i], id), list, NULL);
        *object = list;
        return 0;
    }
    default: return UnsupportedProperty;
    }
    *size = n * (uint32_t)sizeof *types;
    return 0;
}
static int32_t d_AudioFileGetGlobalInfoSize(uint32_t id, uint32_t given, const void *of, uint32_t *size) {
    union listed listed;
    uint32_t n;
    const void *object;
    int32_t status = global(id, given, of, false, &listed, &object, &n);
    if (!status && size) *size = n;
    return status;
}
DX_FN(AudioFileGetGlobalInfoSize);
static int32_t d_AudioFileGetGlobalInfo(uint32_t id, uint32_t given, const void *of, uint32_t *size, void *out) {
    union listed listed;
    uint32_t n;
    const void *object;
    if (!size || !out) return ParamError;
    int32_t status = global(id, given, of, false, &listed, &object, &n);
    if (status) return status;
    if (*size < n) return BadSize;
    global(id, given, of, true, &listed, &object, &n);
    memcpy(out, object ? (const void *)&object : &listed, *size = n);
    return 0;
}
DX_FN(AudioFileGetGlobalInfo);
