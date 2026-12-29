/* ExtAudioFile: an AudioFile read from one end to the other, or from any
 * frame, in the format the program wants. Positions are in the file's own
 * frames, from the first that is heard. */
#define _GNU_SOURCE
#include <math.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "audio_file.h"
#include "sound_file.h"

enum {
    ParamError = -50, MemFull = -108, EndOfFile = -39,
    InvalidProperty = -66561, InvalidPropertySize = -66562, NonPCMClientFormat = -66563, InvalidChannelMap = -66564,
    InvalidOperationOrder = -66565, InvalidSeek = -66568,
    NotSupported = FOURCC('o', 'p', '?', '?'),
    ClientFormat = FOURCC('c', 'f', 'm', 't'), ClientLayout = FOURCC('c', 'c', 'l', 'o'), FileLayout = FOURCC('f', 'c', 'l', 'o'),
    ConverterConfig = FOURCC('a', 'c', 'c', 'f'), BufferBytes = FOURCC('i', 'o', 'b', 's'),
    MOST_PACKETS = 64, MOST_CHANNELS = 64, LARGEST_LAYOUT = 12 + 20 * MOST_CHANNELS,
};
struct packet_table { int64_t frames; int32_t before, after; };
typedef int32_t (*input_proc)(struct converter *, uint32_t *packets, AudioBufferList *data, struct ca_packet **descriptions, void *context);
struct ext_audio_file {
    struct audio_file *file;
    bool owned;
    AudioStreamBasicDescription in, out; /* the file's and the program's */
    int64_t packets, lead, frames;
    struct converter *converter; /* NULL while the two are the same */
    int64_t from, given;         /* the frame last sought, and frames of the program's since */
    int64_t packet;              /* the next one the converter gets */
    int32_t failed;              /* until the next seek */
    uint8_t *buffer;
    uint32_t room;
    struct ca_packet descriptions[MOST_PACKETS];
    uint8_t layout[LARGEST_LAYOUT];
    uint32_t layout_size; /* of the program's channels, if it said */
};

/* converter.c's, by the names programs know. */
#define CALL(name, type) ((int32_t (*) type)dx_registry_lookup("_" #name))
static void drop_converter(struct ext_audio_file *e) {
    if (e->converter) CALL(AudioConverterDispose, (struct converter *))(e->converter);
    e->converter = NULL;
}

static int64_t position(const struct ext_audio_file *e) {
    int64_t at = e->from + llrint((double)e->given * e->in.mSampleRate / e->out.mSampleRate);
    return at < e->frames ? at : e->frames;
}
static void seek(struct ext_audio_file *e, int64_t frame) {
    const uint32_t each = e->in.mFramesPerPacket;
    e->from = frame;
    e->given = 0;
    e->failed = 0;
    e->packet = (frame + e->lead) / each;
    if (!e->converter) return;
    if (each > 1 && e->packet) e->packet--; /* a packet needs the one before it to come out right */
    CALL(AudioConverterReset, (struct converter *))(e->converter);
    ca_converter_skip(e->converter, (uint32_t)(frame + e->lead - e->packet * each));
}
static int32_t feed(struct converter *c, uint32_t *packets, AudioBufferList *list, struct ca_packet **descriptions, void *context) {
    (void)c;
    struct ext_audio_file *e = context;
    int64_t left = e->packets - e->packet;
    uint32_t bytes = e->room;
    if (*packets > left) *packets = (uint32_t)left;
    if (descriptions && *packets > MOST_PACKETS) *packets = MOST_PACKETS;
    if (!*packets) return 0;
    int32_t status = d_AudioFileReadPacketData(e->file, 0, &bytes, e->descriptions, e->packet, packets, e->buffer);
    if (descriptions) *descriptions = e->descriptions;
    list->mBuffers[0].mData = e->buffer;
    list->mBuffers[0].mDataByteSize = bytes;
    e->packet += *packets;
    return status == EndOfFile ? 0 : status;
}
static uint32_t largest_packet(const struct ext_audio_file *e) {
    uint32_t most = 0;
    d_AudioFileGetProperty(e->file, FOURCC('p', 's', 'z', 'e'), &(uint32_t){sizeof most}, &most);
    return most;
}
static int32_t set_room(struct ext_audio_file *e, uint32_t bytes) {
    const uint32_t least = largest_packet(e);
    if (bytes < least) bytes = least;
    uint8_t *more = realloc(e->buffer, bytes);
    if (!more) return MemFull;
    e->buffer = more;
    e->room = bytes;
    return 0;
}

