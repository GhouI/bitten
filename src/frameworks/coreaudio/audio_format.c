/* AudioFormat: channel layouts and what is known of a format. */
#define _GNU_SOURCE
#include <math.h>
#include <stdbool.h>
#include <string.h>

#include "aac.h"
#include "coreaudio.h"
#include "mp3.h"

enum { UseDescriptions = 0, FormatUnsupportedProperty = FOURCC('p', 'r', 'o', 'p'),
       FormatBadSize = FOURCC('!', 's', 'i', 'z'), FormatUnknown = FOURCC('!', 'f', 'm', 't') };
struct channel { uint32_t label, flags; float place[3]; };
struct channel_layout { uint32_t tag, bitmap, count; struct channel channels[]; };
/* The labels of a layout tag's channels, in order; -1 for a tag not listed. */
static int layout_labels(uint32_t tag, uint8_t labels[32]) {
    enum { L = 1, R, C, LFE, Ls, Rs, Lc, Rc, Cs, Rls = 33, Rrs, Mono = 42 };
    static const struct { uint32_t tag; uint8_t labels[8]; } known[] = {
        {100u << 16 | 1, {Mono}}, {101u << 16 | 2, {L, R}}, {102u << 16 | 2, {L, R}}, {103u << 16 | 2, {L, R}},
        {108u << 16 | 4, {L, R, Ls, Rs}}, {113u << 16 | 3, {L, R, C}}, {114u << 16 | 3, {C, L, R}},
        {115u << 16 | 4, {L, R, C, Cs}}, {116u << 16 | 4, {C, L, R, Cs}}, {117u << 16 | 5, {L, R, C, Ls, Rs}},
        {118u << 16 | 5, {L, R, Ls, Rs, C}}, {119u << 16 | 5, {L, C, R, Ls, Rs}}, {120u << 16 | 5, {C, L, R, Ls, Rs}},
        {121u << 16 | 6, {L, R, C, LFE, Ls, Rs}}, {122u << 16 | 6, {L, R, Ls, Rs, C, LFE}},
        {123u << 16 | 6, {L, C, R, Ls, Rs, LFE}}, {124u << 16 | 6, {C, L, R, Ls, Rs, LFE}},
        {125u << 16 | 7, {L, R, C, LFE, Ls, Rs, Cs}}, {126u << 16 | 8, {L, R, C, LFE, Ls, Rs, Lc, Rc}},
        {127u << 16 | 8, {C, Lc, Rc, L, R, Ls, Rs, LFE}}, {128u << 16 | 8, {L, R, C, LFE, Ls, Rs, Rls, Rrs}}};
    for (size_t i = 0; i < sizeof known / sizeof *known; i++)
        if (known[i].tag == tag) {
            memcpy(labels, known[i].labels, 8);
            return (int)(tag & 0xffff);
        }
    return -1;
}
bool ca_layout_bitmap(const uint32_t *labels, int count, uint32_t *bitmap) {
    *bitmap = 0;
    for (int i = 0; i < count; i++) {
        const uint32_t bit = labels[i] - 1;
        if (bit > 17 || *bitmap >> bit) return false; /* it has no bit, or comes after one that is higher */
        *bitmap |= 1u << bit;
    }
    return count > 0;
}
bool ca_name_layout(const uint32_t *labels, int count, uint32_t layout[2]) {
    for (uint32_t kind = 100; count > 0 && count <= 8 && kind <= 128; kind++) {
        uint8_t has[32];
        int same = 0;
        if (layout_labels(kind << 16 | (uint32_t)count, has) != count) continue;
        while (same < count && has[same] == labels[same]) same++;
        if (same < count) continue;
        layout[0] = kind << 16 | (uint32_t)count;
        layout[1] = 0;
        return true;
    }
    uint32_t bitmap;
    if (!ca_layout_bitmap(labels, count, &bitmap)) return false;
    layout[0] = 1 << 16;
    layout[1] = bitmap;
    return true;
}
uint32_t ca_aac_layout(uint32_t channels) {
    static const uint8_t kinds[9] = {0, 100, 101, 114, 116, 120, 124, 0, 127}; /* mono, stereo, MPEG 3.0 B, 4.0 B, 5.0 D, 5.1 D, 7.1 B */
    return channels < sizeof kinds && kinds[channels] ? (uint32_t)kinds[channels] << 16 | channels : 0;
}
int ca_layout_labels(const void *layout, uint32_t size, uint32_t *labels, int room) {
    enum { UseBitmap = 1 << 16, Head = offsetof(struct channel_layout, channels) };
    struct channel_layout l;
    uint8_t known[32];
    int count = 0;
    if (size < Head) return -1;
    memcpy(&l, layout, Head);
    if (l.tag == UseDescriptions) {
        if (l.count > (uint32_t)room || size < Head + l.count * sizeof(struct channel)) return -1;
        for (; count < (int)l.count; count++) memcpy(&labels[count], (const uint8_t *)layout + Head + (size_t)count * sizeof(struct channel), sizeof *labels);
        return count;
    }
    if (l.tag == UseBitmap) {
        for (int bit = 0; bit < 32; bit++) if (l.bitmap >> bit & 1) known[count++] = (uint8_t)(bit + 1);
    } else count = layout_labels(l.tag, known);
    if (count > room) return -1;
    for (int i = 0; i < count; i++) labels[i] = known[i];
    return count;
}
/* How loud each channel is in the left and in the right when two are to play
 * them all: the middle and the sides go in at half their power. */
