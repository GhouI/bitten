/* A signal of our own, encoded as AAC-LC by AudioConverter, and the files made
 * of it: MPEG-4, as different programs write it, and ADTS streams. */
#import <Foundation/Foundation.h>
#include <CoreAudio/CoreAudioTypes.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

typedef struct OpaqueAudioConverter *AudioConverterRef;
typedef OSStatus (*Input)(AudioConverterRef, UInt32 *, AudioBufferList *, AudioStreamPacketDescription **, void *);
extern OSStatus AudioConverterNew(const AudioStreamBasicDescription *, const AudioStreamBasicDescription *, AudioConverterRef *), AudioConverterDispose(AudioConverterRef);
extern OSStatus AudioConverterFillComplexBuffer(AudioConverterRef, Input, void *, UInt32 *, AudioBufferList *, AudioStreamPacketDescription *);
extern OSStatus AudioConverterGetProperty(AudioConverterRef, UInt32, UInt32 *, void *), AudioConverterSetProperty(AudioConverterRef, UInt32, UInt32, const void *);

/* Half a second of a tone on each side, whose pitch and loudness say when it is. */
enum { RATE = 48000, FRAMES = 24000, PRIMING = 1024 };
static float wave(int64_t frame, int side) {
    double t = (double)frame / RATE;
    return (float)((0.1 + 0.4 * t) * sin(2 * M_PI * (side ? 500 + 400 * t : 300 + 900 * t) * t));
}
static OSStatus supply(AudioConverterRef converter, UInt32 *packets, AudioBufferList *list, AudioStreamPacketDescription **descriptions, void *context) {
    static float some[2048];
    int64_t *at = context;
    UInt32 n = 0;
    for (; n < *packets && n < 1024 && *at < FRAMES; n++, ++*at) for (int side = 0; side < 2; side++) some[2 * n + (UInt32)side] = wave(*at, side);
    list->mBuffers[0] = (AudioBuffer){2, n * 8, some};
    *packets = n;
    return 0;
}
static NSArray<NSData *> *encoded(NSData **cookie) {
    const AudioStreamBasicDescription from = {RATE, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, 8, 1, 8, 2, 32, 0};
    const AudioStreamBasicDescription to = {.mFormatID = kAudioFormatMPEG4AAC, .mChannelsPerFrame = 2};
    AudioConverterRef converter;
    UInt32 rate = 192000, size = 64;
    uint8_t bytes[1536];
    CHECK(!AudioConverterNew(&from, &to, &converter) && !AudioConverterSetProperty(converter, 'brat', 4, &rate));
    CHECK(!AudioConverterGetProperty(converter, 'cmgc', &size, bytes));
    *cookie = [NSData dataWithBytes:bytes length:size];
    NSMutableArray *packets = [NSMutableArray array];
    for (int64_t at = 0;;) {
        AudioBufferList list = {1, {{2, sizeof bytes, bytes}}};
        AudioStreamPacketDescription described;
        UInt32 one = 1;
        CHECK(!AudioConverterFillComplexBuffer(converter, supply, &at, &one, &list, &described));
        if (!one) break;
        [packets addObject:[NSData dataWithBytes:bytes length:described.mDataByteSize]];
    }
    AudioConverterDispose(converter);
    return packets;
}

/* ---- files ---- */

