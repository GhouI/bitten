/* The start of a file of linear PCM, and the sizes in it, which are only known
 * when the samples are there. */
#define _GNU_SOURCE
#include <errno.h>
#include <math.h>
#include <string.h>

#include "aac.h"
#include "sound_file.h"

enum { ParamError = -50, PositionError = -40, FLOAT = kAudioFormatFlagIsFloat, SIGNED = kAudioFormatFlagIsSignedInt, BIG = kAudioFormatFlagIsBigEndian };

int32_t sound_write(const struct sound_source *to, int64_t at, uint32_t bytes, const void *from, uint32_t *done) {
    *done = 0;
    while (*done < bytes) {
        uint32_t n = 0;
        int32_t status = to->write(to->context, at + *done, bytes - *done, (const uint8_t *)from + *done, &n);
        if (n > bytes - *done) n = bytes - *done;
        *done += n;
        if (status) return status;
        if (!n) return SoundUnspecified; /* it says that all is well, but nothing goes */
    }
    return 0;
}

bool sound_can_store(uint32_t type, const AudioStreamBasicDescription *f) {
    const bool real = f->mFormatFlags & FLOAT, sign = f->mFormatFlags & SIGNED, high_first = f->mFormatFlags & BIG && f->mBitsPerChannel > 8;
    const uint64_t frame = (uint64_t)f->mChannelsPerFrame * (f->mBitsPerChannel / 8);
    enum { LowComplexity = 2 }; /* which the flags may say */
    if (sound_is_movie(type)) return f->mFormatID == FOURCC('a', 'a', 'c', ' ') && (!f->mFormatFlags || f->mFormatFlags == LowComplexity) && !f->mBytesPerPacket &&
                                     (!f->mFramesPerPacket || f->mFramesPerPacket == AAC_FRAMES) && aac_config(f->mSampleRate, f->mChannelsPerFrame, (uint8_t[2]){0});
    if (f->mFormatID != kAudioFormatLinearPCM || !(f->mSampleRate >= 1 && f->mSampleRate <= INT32_MAX) || !f->mChannelsPerFrame || f->mChannelsPerFrame > UINT16_MAX) return false;
    if (f->mFramesPerPacket != 1 || f->mBytesPerFrame != frame || f->mBytesPerPacket != frame) return false;
    if (f->mFormatFlags & kAudioFormatFlagIsNonInterleaved && f->mChannelsPerFrame > 1) return false;
    if (f->mBitsPerChannel % 8 || (real ? f->mBitsPerChannel != 32 && f->mBitsPerChannel != 64 : f->mBitsPerChannel < 8 || f->mBitsPerChannel > 32)) return false;
    switch (type) {
    case SoundWAVE: /* only samples of a byte have no sign */
        return !high_first && (real || sign == (f->mBitsPerChannel > 8)) && frame <= UINT16_MAX && llrint(f->mSampleRate) * (int64_t)frame <= UINT32_MAX;
    case SoundAIFF: return !real && sign && (high_first || f->mBitsPerChannel == 8);
    case SoundAIFC: return real ? high_first : sign && (high_first || f->mBitsPerChannel <= 16);
    case SoundCAF: return real || sign;
    }
    return false;
}

/* ---- the start of a file ------------------------------------------------------------ */

static void add(struct sound_header *h, const void *bytes, uint32_t count) {
    memcpy(h->bytes + h->size, bytes, count);
    h->size += count;
}
static void add_little(struct sound_header *h, uint64_t n, int bytes) {
    for (int i = 0; i < bytes; i++) h->bytes[h->size++] = (uint8_t)(n >> 8 * i);
}
static void add_big(struct sound_header *h, uint64_t n, int bytes) {
    while (bytes--) h->bytes[h->size++] = (uint8_t)(n >> 8 * bytes);
}
/* What each channel of a layout is; none for one that does not say it, whose
 * tag has the number of channels alone. */
enum { MOST_LABELS = 64, UseDescriptions = 0, UseBitmap = 1 << 16, UnknownLayout = (int)0xffff0000 };
static int32_t labels_of(const void *layout, uint32_t size, uint32_t channels, uint32_t labels[MOST_LABELS], int *count) {
    uint32_t tag;
    *count = 0;
    if (!layout) return 0;
    if (size < 12) return ParamError;
    memcpy(&tag, layout, sizeof tag);
    const int n = ca_layout_labels(layout, size, labels, MOST_LABELS);
    if (n < 0) return tag != UseDescriptions && tag != UseBitmap && (tag & 0xffff) == channels ? 0 : SoundFormatUnknown;
    *count = n;
    return (uint32_t)n == channels ? 0 : SoundFormatUnknown;
}
/* The speakers of a layout as WAVE names them, a bit for each in the order of
 * the channels; 0 when it does not say where they are. */
