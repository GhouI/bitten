/* Files of compressed sound: AAC-LC in MPEG-4 (.m4a, .mp4) and QuickTime
 * files, and in ADTS streams (.aac); and the reader that decodes them with an
 * AudioConverter. What would come out wrong is not opened at all: HE-AAC that
 * says it is, other codecs, encrypted sound, movies with pictures or in
 * fragments, and edits other than one stretch of the track. */
#import "AVHost.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

enum { FRAMES = 1024 }; /* in a packet of AAC-LC */
struct place { uint64_t offset; uint32_t bytes; };

/* ---- MPEG-4 files ------------------------------------------------------------- */

struct span { const uint8_t *at; size_t bytes; };
static uint64_t big(const uint8_t *p, int bytes) {
    uint64_t n = 0;
    while (bytes--) n = n << 8 | *p++;
    return n;
}
/* Takes the next box out of a span; NO at its end, or if the box is damaged. */
static BOOL next_box(struct span *in, uint32_t *type, struct span *body) {
    if (in->bytes < 8) return NO;
    uint64_t size = big(in->at, 4), head = 8;
    *type = (uint32_t)big(in->at + 4, 4);
    if (size == 1) {
        if (in->bytes < 16) return NO;
        size = big(in->at + 8, 8);
        head = 16;
    } else if (!size) size = in->bytes;
    if (size < head || size > in->bytes) return NO;
    *body = (struct span){in->at + head, size - head};
    in->at += size;
    in->bytes -= size;
    return YES;
}
static struct span box(struct span in, uint32_t wanted) {
    uint32_t type;
    struct span body;
    while (next_box(&in, &type, &body)) if (type == wanted) return body;
    return (struct span){0};
}
/* A table's entries after its version, flags and count, if they are all there. */
static struct span entries(struct span table, size_t each, uint64_t *count) {
    *count = 0;
    if (table.bytes < 8 || big(table.at + 4, 4) > (table.bytes - 8) / each) return (struct span){0};
    *count = big(table.at + 4, 4);
    return (struct span){table.at + 8, *count * each};
}
/* The elementary stream descriptor of a track's only kind of sample. */
static struct span descriptor(struct span stbl) {
    struct span kinds = box(stbl, 'stsd'), entry;
    uint32_t type;
    if (kinds.bytes < 8 || big(kinds.at + 4, 4) != 1) return (struct span){0};
    kinds = (struct span){kinds.at + 8, kinds.bytes - 8};
    if (!next_box(&kinds, &type, &entry) || type != 'mp4a' || entry.bytes < 28) return (struct span){0};
    static const uint8_t heads[3] = {28, 44, 64}; /* by QuickTime's version of the entry */
    uint64_t version = big(entry.at + 8, 2);
    if (version > 2 || entry.bytes < heads[version]) return (struct span){0};
    struct span parts = {entry.at + heads[version], entry.bytes - heads[version]}, found = box(parts, 'esds');
    if (!found.at) found = box(box(parts, 'wave'), 'esds');
    return found.bytes > 4 ? (struct span){found.at + 4, found.bytes - 4} : (struct span){0};
}
/* Where each packet is. */
static struct place *places(struct span stbl, size_t file, int64_t *count) {
    uint64_t runs, chunks, sizes;
    struct span wide = box(stbl, 'co64'), size = box(stbl, 'stsz');
    int width = wide.at ? 8 : 4;
    struct span run = entries(box(stbl, 'stsc'), 12, &runs), chunk = entries(wide.at ? wide : box(stbl, 'stco'), (size_t)width, &chunks);
    if (!runs || !chunks || size.bytes < 12) return NULL;
    uint64_t same = big(size.at + 4, 4), n = 0, at = 0;
    sizes = big(size.at + 8, 4);
    if (!sizes || sizes > (same ? file / same : (size.bytes - 12) / 4)) return NULL;
    struct place *all = malloc(sizes * sizeof *all);
    for (uint64_t c = 0; all && c < chunks && n < sizes; c++) {
        while (at + 1 < runs && big(run.at + 12 * (at + 1), 4) <= c + 1) at++;
        uint64_t offset = big(chunk.at + c * (uint64_t)width, width);
        for (uint64_t left = big(run.at + 12 * at + 4, 4); left && n < sizes; left--) {
            uint32_t bytes = (uint32_t)(same ? same : big(size.at + 12 + 4 * n, 4));
            if (offset > file || bytes > file - offset) goto bad;
            all[n++] = (struct place){offset, bytes};
            offset += bytes;
        }
    }
    if (n == sizes) {
        *count = (int64_t)n;
        return all;
    }
bad:
    free(all);
    return NULL;
}
/* A header's time scale. */
static uint32_t scale_of(struct span header) {
    size_t at = header.bytes && *header.at ? 20 : 12;
    return header.bytes >= at + 4 ? (uint32_t)big(header.at + at, 4) : 0;
}
/* iTunes' own note of the frames before the sound and in it, in hexadecimal,
 * which files without an edit have instead. */