void ca_stereo_gains(const void *layout, uint32_t size, uint32_t channels, float (*gains)[2]) {
    enum { L = 1, R, C, Ls = 5, Rs, Lc, Rc, Cs, Lsd, Rsd, Rls = 33, Rrs, Mono = 42 };
    uint32_t labels[64];
    const bool named = channels <= 64 && layout && ca_layout_labels(layout, size, labels, 64) == (int)channels;
    const float half = (float)M_SQRT1_2;
    for (uint32_t c = 0; c < channels; c++) {
        const uint32_t label = named ? labels[c] : c < 2 ? c + 1 : 0;
        float *g = gains[c];
        g[0] = g[1] = 0;
        if (channels == 1) g[0] = g[1] = 1;
        else if (label == L || label == R) g[label == R] = 1;
        else if (label == C || label == Mono) g[0] = g[1] = half;
        else if (label == Cs) g[0] = g[1] = 0.5f;
        else if (label == Ls || label == Lc || label == Lsd || label == Rls) g[0] = half;
        else if (label == Rs || label == Rc || label == Rsd || label == Rrs) g[1] = half;
    }
}
DX_EXPORT("_bitten_stereo_gains", ca_stereo_gains);
/* The formats a stream with this cookie can be decoded as, the fullest first. */
struct list_item { AudioStreamBasicDescription format; uint32_t layout; };
static uint32_t format_list(uint32_t spec_size, const void *spec, struct list_item list[3], int32_t *error) {
    struct { AudioStreamBasicDescription format; const uint8_t *cookie; uint32_t cookie_size; } info;
    enum { Given = 52 };
    if (!spec || spec_size < Given) { *error = FormatBadSize; return 0; }
    memcpy(&info, spec, Given);
    struct aac_stream s;
    if (info.format.mFormatID != FOURCC('a', 'a', 'c', ' ') || !info.cookie || !aac_read_cookie(info.cookie, info.cookie_size, &s)) { *error = FormatUnknown; return 0; }
    uint32_t n = 0;
    memset(list, 0, 3 * sizeof *list);
    if (s.parametric) list[n++].format = (AudioStreamBasicDescription){s.full_rate, FOURCC('a', 'a', 'c', 'p'), 0, 0, 2 * AAC_FRAMES, 0, 2, 0, 0};
    if (s.full_rate) list[n++].format = (AudioStreamBasicDescription){s.full_rate, FOURCC('a', 'a', 'c', 'h'), 0, 0, 2 * AAC_FRAMES, 0, s.channels, 0, 0};
    list[n++].format = (AudioStreamBasicDescription){s.rate, FOURCC('a', 'a', 'c', ' '), 0, 0, AAC_FRAMES, 0, s.channels, 0, 0};
    for (uint32_t i = 0; i < n; i++) list[i].layout = ca_aac_layout(list[i].format.mChannelsPerFrame);
    return n * (uint32_t)sizeof *list;
}
/* The value's size, written to `out` when there is room for it; an error is
 * left in *error. */