static int32_t speakers(const void *layout, uint32_t size, uint32_t channels, uint32_t *mask) {
    enum { Mono = 42 };
    uint32_t labels[MOST_LABELS];
    int count;
    int32_t status = labels_of(layout, size, channels, labels, &count);
    *mask = 0;
    if (status || !count || (count == 1 && labels[0] == Mono)) return status;
    return ca_layout_bitmap(labels, count, mask) ? 0 : SoundFormatUnknown;
}
/* The tag of a layout, and its bitmap, as AIFF and CAF files have them. */
static int32_t name_of(const void *layout, uint32_t size, uint32_t channels, uint32_t name[2]) {
    uint32_t labels[MOST_LABELS];
    int count;
    int32_t status = labels_of(layout, size, channels, labels, &count);
    name[0] = name[1] = 0;
    if (status || !layout) return status;
    if (count) return ca_name_layout(labels, count, name) ? 0 : SoundFormatUnknown;
    memcpy(name, layout, sizeof *name);
    return 0;
}
static int32_t wave_header(struct sound_header *h, const AudioStreamBasicDescription *f, const void *layout, uint32_t layout_size, bool page) {
    enum { INTEGER = 1, REAL = 3, EXTENSIBLE = 0xfffe };
    static const uint8_t rest_of_guid[14] = {0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xaa, 0, 0x38, 0x9b, 0x71};
    const uint32_t rate = (uint32_t)llrint(f->mSampleRate), kind = f->mFormatFlags & FLOAT ? REAL : INTEGER;
    uint32_t mask;
    int32_t status = speakers(layout, layout_size, f->mChannelsPerFrame, &mask);
    if (status) return status;
    const bool extensible = f->mChannelsPerFrame > 2 || (mask && mask != 3);
    add(h, "RIFF\0\0\0\0WAVEfmt ", 16);
    add_little(h, extensible ? 40 : kind == REAL ? 18 : 16, 4);
    add_little(h, extensible ? EXTENSIBLE : kind, 2);
    add_little(h, f->mChannelsPerFrame, 2);
    add_little(h, rate, 4);
    add_little(h, rate * f->mBytesPerFrame, 4);
    add_little(h, f->mBytesPerFrame, 2);
    add_little(h, f->mBitsPerChannel, 2);
    if (extensible) {
        add_little(h, 22, 2);
        add_little(h, f->mBitsPerChannel, 2);
        add_little(h, mask, 4);
        add_little(h, kind, 2);
        add(h, rest_of_guid, sizeof rest_of_guid);
    } else if (kind == REAL) add_little(h, 0, 2);
    if (kind == REAL) add(h, "fact\4\0\0\0\0\0\0\0", 12);
    if (page) { /* what a Mac fills it with */
        const uint32_t gap = SOUND_PAGE - 16 - h->size;
        add(h, "FLLR", 4);
        add_little(h, gap, 4);
        h->size += gap;
    }
    add(h, "data\0\0\0\0", 8);
    return 0;
}
/* A rate as a number of 80 bits: 15 of exponent, and all 64 of the fraction. */
static void add_extended(struct sound_header *h, double rate) {
    int power;
    const double part = frexp(rate, &power);
    add_big(h, (uint64_t)(power - 1 + 16383), 2);
    add_big(h, (uint64_t)ldexp(part, 64), 8);
}
static int32_t aiff_header(struct sound_header *h, bool named, const AudioStreamBasicDescription *f, const void *layout, uint32_t layout_size, bool page) {
    const bool real = f->mFormatFlags & FLOAT, low_first = !(f->mFormatFlags & BIG) && f->mBitsPerChannel > 8;
    uint32_t name[2];
    int32_t status = name_of(layout, layout_size, f->mChannelsPerFrame, name);
    if (status) return status;
    add(h, named ? "FORM\0\0\0\0AIFCFVER\0\0\0\4\xa2\x80\x51@COMM\0\0\0\x18" : "FORM\0\0\0\0AIFFCOMM\0\0\0\x12", named ? 32 : 20);
    add_big(h, f->mChannelsPerFrame, 2);
    add_big(h, 0, 4);
    add_big(h, f->mBitsPerChannel, 2);
    add_extended(h, f->mSampleRate);
    if (named) add(h, real ? f->mBitsPerChannel == 64 ? "fl64\0\0" : "fl32\0\0" : low_first ? "sowt\0\0" : "NONE\0\0", 6); /* and no text */
    if (name[0]) {
        add(h, "CHAN\0\0\0\x0c", 8);
        add_big(h, name[0], 4);
        add_big(h, name[1], 4);
        add_big(h, 0, 4);
    }
    if (page) {
        const uint32_t gap = SOUND_PAGE - 16 - 8 - h->size;
        add(h, "FLLR", 4);
        add_big(h, gap, 4);
        h->size += gap;
    }
    add(h, "SSND\0\0\0\x08\0\0\0\0\0\0\0\0", 16);
    return 0;
}
static int32_t caf_header(struct sound_header *h, const AudioStreamBasicDescription *f, const void *layout, uint32_t layout_size, bool page) {
    uint64_t rate;
    uint32_t name[2];
    int32_t status = name_of(layout, layout_size, f->mChannelsPerFrame, name);
    if (status) return status;
    if (!name[0] && f->mChannelsPerFrame > 2) name[0] = (uint32_t)UnknownLayout | f->mChannelsPerFrame; /* it has to say something */
    add(h, "caff\0\1\0\0desc\0\0\0\0\0\0\0\x20", 20);
    memcpy(&rate, &f->mSampleRate, sizeof rate);
    add_big(h, rate, 8);
    add_big(h, kAudioFormatLinearPCM, 4);
    add_big(h, (f->mFormatFlags & FLOAT ? 1 : 0) | (f->mFormatFlags & BIG ? 0 : 2), 4);
    add_big(h, f->mBytesPerPacket, 4);
    add_big(h, 1, 4);
    add_big(h, f->mChannelsPerFrame, 4);
    add_big(h, f->mBitsPerChannel, 4);
    if (name[0]) {
        add(h, "chan\0\0\0\0\0\0\0\x0c", 12);
        add_big(h, name[0], 4);
        add_big(h, name[1], 4);
        add_big(h, 0, 4);
    }
    if (page) {
        const uint32_t gap = SOUND_PAGE - 16 - 12 - h->size;
        add(h, "free", 4);
        add_big(h, gap, 8);
        h->size += gap;
    }
    add(h, "data", 4);
    add_big(h, UINT64_MAX, 8); /* to the end of the file, until it is known */
    add_big(h, 0, 4);
    return 0;
}
/* The speakers of a stream of AAC go by how many there are, and so does their
 * order; a layout may have it otherwise, but no other speakers. */
