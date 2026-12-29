/* The start of a file of linear PCM, and the sizes in it, which are only known
 * when the samples are there. */
#define _GNU_SOURCE
#include <errno.h>
#include <math.h>
#include <string.h>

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
    const bool real = f->mFormatFlags & FLOAT, high_first = f->mFormatFlags & BIG && f->mBitsPerChannel > 8;
    const uint64_t frame = (uint64_t)f->mChannelsPerFrame * (f->mBitsPerChannel / 8);
    if (f->mFormatID != kAudioFormatLinearPCM || !(f->mSampleRate >= 1 && f->mSampleRate <= INT32_MAX) || !f->mChannelsPerFrame || f->mChannelsPerFrame > UINT16_MAX) return false;
    if (f->mFramesPerPacket != 1 || f->mBytesPerFrame != frame || f->mBytesPerPacket != frame) return false;
    if (f->mFormatFlags & kAudioFormatFlagIsNonInterleaved && f->mChannelsPerFrame > 1) return false;
    if (f->mBitsPerChannel % 8 || (real ? f->mBitsPerChannel != 32 && f->mBitsPerChannel != 64 : f->mBitsPerChannel < 8 || f->mBitsPerChannel > 32)) return false;
    switch (type) {
    case SoundWAVE: /* only samples of a byte have no sign */
        return !high_first && (real || !(f->mFormatFlags & SIGNED) == (f->mBitsPerChannel == 8)) && frame <= UINT16_MAX && llrint(f->mSampleRate) * (int64_t)frame <= UINT32_MAX;
    }
    return false;
}

/* ---- the start of a file ------------------------------------------------------------ */

static void add(struct sound_header *h, const void *bytes, uint32_t count) {
    memcpy(h->bytes + h->size, bytes, count);
    h->size += count;
}
static void little(uint8_t *to, uint64_t n, int bytes) {
    for (int i = 0; i < bytes; i++) to[i] = (uint8_t)(n >> 8 * i);
}
static void add_little(struct sound_header *h, uint64_t n, int bytes) {
    little(h->bytes + h->size, n, bytes);
    h->size += (uint32_t)bytes;
}
/* The speakers of a layout as WAVE names them, a bit for each in the order of
 * the channels; 0 when it does not say where they are. */
static int32_t speakers(const void *layout, uint32_t size, uint32_t channels, uint32_t *mask) {
    enum { MOST = 64, Mono = 42, UseDescriptions = 0, UseBitmap = 1 << 16 };
    uint32_t labels[MOST], tag;
    *mask = 0;
    if (!layout) return 0;
    if (size < 12) return ParamError;
    memcpy(&tag, layout, sizeof tag);
    const int count = ca_layout_labels(layout, size, labels, MOST);
    if (count < 0) return tag != UseDescriptions && tag != UseBitmap && (tag & 0xffff) == channels ? 0 : SoundFormatUnknown;
    if ((uint32_t)count != channels) return SoundFormatUnknown;
    if (count == 1 && labels[0] == Mono) return 0;
    return ca_layout_bitmap(labels, count, mask) ? 0 : SoundFormatUnknown;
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
int32_t sound_header_make(struct sound_header *h, uint32_t type, const AudioStreamBasicDescription *f, const void *layout, uint32_t layout_size, bool page) {
    *h = (struct sound_header){0};
    if (type != SoundWAVE) return SoundTypeUnknown;
    if (!sound_can_store(type, f)) return SoundFormatUnknown;
    return wave_header(h, f, layout, layout_size, page);
}

/* ---- sizes ---------------------------------------------------------------------------- */

bool sound_has_room(const struct sound_file *f, int64_t bytes) { return f->start + bytes + 1 - 8 <= UINT32_MAX; }
int32_t sound_write_sizes(const struct sound_source *to, const struct sound_file *f) {
    const int64_t end = f->start + f->bytes, odd = f->bytes & 1;
    uint8_t n[4];
    uint32_t done;
    int32_t status = odd ? sound_write(to, end, 1, "", &done) : 0;
    const struct { int64_t at, value; } sizes[] = {{f->count_at, f->packets}, {f->size_at, end - f->size_at - 4}, {4, end + odd - 8}};
    for (int i = 0; !status && i < 3; i++) {
        if (!sizes[i].at) continue;
        little(n, (uint64_t)sizes[i].value, sizeof n);
        status = sound_write(to, sizes[i].at, sizeof n, n, &done);
    }
    return status;
}
