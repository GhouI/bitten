/* AudioFile: the packets of a file of sound and what is known of them, from a
 * URL or through a program's own functions. Files are read, not written. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdbool.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "aac.h"
#include "audio_file.h"
#include "sound_file.h"

enum {
    ParamError = -50, MemFull = -108, NotOpen = -38, EndOfFile = -39, PositionError = -40, FileNotFound = -43,
    Unspecified = FOURCC('w', 'h', 't', '?'), UnsupportedProperty = FOURCC('p', 't', 'y', '?'), BadSize = FOURCC('!', 's', 'i', 'z'),
    NoPermission = FOURCC('p', 'r', 'm', '?'), NotSupported = FOURCC('o', 'p', '?', '?'), BadPacket = FOURCC('p', 'c', 'k', '?'),
    ReadPermission = 1,
};
typedef int32_t (*read_proc)(void *context, int64_t at, uint32_t bytes, void *to, uint32_t *got);
typedef int64_t (*size_proc)(void *context);
struct audio_file {
    struct sound_source source;
    struct sound_file sound;
    int fd; /* of a file that was opened here, or -1 */
};

static int32_t read_descriptor(void *context, int64_t at, uint32_t bytes, void *to, uint32_t *got) {
    const struct audio_file *f = context;
    ssize_t n;
    do n = pread(f->fd, to, bytes, at);
    while (n < 0 && errno == EINTR);
    *got = n > 0 ? (uint32_t)n : 0;
    return n < 0 ? Unspecified : 0;
}
int32_t d_AudioFileClose(struct audio_file *f) {
    if (!f) return ParamError;
    sound_file_free(&f->sound);
    if (f->fd >= 0) close(f->fd);
    free(f);
    return 0;
}
DX_FN(AudioFileClose);
static int32_t opened(struct audio_file *f, struct audio_file **out) {
    int32_t status = sound_file_open(&f->source, &f->sound);
    if (status) d_AudioFileClose(f);
    else *out = f;
    return status;
}
int32_t d_AudioFileOpenURL(const void *url, int8_t permissions, uint32_t hint, struct audio_file **out) {
    (void)hint; /* what is in the file says it better */
    Boolean (*path_of)(const void *, Boolean, uint8_t *, CFIndex) = dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    char path[4096], mapped[4096];
    struct stat st;
    if (!out) return ParamError;
    *out = NULL;
    if (!url || !path_of(url, 1, (uint8_t *)path, sizeof path)) return ParamError;
    if (permissions != ReadPermission) return NotSupported;
    int fd = open(dx_path(path, mapped, sizeof mapped), O_RDONLY | O_CLOEXEC);
    if (fd < 0) return errno == ENOENT || errno == ENOTDIR ? FileNotFound : errno == EACCES || errno == EPERM ? NoPermission : Unspecified;
    struct audio_file *f = fstat(fd, &st) || !S_ISREG(st.st_mode) ? NULL : calloc(1, sizeof *f);
    if (!f) {
        close(fd);
        return Unspecified;
    }
    f->fd = fd;
    f->source = (struct sound_source){read_descriptor, f, st.st_size};
    return opened(f, out);
}
DX_FN(AudioFileOpenURL);
static int32_t d_AudioFileOpenWithCallbacks(void *context, read_proc read, void *write, size_proc size, void *set_size, uint32_t hint,
                                            struct audio_file **out) {
    (void)write; (void)set_size; (void)hint;
    if (!out) return ParamError;
    *out = NULL;
    if (!read || !size) return ParamError;
    struct audio_file *f = calloc(1, sizeof *f);
    if (!f) return MemFull;
    f->fd = -1;
    f->source = (struct sound_source){read, context, size(context)};
    return opened(f, out);
}
DX_FN(AudioFileOpenWithCallbacks);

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
struct byte_packet { int64_t byte, packet; uint32_t offset, estimated; };
struct packet_table { int64_t frames; int32_t before, after; };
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
    case FOURCC('m', 'g', 'i', 'c'): *data = s->cookie; *size = s->cookie_size; return s->cookie ? 0 : UnsupportedProperty;
    case FOURCC('c', 'm', 'a', 'p'): *data = s->layout; *size = sizeof s->layout; return s->layout[0] ? 0 : UnsupportedProperty;
    case FOURCC('b', 'c', 'n', 't'): v->large = s->bytes; break;
    case FOURCC('p', 'c', 'n', 't'): v->large = s->packets; break;
    case FOURCC('d', 'o', 'f', 'f'): v->large = s->start; break;
    case FOURCC('p', 's', 'z', 'e'): case FOURCC('p', 'k', 'u', 'b'): v->number = s->largest; return 0;
    case FOURCC('e', 'd', 'u', 'r'): v->real = seconds; break;
    case FOURCC('b', 'r', 'a', 't'):
        v->number = seconds > 0 ? (uint32_t)((double)s->bytes * 8 / seconds + 0.5) : 0;
        return 0;
    case FOURCC('s', 'b', 't', 'd'): v->number = s->format.mBitsPerChannel; return v->number ? 0 : UnsupportedProperty;
    case FOURCC('a', 't', 'c', 't'): v->number = s->tracks; return 0;
    case SoundHasPictures: v->number = s->pictures; return 0;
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
    if (writable) *writable = 0;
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
static int32_t d_AudioFileSetProperty(struct audio_file *f, uint32_t id, uint32_t size, const void *data) {
    uint32_t track;
    if (!f || !data) return ParamError;
    if (id != FOURCC('u', 'a', 't', 'k')) return NoPermission; /* the rest is for files that are written */
    if (size != sizeof track) return BadSize;
    memcpy(&track, data, sizeof track);
    return track ? NotSupported : 0;
}
DX_FN(AudioFileSetProperty);