static int32_t d_ExtAudioFileDispose(struct ext_audio_file *e) {
    if (!e) return ParamError;
    drop_converter(e);
    if (e->owned) d_AudioFileClose(e->file);
    free(e->buffer);
    free(e);
    return 0;
}
DX_FN(ExtAudioFileDispose);
static int32_t d_ExtAudioFileWrapAudioFileID(struct audio_file *file, Boolean writing, struct ext_audio_file **out) {
    if (!file || !out) return ParamError;
    *out = NULL;
    if (writing) return NotSupported;
    struct ext_audio_file *e = calloc(1, sizeof *e);
    if (!e) return MemFull;
    struct packet_table table;
    e->file = file;
    d_AudioFileGetProperty(file, FOURCC('d', 'f', 'm', 't'), &(uint32_t){sizeof e->in}, &e->in);
    d_AudioFileGetProperty(file, FOURCC('p', 'c', 'n', 't'), &(uint32_t){sizeof e->packets}, &e->packets);
    e->out = e->in;
    e->frames = e->packets * e->in.mFramesPerPacket;
    if (!d_AudioFileGetProperty(file, FOURCC('p', 'n', 'f', 'o'), &(uint32_t){sizeof table}, &table)) {
        e->lead = table.before;
        e->frames = table.frames;
    }
    int32_t status = set_room(e, 32768);
    if (status) d_ExtAudioFileDispose(e);
    else *out = e;
    return status;
}
DX_FN(ExtAudioFileWrapAudioFileID);
static int32_t d_ExtAudioFileOpenURL(const void *url, struct ext_audio_file **out) {
    struct audio_file *file;
    if (!out) return ParamError;
    *out = NULL;
    int32_t status = d_AudioFileOpenURL(url, 1, 0, &file);
    if (status) return status;
    if ((status = d_ExtAudioFileWrapAudioFileID(file, 0, out))) d_AudioFileClose(file);
    else (*out)->owned = true;
    return status;
}
DX_FN(ExtAudioFileOpenURL);

/* ---- reading -------------------------------------------------------------------------- */

static int32_t d_ExtAudioFileRead(struct ext_audio_file *e, uint32_t *frames, AudioBufferList *data) {
    if (!e || !frames || !data) return ParamError;
    int32_t status = e->failed;
    if (e->out.mFormatID != kAudioFormatLinearPCM) status = InvalidOperationOrder; /* it has to say what it wants first */
    else if (data->mNumberBuffers != (e->out.mFormatFlags & kAudioFormatFlagIsNonInterleaved ? e->out.mChannelsPerFrame : 1)) status = ParamError;
    if (status) {
        *frames = 0;
        return status;
    }
    if (!e->converter) {
        uint32_t bytes = data->mBuffers[0].mDataByteSize;
        status = d_AudioFileReadPacketData(e->file, 0, &bytes, NULL, e->packet, frames, data->mBuffers[0].mData);
        data->mBuffers[0].mDataByteSize = bytes;
        e->packet += *frames;
        e->given += *frames;
        return status == EndOfFile ? 0 : status;
    }
    /* What is decoded after the last frame that is heard is left out. */
    double left = ceil((double)(e->frames - e->from) * e->out.mSampleRate / e->in.mSampleRate - 1e-6) - (double)e->given;
    if (*frames > left) *frames = left > 0 ? (uint32_t)left : 0;
    status = CALL(AudioConverterFillComplexBuffer, (struct converter *, input_proc, void *, uint32_t *, AudioBufferList *, void *))(
        e->converter, feed, e, frames, data, NULL);
    e->given += *frames;
    e->failed = status;
    return *frames ? 0 : status; /* what came before the damage is good */
}
DX_FN(ExtAudioFileRead);
static int32_t d_ExtAudioFileSeek(struct ext_audio_file *e, int64_t frame) {
    if (!e) return ParamError;
    if (frame < 0 || frame > e->frames) return InvalidSeek;
    seek(e, frame);
    return 0;
}
DX_FN(ExtAudioFileSeek);
static int32_t d_ExtAudioFileTell(struct ext_audio_file *e, int64_t *frame) {
    if (!e || !frame) return ParamError;
    *frame = position(e);
    return 0;
}
DX_FN(ExtAudioFileTell);

/* ---- properties ------------------------------------------------------------------------- */