static int32_t in_aac(const void *layout, uint32_t size, uint32_t channels) {
    const uint32_t own[3] = {ca_aac_layout(channels)};
    uint32_t labels[MOST_LABELS], has[MOST_LABELS];
    int count;
    int32_t status = labels_of(layout, size, channels, labels, &count);
    if (status || count < 2) return status;
    ca_layout_labels(own, sizeof own, has, MOST_LABELS);
    for (int i = 0, k; i < count; i++) {
        for (k = 0; k < count && has[k] != labels[i]; k++) {}
        if (k == count) return SoundFormatUnknown;
        has[k] = UINT32_MAX;
    }
    return 0;
}
int32_t sound_header_make(struct sound_header *h, uint32_t type, const AudioStreamBasicDescription *f, const void *layout, uint32_t layout_size, bool page) {
    *h = (struct sound_header){0};
    if (type != SoundWAVE && type != SoundAIFF && type != SoundAIFC && type != SoundCAF && !sound_is_movie(type)) return SoundTypeUnknown;
    if (!sound_can_store(type, f)) return SoundFormatUnknown;
    if (sound_is_movie(type)) {
        sound_movie_header(h, type, page);
        return in_aac(layout, layout_size, f->mChannelsPerFrame);
    }
    return type == SoundWAVE ? wave_header(h, f, layout, layout_size, page) : type == SoundCAF ? caf_header(h, f, layout, layout_size, page)
                                                                            : aiff_header(h, type == SoundAIFC, f, layout, layout_size, page);
}

/* ---- sizes ---------------------------------------------------------------------------- */

bool sound_has_room(const struct sound_file *f, int64_t bytes) { return f->type == SoundCAF || f->start + bytes + 1 - 8 <= UINT32_MAX; }
int32_t sound_write_sizes(const struct sound_source *to, const struct sound_file *f) {
    const bool caf = f->type == SoundCAF;
    const uint32_t width = caf ? 8 : 4;
    const int64_t end = f->start + f->bytes, odd = !caf && f->bytes & 1;
    uint32_t done;
    int32_t status = odd ? sound_write(to, end, 1, "", &done) : 0;
    const struct { int64_t at, value; } sizes[] = {{f->count_at, f->packets}, {f->size_at, end - f->size_at - width}, {caf ? 0 : 4, end + odd - 8}};
    for (int i = 0; !status && i < 3; i++) {
        struct sound_header n;
        n.size = 0;
        if (!sizes[i].at) continue;
        if (f->type == SoundWAVE) add_little(&n, (uint64_t)sizes[i].value, 4);
        else add_big(&n, (uint64_t)sizes[i].value, (int)width);
        status = sound_write(to, sizes[i].at, width, n.bytes, &done);
    }
    return status;
}