static BOOL gapless(struct span movie, int64_t *lead, int64_t *frames) {
    struct span meta = box(box(movie, 'udta'), 'meta'), items, item;
    if (meta.bytes < 4) return NO;
    items = box((struct span){meta.at + 4, meta.bytes - 4}, 'ilst');
    for (uint32_t type; next_box(&items, &type, &item);) {
        struct span name = box(item, 'name'), data = box(item, 'data');
        if (type != '----' || name.bytes != 12 || memcmp(name.at + 4, "iTunSMPB", 8) || data.bytes < 8) continue;
        NSString *text = [[NSString alloc] initWithBytes:data.at + 8 length:data.bytes - 8 encoding:NSASCIIStringEncoding];
        NSArray<NSString *> *numbers = [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet] componentsSeparatedByString:@" "];
        if (numbers.count < 4) return NO;
        *lead = strtoll(numbers[1].UTF8String, NULL, 16);
        *frames = strtoll(numbers[3].UTF8String, NULL, 16);
        return *lead >= 0 && *frames > 0;
    }
    return NO;
}
/* The frames of a track that are heard: from *lead on, *frames of them. */
static BOOL heard(struct span movie, struct span track, struct span stbl, uint32_t media, double rate, int64_t packets, int64_t *lead, int64_t *frames) {
    uint64_t runs, edits;
    struct span run = entries(box(stbl, 'stts'), 8, &runs), list = box(box(track, 'edts'), 'elst');
    uint32_t clock = scale_of(box(movie, 'mvhd'));
    double lasts = 0;
    for (uint64_t i = 0; i < runs; i++) lasts += (double)big(run.at + 8 * i, 4) * (double)big(run.at + 8 * i + 4, 4);
    int64_t all = llrint(lasts * rate / media), most = packets * FRAMES;
    if (all < most - 2 * FRAMES || all > most + FRAMES) return NO; /* packets that are not one after another */
    if (all > most) all = most;
    *lead = 0;
    *frames = all;
    if (!list.at || (list.bytes >= 8 && !big(list.at + 4, 4))) {
        int64_t before, sound;
        if (gapless(movie, &before, &sound) && before < all && sound <= all - before) {
            *lead = before;
            *frames = sound;
        }
        return *frames > 0;
    }
    int width = list.bytes && *list.at ? 8 : 4;
    struct span edit = entries(list, (size_t)(2 * width + 4), &edits);
    if (edits != 1 || !clock || big(edit.at + 2 * width, 4) != 0x10000) return NO;
    uint64_t length = big(edit.at, width), start = big(edit.at + width, width);
    if (start >> (8 * width - 1)) return NO; /* silence, not a place in the track */
    *lead = llrint((double)start * rate / media);
    if (*lead < 0 || *lead >= all) return NO;
    *frames = all - *lead;
    /* The movie's clock may be too coarse to say where the last frame is. */
    double tells = (double)length * rate / clock, slack = clock < rate ? rate / clock : 0;
    if (length && tells < (double)*frames - slack) *frames = llrint(tells);
    return *frames > 0;
}