/* ---- what kinds of file there are ----------------------------------------------------- */

static const struct kind { uint32_t type; const char *name, *extensions, *identifiers, *media; } kinds[] = {
    {SoundWAVE, "WAVE", "wav wave", "com.microsoft.waveform-audio", "audio/wav audio/x-wav audio/wave audio/vnd.wave"},
    {SoundM4A, "Apple MPEG-4 Audio", "m4a", "com.apple.m4a-audio", "audio/x-m4a audio/m4a audio/mp4"},
    {SoundM4B, "Apple MPEG-4 AudioBooks", "m4b", "com.apple.protected-mpeg-4-audio-b", "audio/x-m4b"},
    {SoundMPEG4, "MPEG-4 Audio", "mp4 mpg4", "public.mpeg-4 public.mpeg-4-audio", "audio/mp4 video/mp4"},
    {SoundADTS, "AAC ADTS", "aac adts", "public.aac-audio", "audio/aac audio/aacp audio/x-aac"},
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
/* Types go into types[], in place of which *object is made for the rest;
 * *size is the value's. */
static int32_t global(uint32_t id, uint32_t given, const void *of, bool make, uint32_t types[KINDS], const void **object, uint32_t *size) {
    uint32_t type = 0, n = 0;
    *object = NULL;
    *size = sizeof *object;
    if (of && given == sizeof type) memcpy(&type, of, sizeof type);
    switch (id) {
    case FOURCC('a', 'f', 'w', 'f'): *size = 0; return 0;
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
    uint32_t types[KINDS], n;
    const void *object;
    int32_t status = global(id, given, of, false, types, &object, &n);
    if (!status && size) *size = n;
    return status;
}
DX_FN(AudioFileGetGlobalInfoSize);
static int32_t d_AudioFileGetGlobalInfo(uint32_t id, uint32_t given, const void *of, uint32_t *size, void *out) {
    uint32_t types[KINDS], n;
    const void *object;
    if (!size || !out) return ParamError;
    int32_t status = global(id, given, of, false, types, &object, &n);
    if (status) return status;
    if (*size < n) return BadSize;
    global(id, given, of, true, types, &object, &n);
    memcpy(out, object ? (const void *)&object : types, *size = n);
    return 0;
}
DX_FN(AudioFileGetGlobalInfo);