static NSData *number(uint32_t v) {
    v = __builtin_bswap32(v);
    return [NSData dataWithBytes:&v length:4];
}
static NSData *box(const char *type, NSArray<NSData *> *parts) {
    NSMutableData *all = [NSMutableData data];
    for (NSData *part in parts) [all appendData:part];
    NSMutableData *made = [number((uint32_t)all.length + 8) mutableCopy];
    [made appendBytes:type length:4];
    [made appendData:all];
    return made;
}
static NSData *numbers(int count, ...) {
    NSMutableData *all = [NSMutableData data];
    va_list list;
    va_start(list, count);
    while (count--) [all appendData:number(va_arg(list, uint32_t))];
    va_end(list);
    return all;
}
struct kind { const char *handler, *entry; uint32_t edits, start; const char *note; uint32_t late; /* milliseconds of nothing first */ uint32_t gap, step; /* frames between packets 7 and 8, and between 15 and 16 */ };
static NSData *movie(NSArray<NSData *> *packets, NSData *cookie, struct kind kind) {
    NSMutableData *sound = [NSMutableData data], *sizes = [numbers(3, 0, 0, (uint32_t)packets.count) mutableCopy];
    for (NSData *packet in packets) {
        [sound appendData:packet];
        [sizes appendData:number((uint32_t)packet.length)];
    }
    NSData *head = box("ftyp", @[ [@"M4A " dataUsingEncoding:NSASCIIStringEncoding], numbers(1, 0) ]);
    /* seven packets in a chunk, but for the last */
    uint32_t full = (uint32_t)packets.count / 7, left = (uint32_t)packets.count % 7, offset = (uint32_t)head.length + 8;
    NSMutableData *chunks = [numbers(2, 0, full + (left > 0)) mutableCopy];
    for (uint32_t i = 0; i < packets.count; offset += (uint32_t)packets[i++].length) if (i % 7 == 0) [chunks appendData:number(offset)];
    NSMutableData *entry = [NSMutableData dataWithLength:28];
    ((uint8_t *)entry.mutableBytes)[7] = 1;
    ((uint8_t *)entry.mutableBytes)[17] = 2;
    ((uint8_t *)entry.mutableBytes)[19] = 16;
    NSData *table = box("stbl", @[
        box("stsd", @[ numbers(2, 0, 1), box(kind.entry, @[ entry, box("esds", @[ number(0), cookie ]) ]) ]),
        kind.gap ? box("stts", @[ numbers(12, 0, 5, 7, 1024, 1, 1024 + kind.gap, 7, 1024, 1, 1024 + kind.step, (uint32_t)packets.count - 16, 1024) ])
                 : box("stts", @[ numbers(4, 0, 1, (uint32_t)packets.count, 1024) ]),
        left ? box("stsc", @[ numbers(8, 0, 2, 1, 7, 1, full + 1, left, 1) ]) : box("stsc", @[ numbers(5, 0, 1, 1, 7, 1) ]),
        box("stsz", @[ sizes ]), box("stco", @[ chunks ]),
    ]);
    NSMutableData *handler = [numbers(2, 0, 0) mutableCopy];
    [handler appendBytes:kind.handler length:4];
    [handler appendData:numbers(3, 0, 0, 0)];
    /* the movie's clock ticks in milliseconds */
    const uint32_t lasts = (FRAMES + kind.gap + kind.step) * (1000 / 8) / (RATE / 8);
    NSMutableData *edits = [numbers(2, 0, kind.edits + (kind.late > 0)) mutableCopy];
    if (kind.late) [edits appendData:numbers(3, kind.late, 0xffffffff, 0x10000)];
    for (uint32_t i = 0; i < kind.edits; i++) [edits appendData:numbers(3, lasts, kind.start, 0x10000)];
    NSData *track = box("trak", @[ box("edts", @[ box("elst", @[ edits ]) ]),
                                   box("mdia", @[ box("mdhd", @[ numbers(6, 0, 0, 0, RATE, (uint32_t)packets.count * 1024, 0) ]), box("hdlr", @[ handler ]), box("minf", @[ table ]) ]) ]);
    NSMutableData *file = [head mutableCopy];
    [file appendData:box("mdat", @[ sound ])];
    NSMutableData *name = [number(0) mutableCopy], *note = [numbers(2, 1, 0) mutableCopy];
    [name appendBytes:"iTunSMPB" length:8];
    if (kind.note) [note appendBytes:kind.note length:strlen(kind.note)];
    NSData *tags = box("udta", @[ box("meta", @[ number(0), box("ilst", @[ box("----", @[ box("mean", @[ number(0) ]), box("name", @[ name ]), box("data", @[ note ]) ]) ]) ]) ]);
    [file appendData:box("moov", @[ box("mvhd", @[ numbers(5, 0, 0, 0, 1000, kind.late + lasts) ]), track, tags ])];
    return file;
}
__attribute__((unused)) static NSData *stream(NSArray<NSData *> *packets) {
    NSMutableData *file = [NSMutableData dataWithBytes:"ID3\4\0\0\0\0\0\5tags." length:15];
    for (NSData *packet in packets) {
        size_t n = packet.length + 7;
        const uint8_t head[7] = {0xff, 0xf1, 1 << 6 | 3 << 2, (uint8_t)(2 << 6 | n >> 11), (uint8_t)(n >> 3), (uint8_t)(n << 5 | 0x1f), 0xfc};
        [file appendBytes:head length:7];
        [file appendData:packet];
    }
    return file;
}

/* How well samples match the wave from a frame on, in decibels. */
static inline double match(const float *samples, int64_t frames, int64_t first) {
    double signal = 0, noise = 0;
    for (int64_t i = 0; i < 2 * frames; i++) {
        double s = wave(first + i / 2, i & 1), e = samples[i] - s;
        signal += s * s;
        noise += e * e;
    }
    return 10 * log10(signal / noise);
}