/* ---- the file ------------------------------------------------------------------ */

typedef struct { AudioStreamBasicDescription format; UInt32 layout; } BNFormatItem;
extern OSStatus AudioFormatGetProperty(UInt32 property, UInt32 specifierSize, const void *specifier, UInt32 *size, void *out);

@implementation BNCodedFile {
    NSData *_file;
    struct place *_places;
}
- (instancetype)initWithFile:(NSData *)file {
    if (!(self = [self init])) return nil;
    _file = file;
    if (![self _readMovie] && ![self _readStream]) return nil;
    for (int64_t i = 0; i < _packets; i++) _bytes += _places[i].bytes;
    _duration = CMTimeMake(_frames, (int32_t)_format.mSampleRate);
    return self;
}
- (void)dealloc { free(_places); }
/* What the stream says of itself; NO if there is more to it than AAC-LC. */
- (BOOL)_describe:(const uint8_t *)cookie bytes:(size_t)bytes {
    const struct { AudioStreamBasicDescription format; const void *cookie; UInt32 bytes; } info = {{.mFormatID = kAudioFormatMPEG4AAC}, cookie, (UInt32)bytes};
    BNFormatItem fullest;
    UInt32 size = sizeof fullest;
    if (AudioFormatGetProperty('flst', sizeof info, &info, &size, &fullest) || fullest.format.mFormatID != kAudioFormatMPEG4AAC) return NO;
    _format = fullest.format;
    const UInt32 layout[8] = {fullest.layout};
    return !CMAudioFormatDescriptionCreate(NULL, &_format, sizeof layout, layout, bytes, cookie, NULL, &_formatDescription);
}
- (BOOL)_readMovie {
    struct span movie = box((struct span){_file.bytes, _file.length}, 'moov'), rest = movie, track, stbl = {0}, sound = {0};
    uint32_t type, media = 0;
    if (!movie.at || box(movie, 'mvex').at) return NO;
    while (next_box(&rest, &type, &track)) {
        struct span inside = type == 'trak' ? box(track, 'mdia') : (struct span){0}, handler = box(inside, 'hdlr');
        uint32_t kind = handler.bytes >= 12 ? (uint32_t)big(handler.at + 8, 4) : 0;
        if (kind == 'vide') return NO;
        if (kind != 'soun' || sound.at) continue; /* the first is the one that plays */
        sound = track;
        media = scale_of(box(inside, 'mdhd'));
        stbl = box(box(inside, 'minf'), 'stbl');
    }
    struct span cookie = descriptor(stbl);
    if (!cookie.at || !media || ![self _describe:cookie.at bytes:cookie.bytes]) return NO;
    _places = places(stbl, _file.length, &_packets);
    return _places && heard(movie, sound, stbl, media, _format.mSampleRate, _packets, &_lead, &_frames);
}
/* ADTS: each packet has a header, which says the same in all of them. */
- (BOOL)_readStream {
    const uint8_t *p = _file.bytes;
    size_t size = _file.length, at = 0, room = 0;
    uint32_t kind = 0;
    if (size > 10 && !memcmp(p, "ID3", 3)) at = 10 + ((size_t)(p[6] & 127) << 21 | (p[7] & 127) << 14 | (p[8] & 127) << 7 | (p[9] & 127)) + (p[5] & 16 ? 10 : 0);
    while (at < size && size - at >= 7) {
        const uint8_t *h = p + at;
        size_t bytes = (size_t)(h[3] & 3) << 11 | h[4] << 3 | h[5] >> 5, head = h[1] & 1 ? 7 : 9;
        uint32_t is = h[2] >> 6 << 7 | (h[2] >> 2 & 15) << 3 | (h[2] & 1) << 2 | h[3] >> 6;
        if (h[0] != 0xff || (h[1] & 0xf6) != 0xf0) {
            if (_packets && size - at == 128 && !memcmp(h, "TAG", 3)) break;
            return NO;
        }
        if (bytes <= head || h[6] & 3 || (_packets && is != kind)) return NO;
        if (bytes > size - at) break; /* cut off */
        if ((size_t)_packets == room) {
            struct place *more = realloc(_places, (room = room * 2 + 256) * sizeof *more);
            if (!more) return NO;
            _places = more;
        }
        _places[_packets++] = (struct place){at + head, (uint32_t)(bytes - head)};
        kind = is;
        at += bytes;
    }
    if (_packets < 2 || kind >> 7 != 1) return NO; /* 1 is Low Complexity */
    const uint8_t config[2] = {(uint8_t)(2 << 3 | (kind >> 3 & 15) >> 1), (uint8_t)((kind >> 3 & 15) << 7 | (kind & 7) << 3)};
    const uint8_t cookie[] = {3, 25, 0, 0, 0, 4, 17, 0x40, 0x15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 2, config[0], config[1], 6, 1, 2};
    _frames = _packets * FRAMES;
    return [self _describe:cookie bytes:sizeof cookie];
}
/* Interleaved floats, with left and right first. */
- (AudioStreamBasicDescription)plainFormat {
    UInt32 channels = _format.mChannelsPerFrame, frame = channels * 4;
    return (AudioStreamBasicDescription){_format.mSampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, frame, 1, frame, channels, 32, 0};
}
- (const uint8_t *)packet:(int64_t)packet bytes:(UInt32 *)bytes {
    *bytes = _places[packet].bytes;
    return (const uint8_t *)_file.bytes + _places[packet].offset;
}
- (CMSampleBufferRef)newSamplesFrom:(int64_t)first count:(int64_t)count {
    if (first < 0 || first >= _packets || count < 1) return NULL;
    if (count > _packets - first) count = _packets - first;
    size_t bytes = 0, at = 0;
    AudioStreamPacketDescription *each = malloc((size_t)count * sizeof *each);
    for (int64_t i = 0; i < count; i++) {
        each[i] = (AudioStreamPacketDescription){(int64_t)bytes, 0, _places[first + i].bytes};
        bytes += each[i].mDataByteSize;
    }
    CMBlockBufferRef block = NULL;
    CMSampleBufferRef made = NULL;
    if (!CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, kCMBlockBufferAssureMemoryNowFlag, &block)) {
        for (int64_t i = 0; i < count; at += each[i++].mDataByteSize)
            CMBlockBufferReplaceDataBytes((const uint8_t *)_file.bytes + _places[first + i].offset, block, at, each[i].mDataByteSize);
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, _formatDescription, count,
                                                             CMTimeMake(first * FRAMES - _lead, (int32_t)_format.mSampleRate), each, &made);
        CFRelease(block);
    }
    free(each);
    return made;
}
@end

