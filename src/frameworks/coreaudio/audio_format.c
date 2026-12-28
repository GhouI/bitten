/* AudioFormat: channel layouts and what is known of a format. */
#define _GNU_SOURCE
#include <stdbool.h>
#include <string.h>

#include "coreaudio.h"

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
        if (f.mFormatID != kAudioFormatLinearPCM) { *error = FormatUnknown; return 0; }
        f.mFramesPerPacket = 1;
        if (!f.mBytesPerFrame)
            f.mBytesPerFrame = f.mBitsPerChannel / 8 * (f.mFormatFlags & kAudioFormatFlagIsNonInterleaved ? 1 : f.mChannelsPerFrame);
        f.mBytesPerPacket = f.mBytesPerFrame;
        memcpy(out, &f, sizeof f);
        return sizeof f;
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