static uint32_t format_value(uint32_t property, uint32_t spec_size, const void *spec, uint32_t room, void *out, int32_t *error) {
    *error = 0;
    if (property == FOURCC('c', 'm', 'p', 'l') || property == FOURCC('c', 'm', 'p', 'b')) {
        uint32_t wanted;
        uint8_t labels[32];
        int count = 0;
        if (!spec || spec_size < sizeof wanted) { *error = FormatBadSize; return 0; }
        memcpy(&wanted, spec, sizeof wanted);
        if (property == FOURCC('c', 'm', 'p', 'l')) count = layout_labels(wanted, labels);
        else for (int bit = 0; bit < 32; bit++) if (wanted >> bit & 1) labels[count++] = (uint8_t)(bit + 1);
        if (count < 0) { *error = FormatUnknown; return 0; }
        /* the type ends in at least one description */
        uint32_t size = (uint32_t)(sizeof(struct channel_layout) + (count ? (size_t)count : 1) * sizeof(struct channel));
        if (!out) return size;
        if (room < size) { *error = FormatBadSize; return 0; }
        struct channel_layout *layout = out;
        memset(layout, 0, size);
        layout->tag = UseDescriptions;
        layout->count = (uint32_t)count;
        for (int i = 0; i < count; i++) layout->channels[i].label = labels[i];
        return size;
    }
    if (property == FOURCC('f', 'm', 't', 'i')) {
        AudioStreamBasicDescription f;
        if (!out) return sizeof f;
        if (room < sizeof f) { *error = FormatBadSize; return 0; }
        memcpy(&f, out, sizeof f);
        struct aac_stream s;
        if (f.mFormatID == FOURCC('a', 'a', 'c', ' ') && (!spec || !spec_size || aac_read_cookie(spec, spec_size, &s))) {
            if (!spec || !spec_size) s = (struct aac_stream){.rate = (uint32_t)f.mSampleRate, .channels = f.mChannelsPerFrame};
            f = (AudioStreamBasicDescription){s.rate, f.mFormatID, 0, 0, AAC_FRAMES, 0, s.channels, 0, 0};
            memcpy(out, &f, sizeof f);
            return sizeof f;
        }
        if (f.mFormatID == FOURCC('.', 'm', 'p', '3') && mp3_frames(f.mSampleRate) && f.mChannelsPerFrame - 1 < 2) {
            f = (AudioStreamBasicDescription){f.mSampleRate, f.mFormatID, 0, 0, mp3_frames(f.mSampleRate), 0, f.mChannelsPerFrame, 0, 0};
            memcpy(out, &f, sizeof f);
            return sizeof f;
        }
        if (f.mFormatID != kAudioFormatLinearPCM) { *error = FormatUnknown; return 0; }
        f.mFramesPerPacket = 1;
        if (!f.mBytesPerFrame)
            f.mBytesPerFrame = f.mBitsPerChannel / 8 * (f.mFormatFlags & kAudioFormatFlagIsNonInterleaved ? 1 : f.mChannelsPerFrame);
        f.mBytesPerPacket = f.mBytesPerFrame;
        memcpy(out, &f, sizeof f);
        return sizeof f;
    }
    if (property == FOURCC('f', 'l', 's', 't')) {
        struct list_item list[3];
        uint32_t size = format_list(spec_size, spec, list, error);
        if (*error || !out) return size;
        if (room < sizeof *list) { *error = FormatBadSize; return 0; }
        if (size > room) size = room / sizeof *list * sizeof *list;
        memcpy(out, list, size);
        return size;
    }
    *error = FormatUnsupportedProperty;
    return 0;
}
static int32_t d_AudioFormatGetPropertyInfo(uint32_t property, uint32_t spec_size, const void *spec, uint32_t *size) {
    int32_t error;
    uint32_t n = format_value(property, spec_size, spec, 0, NULL, &error);
    if (size) *size = n;
    return error;
}
DX_FN(AudioFormatGetPropertyInfo);
static int32_t d_AudioFormatGetProperty(uint32_t property, uint32_t spec_size, const void *spec, uint32_t *size, void *out) {
    int32_t error;
    if (!size || !out) return -50;
    uint32_t n = format_value(property, spec_size, spec, *size, out, &error);
    if (!error) *size = n;
    return error;
}
DX_FN(AudioFormatGetProperty);