/* ---- reading --------------------------------------------------------------------- */

@implementation BNSoundReader {
    BNSoundFile *_file;
    BNCodedFile *_coded;
    BOOL _stored;
    int64_t _at, _end;       /* frames */
    int64_t _packet, _skip;  /* the next to read, and frames of it to leave out */
    AudioConverterRef _converter;
    CMFormatDescriptionRef _plain;
    AudioStreamPacketDescription _description;
}
- (instancetype)initWithFile:(BNSoundFile *)file stored:(BOOL)stored from:(int64_t)first to:(int64_t)end {
    if (!(self = [super init])) return nil;
    _file = file;
    _stored = stored;
    _at = first < 0 ? 0 : first;
    _end = end > file.frames ? file.frames : end;
    if (![file isKindOfClass:BNCodedFile.class]) return self;
    _coded = (BNCodedFile *)file;
    /* A packet needs the one before it to come out right. */
    _packet = (_at + _coded.lead) / FRAMES;
    if (_packet) _packet--;
    _skip = _at + _coded.lead - _packet * FRAMES;
    if (stored) return self;
    static const UInt32 leftFirst[9] = {0, 100, 101, 113, 115, 117, 121, 0, 126}; /* kAudioChannelLayoutTag_MPEG_5_1_A, and so on */
    const AudioStreamBasicDescription plain = file.plainFormat;
    const UInt32 channels = plain.mChannelsPerFrame, layout[8] = {leftFirst[channels] << 16 | channels};
    if (BNNewConverter(file.formatDescription, &plain, &_converter) ||
        (channels > 2 && AudioConverterSetProperty(_converter, 'ocl ', sizeof layout, layout)) ||
        CMAudioFormatDescriptionCreate(NULL, &plain, sizeof layout, layout, 0, NULL, NULL, &_plain)) return nil;
    return self;
}
- (void)dealloc {
    if (_converter) AudioConverterDispose(_converter);
    if (_plain) CFRelease(_plain);
}
static OSStatus feed(AudioConverterRef converter, UInt32 *packets, AudioBufferList *list, AudioStreamPacketDescription **descriptions, void *context) {
    BNSoundReader *reader = (__bridge BNSoundReader *)context;
    *packets = reader->_packet < reader->_coded.packets;
    if (!*packets) return 0;
    list->mBuffers[0].mData = (void *)[reader->_coded packet:reader->_packet++ bytes:&list->mBuffers[0].mDataByteSize];
    reader->_description = (AudioStreamPacketDescription){0, 0, list->mBuffers[0].mDataByteSize};
    *descriptions = &reader->_description;
    return 0;
}
- (UInt32)_decode:(UInt32)frames into:(void *)to {
    const AudioStreamBasicDescription plain = _file.plainFormat;
    AudioBufferList list = {1, {{plain.mChannelsPerFrame, frames * plain.mBytesPerFrame, to}}};
    if (AudioConverterFillComplexBuffer(_converter, feed, (__bridge void *)self, &frames, &list, NULL)) _failed = YES;
    return frames;
}
static void trim(CMSampleBufferRef samples, CFStringRef key, int64_t frames, double rate) {
    if (frames <= 0) return;
    CFDictionaryRef length = CMTimeCopyAsDictionary(CMTimeMake(frames, (int32_t)rate), NULL);
    CMSetAttachment(samples, key, length, 1 /* carried on to copies */);
    CFRelease(length);
}
- (CMSampleBufferRef)newSamples:(int64_t)count {
    if (_failed || _at >= _end || count < 1) return NULL;
    if (count > _end - _at) count = _end - _at;
    CMSampleBufferRef made = NULL;
    if (!_coded) {
        if ((made = [_file newSamplesFrom:_at count:count])) _at += CMSampleBufferGetNumSamples(made);
        return made;
    }
    const AudioStreamBasicDescription plain = _file.plainFormat;
    if (_stored) {
        int64_t packets = (_skip + count + FRAMES - 1) / FRAMES;
        if (!(made = [_file newSamplesFrom:_packet count:packets])) return NULL;
        int64_t frames = packets * FRAMES - _skip, over = _at + frames - _end;
        trim(made, kCMSampleBufferAttachmentKey_TrimDurationAtStart, _skip, plain.mSampleRate);
        trim(made, kCMSampleBufferAttachmentKey_TrimDurationAtEnd, over, plain.mSampleRate);
        _packet += packets;
        _at += frames;
        _skip = 0;
        return made;
    }
    size_t bytes = (size_t)MAX(count, _skip) * plain.mBytesPerFrame;
    void *samples = malloc(bytes);
    CMBlockBufferRef block = NULL;
    if (_skip && [self _decode:(UInt32)_skip into:samples] < _skip) _failed = YES;
    _skip = 0;
    UInt32 frames = _failed ? 0 : [self _decode:(UInt32)count into:samples];
    if (frames < count) _failed = YES;
    bytes = (size_t)frames * plain.mBytesPerFrame;
    if (frames && !CMBlockBufferCreateWithMemoryBlock(NULL, NULL, bytes, NULL, NULL, 0, bytes, kCMBlockBufferAssureMemoryNowFlag, &block)) {
        CMBlockBufferReplaceDataBytes(samples, block, 0, bytes);
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL, block, _plain, frames, CMTimeMake(_at, (int32_t)plain.mSampleRate), NULL, &made);
        CFRelease(block);
        _at += frames;
    }
    free(samples);
    return made;
}
@end
