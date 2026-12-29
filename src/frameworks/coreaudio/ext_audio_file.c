/* ExtAudioFile: an AudioFile read from one end to the other, or from any
 * frame, in the format the program wants, or written from one end to the
 * other in the format it has, encoded if that is AAC. Positions are in the
 * file's own frames, from the first that is heard. */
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
    NoPermission = FOURCC('p', 'r', 'm', '?'), NotSupported = FOURCC('o', 'p', '?', '?'), NoMoreNow = FOURCC('w', 'a', 'i', 't'),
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
    int64_t packet;              /* the next one the converter gets, or that is written */
    bool writes, over;           /* over when the converter is to give what it has left */
    bool encodes;                /* into packets of more frames than one */
    const AudioBuffer *lent;     /* what the program is writing: frames of it that were taken, and those left */
    uint32_t taken, left;
    int32_t failed;              /* until the next seek; for good when packets are missing */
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
    if (e->writes && !e->encodes) return e->packet;
    int64_t at = e->from + llrint((double)e->given * e->in.mSampleRate / e->out.mSampleRate);
    return at < e->frames || e->writes ? at : e->frames;
}
static void seek(struct ext_audio_file *e, int64_t frame) {
    const uint32_t each = e->in.mFramesPerPacket;
    e->from = frame;
    e->given = 0;
    e->failed = 0;
    e->packet = (frame + e->lead) / each;
    if (!e->converter) return;
    struct { int64_t packet, before; } roll = {e->packet, 0}; /* a packet may need others before it to come out right */
    d_AudioFileGetProperty(e->file, FOURCC('p', 'k', 'r', 'l'), &(uint32_t){sizeof roll}, &roll);
    e->packet -= roll.before;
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
    d_AudioFileGetProperty(e->file, e->writes ? FOURCC('p', 'k', 'u', 'b') : FOURCC('p', 's', 'z', 'e'), &(uint32_t){sizeof most}, &most);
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

/* ---- writing -------------------------------------------------------------------------- */

static int32_t lend(struct converter *c, uint32_t *packets, AudioBufferList *list, struct ca_packet **descriptions, void *context) {
    (void)c; (void)descriptions;
    struct ext_audio_file *e = context;
    if (*packets > e->left) *packets = e->left;
    if (!*packets) return e->over ? 0 : NoMoreNow;
    for (uint32_t i = 0; i < list->mNumberBuffers; i++) {
        list->mBuffers[i].mData = (uint8_t *)e->lent[i].mData + (size_t)e->taken * e->out.mBytesPerFrame;
        list->mBuffers[i].mDataByteSize = *packets * e->out.mBytesPerFrame;
    }
    e->taken += *packets;
    e->left -= *packets;
    return 0;
}
static int32_t store(struct ext_audio_file *e, const void *data, uint32_t bytes, uint32_t packets) {
    uint32_t n = packets;
    int32_t status = d_AudioFileWritePackets(e->file, 0, bytes, e->descriptions, e->packet, &n, data);
    e->packet += n;
    return status;
}
/* What the converter makes of all it can get, but no more than `most` packets. */
static int32_t convert(struct ext_audio_file *e, int64_t most) {
    const uint32_t room = e->encodes ? MOST_PACKETS : e->room / e->in.mBytesPerFrame;
    int32_t status = 0, stored = 0;
    while (most > 0 && !status && !stored) {
        uint32_t n = most < room ? (uint32_t)most : room;
        AudioBufferList list = {1, {{e->in.mChannelsPerFrame, e->encodes ? e->room : n * e->in.mBytesPerFrame, e->buffer}}};
        status = CALL(AudioConverterFillComplexBuffer, (struct converter *, input_proc, void *, uint32_t *, AudioBufferList *, void *))(
            e->converter, lend, e, &n, &list, e->encodes ? e->descriptions : NULL);
        if (n) stored = store(e, e->buffer, list.mBuffers[0].mDataByteSize, n);
        else if (!status) break;
        most -= n;
    }
    return stored ? stored : status == NoMoreNow ? 0 : status;
}
/* The last packets, and what a decoder needs to know of all of them: the
 * stream, and which frames are not the program's but the encoder's. */
static int32_t finish_packets(struct ext_audio_file *e, int64_t frames) {
    uint8_t cookie[128];
    uint32_t size = sizeof cookie, prime[2] = {0}; /* frames before the sound and after it */
    int32_t status = e->failed;
    if (!e->given) return 0;
    if (!status) status = convert(e, INT64_MAX);
    int32_t said = CALL(AudioConverterGetProperty, (struct converter *, uint32_t, uint32_t *, void *))(e->converter, FOURCC('c', 'm', 'g', 'c'), &size, cookie);
    if (!said) said = d_AudioFileSetProperty(e->file, FOURCC('m', 'g', 'i', 'c'), size, cookie);
    if (!said) said = CALL(AudioConverterGetProperty, (struct converter *, uint32_t, uint32_t *, void *))(e->converter, FOURCC('p', 'r', 'i', 'm'), &(uint32_t){sizeof prime}, prime);
    int64_t left = e->packet * e->in.mFramesPerPacket - prime[0];
    if (left > 0 && !said) {
        if (frames > left) frames = left; /* there was no room for them all */
        const struct packet_table table = {frames, (int32_t)prime[0], (int32_t)(left - frames)};
        said = d_AudioFileSetProperty(e->file, FOURCC('p', 'n', 'f', 'o'), sizeof table, &table);
    }
    return status ? status : said;
}
/* A rate that changes leaves frames between the last two that were given. */
static int32_t finish(struct ext_audio_file *e) {
    if (!e->writes || !e->converter) return 0;
    const int64_t all = (int64_t)ceil((double)e->given * e->in.mSampleRate / e->out.mSampleRate - 1e-6);
    e->over = true;
    int32_t status = e->encodes ? finish_packets(e, all) : convert(e, all - (e->packet - e->from));
    e->over = false;
    return status;
}
static int32_t d_ExtAudioFileWrite(struct ext_audio_file *e, uint32_t frames, const AudioBufferList *data) {
    if (!e || (!data && frames)) return ParamError;
    if (!e->writes) return InvalidOperationOrder;
    if (!frames) return 0;
    if (e->encodes && !e->converter) return InvalidOperationOrder; /* it has to say what it has first */
    if (e->failed) return e->failed;
    const uint32_t count = e->out.mFormatFlags & kAudioFormatFlagIsNonInterleaved ? e->out.mChannelsPerFrame : 1;
    if (data->mNumberBuffers != count) return ParamError;
    for (uint32_t i = 0; i < count; i++)
        if (!data->mBuffers[i].mData || data->mBuffers[i].mDataByteSize < (uint64_t)frames * e->out.mBytesPerFrame) return ParamError;
    if (!e->converter) return store(e, data->mBuffers[0].mData, frames * e->in.mBytesPerFrame, frames);
    e->lent = data->mBuffers;
    e->taken = 0;
    e->left = frames;
    e->given += frames;
    int32_t status = convert(e, INT64_MAX);
    e->left = 0;
    if (e->encodes) e->failed = status;
    return status;
}
DX_FN(ExtAudioFileWrite);
/* Written at once: nothing is lost if the program dies, and what is given is
 * free when this returns. Without frames it is only to get ready. */
static int32_t d_ExtAudioFileWriteAsync(struct ext_audio_file *e, uint32_t frames, const AudioBufferList *data) { return d_ExtAudioFileWrite(e, frames, data); }
DX_FN(ExtAudioFileWriteAsync);

static int32_t d_ExtAudioFileDispose(struct ext_audio_file *e) {
    if (!e) return ParamError;
    int32_t status = finish(e), closed = 0;
    drop_converter(e);
    if (e->owned) closed = d_AudioFileClose(e->file);
    free(e->buffer);
    free(e);
    return status ? status : closed;
}
DX_FN(ExtAudioFileDispose);
static int32_t d_ExtAudioFileWrapAudioFileID(struct audio_file *file, Boolean writing, struct ext_audio_file **out) {
    if (!file || !out) return ParamError;
    *out = NULL;
    uint32_t can = 0;
    if (writing && (d_AudioFileGetPropertyInfo(file, FOURCC('d', 's', 'z', 'u'), NULL, &can) || !can)) return NoPermission;
    struct ext_audio_file *e = calloc(1, sizeof *e);
    if (!e) return MemFull;
    struct packet_table table;
    e->file = file;
    e->writes = writing;
    d_AudioFileGetProperty(file, FOURCC('d', 'f', 'm', 't'), &(uint32_t){sizeof e->in}, &e->in);
    d_AudioFileGetProperty(file, FOURCC('p', 'c', 'n', 't'), &(uint32_t){sizeof e->packets}, &e->packets);
    e->out = e->in;
    e->encodes = writing && e->in.mFormatID != kAudioFormatLinearPCM;
    e->frames = e->packets * e->in.mFramesPerPacket;
    if (!d_AudioFileGetProperty(file, FOURCC('p', 'n', 'f', 'o'), &(uint32_t){sizeof table}, &table)) {
        e->lead = table.before;
        e->frames = table.frames;
    }
    if (writing) e->from = e->packet = e->packets; /* after what is there */
    /* An encoder cannot go on after another's packets. */
    int32_t status = e->encodes && e->packets ? NotSupported : set_room(e, 32768);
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
static int32_t d_ExtAudioFileCreateWithURL(const void *url, uint32_t type, const AudioStreamBasicDescription *format, const void *layout, uint32_t flags,
                                           struct ext_audio_file **out) {
    struct audio_file *file;
    uint32_t tag = 1, channels = 0;
    if (!out) return ParamError;
    *out = NULL;
    if (layout) memcpy(&tag, layout, sizeof tag);
    if (!tag) memcpy(&channels, (const uint8_t *)layout + 8, sizeof channels); /* it describes them one by one */
    if (channels > MOST_CHANNELS) return ParamError;
    int32_t status = ca_sound_create(url, type, format, layout, 12 + 20 * channels, flags, &file);
    if (status) return status;
    if ((status = d_ExtAudioFileWrapAudioFileID(file, 1, out))) d_AudioFileClose(file);
    else {
        (*out)->owned = true;
        /* AAC has an order of its own: the one that is asked for is the program's. */
        if (layout && (*out)->encodes) memcpy((*out)->layout, layout, (*out)->layout_size = 12 + 20 * channels);
    }
    return status;
}
DX_FN(ExtAudioFileCreateWithURL);

/* ---- reading -------------------------------------------------------------------------- */

static int32_t d_ExtAudioFileRead(struct ext_audio_file *e, uint32_t *frames, AudioBufferList *data) {
    if (!e || !frames || !data) return ParamError;
    int32_t status = e->failed;
    if (e->writes) status = InvalidOperationOrder;
    else if (e->out.mFormatID != kAudioFormatLinearPCM) status = InvalidOperationOrder; /* it has to say what it wants first */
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
    if (e->writes) return InvalidOperationOrder;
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

/* Finds the channels to make among those there are, by what each layout calls them. */
static int32_t map_channels(struct ext_audio_file *e) {
    uint8_t layout[32];
    uint32_t have[MOST_CHANNELS], want[MOST_CHANNELS], size = sizeof layout;
    int32_t map[MOST_CHANNELS];
    int n = ca_layout_labels(e->layout, e->layout_size, want, MOST_CHANNELS), had;
    if (n != (int)e->out.mChannelsPerFrame) return InvalidChannelMap;
    if (!e->converter || (e->writes ? n : (int)e->in.mChannelsPerFrame) == 1 || d_AudioFileGetProperty(e->file, FOURCC('c', 'm', 'a', 'p'), &size, layout)) return 0;
    if ((had = ca_layout_labels(layout, size, have, MOST_CHANNELS)) < 0) return 0;
    const uint32_t *make = e->writes ? have : want, *of = e->writes ? want : have;
    if (e->writes) {
        const int made = had;
        had = n;
        n = made;
    }
    for (int i = 0; i < n; i++) {
        map[i] = -1;
        for (int from = 0; from < had; from++) if (of[from] == make[i]) map[i] = from;
    }
    return CALL(AudioConverterSetProperty, (struct converter *, uint32_t, uint32_t, const void *))(
        e->converter, FOURCC('c', 'h', 'm', 'p'), (uint32_t)n * (uint32_t)sizeof *map, map);
}
static int32_t set_client(struct ext_audio_file *e, const AudioStreamBasicDescription *to) {
    const int64_t at = position(e);
    struct converter *made = NULL;
    if (to->mFormatID != kAudioFormatLinearPCM) return NonPCMClientFormat;
    if (e->encodes && e->given) return InvalidOperationOrder; /* its frames are in the encoder */
    if (memcmp(to, &e->in, offsetof(AudioStreamBasicDescription, mReserved))) {
        int32_t status = CALL(AudioConverterNew, (const void *, const void *, struct converter **))(e->writes ? to : &e->in, e->writes ? &e->in : to, &made);
        if (status) return status;
    }
    int32_t status = finish(e); /* what it was given in the format before */
    drop_converter(e);
    e->converter = made;
    e->out = *to;
    if (!e->encodes || (e->layout_size && map_channels(e))) e->layout_size = 0;
    if (!e->writes) seek(e, at);
    else {
        e->from = e->packet;
        e->given = 0;
    }
    return status;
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
    case ConverterConfig: return 0; /* what is set on the converter is in force at once */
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
    case FOURCC('#', 'f', 'r', 'm'): v->large = e->writes ? position(e) : e->frames; *size = sizeof v->large; return 0;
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