/* Finds the program's channels among the file's, by what each layout calls them. */
static int32_t map_channels(struct ext_audio_file *e) {
    uint8_t layout[32];
    uint32_t have[MOST_CHANNELS], want[MOST_CHANNELS], size = sizeof layout;
    int32_t map[MOST_CHANNELS];
    int n = ca_layout_labels(e->layout, e->layout_size, want, MOST_CHANNELS), had;
    if (n != (int)e->out.mChannelsPerFrame) return InvalidChannelMap;
    if (!e->converter || e->in.mChannelsPerFrame == 1 || d_AudioFileGetProperty(e->file, FOURCC('c', 'm', 'a', 'p'), &size, layout)) return 0;
    if ((had = ca_layout_labels(layout, size, have, MOST_CHANNELS)) < 0) return 0;
    for (int i = 0; i < n; i++) {
        map[i] = -1;
        for (int from = 0; from < had; from++) if (have[from] == want[i]) map[i] = from;
    }
    return CALL(AudioConverterSetProperty, (struct converter *, uint32_t, uint32_t, const void *))(
        e->converter, FOURCC('c', 'h', 'm', 'p'), (uint32_t)n * (uint32_t)sizeof *map, map);
}
static int32_t set_client(struct ext_audio_file *e, const AudioStreamBasicDescription *to) {
    const int64_t at = position(e);
    struct converter *made = NULL;
    if (to->mFormatID != kAudioFormatLinearPCM) return NonPCMClientFormat;
    if (memcmp(to, &e->in, offsetof(AudioStreamBasicDescription, mReserved))) {
        int32_t status = CALL(AudioConverterNew, (const void *, const void *, struct converter **))(&e->in, to, &made);
        if (status) return status;
    }
    drop_converter(e);
    e->converter = made;
    e->out = *to;
    e->layout_size = 0;
    seek(e, at);
    return 0;
}
static int32_t d_ExtAudioFileSetProperty(struct ext_audio_file *e, uint32_t id, uint32_t size, const void *data) {
    AudioStreamBasicDescription format;
    uint32_t bytes;
    if (!e || !data) return ParamError;
    switch (id) {
    case ClientFormat:
        if (size != sizeof format) return InvalidPropertySize;
        memcpy(&format, data, sizeof format);
        return set_client(e, &format);
    case ClientLayout:
        if (size < 12 || size > sizeof e->layout) return InvalidPropertySize;
        memcpy(e->layout, data, e->layout_size = size);
        int32_t status = map_channels(e);
        if (status) e->layout_size = 0;
        return status;
    case BufferBytes:
        if (size != sizeof bytes) return InvalidPropertySize;
        memcpy(&bytes, data, sizeof bytes);
        return set_room(e, bytes);
    case ConverterConfig: return 0; /* nothing here goes by the converter's settings */
    }
    return InvalidProperty;
}
DX_FN(ExtAudioFileSetProperty);

/* What a property is, which stays where it is until the next call. */
union ext_value { uint32_t number; int64_t large; const void *object; };
static int32_t ext_property(struct ext_audio_file *e, uint32_t id, union ext_value *v, const void **data, uint32_t *size, bool *writable) {
    *data = v;
    *size = sizeof v->number;
    *writable = false;
    switch (id) {
    case FOURCC('f', 'f', 'm', 't'): *data = &e->in; *size = sizeof e->in; return 0;
    case ClientFormat: *data = &e->out; *size = sizeof e->out; *writable = true; return 0;
    case ClientLayout:
        *writable = true;
        if (!e->layout_size) return InvalidProperty;
        *data = e->layout;
        *size = e->layout_size;
        return 0;
    case FOURCC('#', 'f', 'r', 'm'): v->large = e->frames; *size = sizeof v->large; return 0;
    case FOURCC('f', 'm', 'p', 's'): v->number = largest_packet(e); return 0;
    case FOURCC('c', 'm', 'p', 's'): v->number = e->out.mBytesPerPacket; return 0;
    case BufferBytes: v->number = e->room; *writable = true; return 0;
    case FOURCC('i', 'o', 'b', 'f'): v->object = e->buffer; *size = sizeof v->object; return 0;
    case FOURCC('a', 'f', 'i', 'l'): v->object = e->file; *size = sizeof v->object; return 0;
    case FOURCC('a', 'c', 'n', 'v'): v->object = e->converter; *size = sizeof v->object; return 0;
    }
    return InvalidProperty;
}
/* What the file says itself. */
static uint32_t of_file(const struct ext_audio_file *e, uint32_t id) {
    return id == FileLayout || (id == ClientLayout && !e->layout_size && e->in.mChannelsPerFrame == e->out.mChannelsPerFrame) ? FOURCC('c', 'm', 'a', 'p')
           : id == FOURCC('x', 'p', 't', 'i') ? FOURCC('p', 'n', 'f', 'o') : 0;
}
static int32_t d_ExtAudioFileGetPropertyInfo(struct ext_audio_file *e, uint32_t id, uint32_t *size, Boolean *writable) {
    union ext_value v;
    const void *data;
    uint32_t n;
    bool can;
    if (!e) return ParamError;
    if (writable) *writable = id == ClientLayout;
    if (of_file(e, id)) return d_AudioFileGetPropertyInfo(e->file, of_file(e, id), size, NULL) ? InvalidProperty : 0;
    if (ext_property(e, id, &v, &data, &n, &can)) return InvalidProperty;
    if (size) *size = n;
    if (writable) *writable = can;
    return 0;
}
DX_FN(ExtAudioFileGetPropertyInfo);
static int32_t d_ExtAudioFileGetProperty(struct ext_audio_file *e, uint32_t id, uint32_t *size, void *out) {
    union ext_value v;
    const void *data;
    uint32_t n;
    bool can;
    if (!e || !size || !out) return ParamError;
    if (of_file(e, id)) {
        if (d_AudioFileGetPropertyInfo(e->file, of_file(e, id), &n, NULL)) return InvalidProperty;
        return *size < n ? InvalidPropertySize : d_AudioFileGetProperty(e->file, of_file(e, id), size, out);
    }
    if (ext_property(e, id, &v, &data, &n, &can)) return InvalidProperty;
    if (*size < n) return InvalidPropertySize;
    memcpy(out, data, *size = n);
    return 0;
}
DX_FN(ExtAudioFileGetProperty);
