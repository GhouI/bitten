/* MP3 files: their packets by AudioFile between tags, notes and what is
 * neither, their sound by ExtAudioFile, AVAudioFile and AVFoundation from any
 * place, and files that are damaged or cut off. What the decoder makes of a
 * packet is tests/c/mp3_decoder's. */
#import <AVFoundation/AVFoundation.h>
#include <AudioToolbox/AudioToolbox.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); exit(1); } } while (0)
#include "../c/mp3_samples.h"
#define GET(file, id, value) AudioFileGetProperty(file, id, &(UInt32){sizeof value}, &value)
#define DATA(array) [NSData dataWithBytes:array length:sizeof array]

/* The encoder was given a quarter of a second, and says that 576 frames come
 * before it; a decoder is 529 late. */
enum { RATE = 48000, FRAMES = 12000, LEAD = 576 + 529 };

static NSString *folder;
static NSURL *saved(NSData *file) {
    static int count;
    NSURL *url = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%d.mp3", count++]]];
    CHECK([file writeToURL:url atomically:NO]);
    return url;
}
static NSData *joined(NSArray<NSData *> *parts) {
    NSMutableData *all = [NSMutableData data];
    for (NSData *part in parts) [all appendData:part];
    return all;
}
/* The packets of a stream, as their headers tell them apart. */
static NSArray<NSData *> *packets_of(NSData *stream) {
    AudioFileID file;
    int64_t count = 0;
    NSMutableArray *packets = [NSMutableArray array];
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)saved(stream), kAudioFileReadPermission, 0, &file) && !GET(file, kAudioFilePropertyAudioDataPacketCount, count));
    for (int64_t i = 0; i < count; i++) {
        uint8_t packet[1441];
        AudioStreamPacketDescription is;
        UInt32 bytes = sizeof packet, one = 1;
        CHECK(!AudioFileReadPacketData(file, false, &bytes, &is, i, &one, packet) && one == 1 && is.mStartOffset == 0 && is.mDataByteSize == bytes && packet[0] == 0xff);
        [packets addObject:[NSData dataWithBytes:packet length:bytes]];
    }
    AudioFileClose(file);
    return packets;
}
static NSData *tag(NSUInteger length) { /* with something in it that looks like a packet */
    NSMutableData *made = [NSMutableData dataWithBytes:"ID3\4\0\0" length:6];
    for (int shift = 21; shift >= 0; shift -= 7) [made appendBytes:&(uint8_t){length >> shift & 127} length:1];
    [made increaseLengthBy:length];
    if (length > 20) memcpy((uint8_t *)made.mutableBytes + 15, "\xff\xfb\x90\x64", 4);
    return made;
}
static NSData *old_tag(void) {
    NSMutableData *made = [NSMutableData dataWithLength:128];
    memcpy(made.mutableBytes, "TAGname", 7);
    return made;
}

/* ---- packets ---- */

static void packets_in(NSData *file, NSArray<NSData *> *packets, int64_t starts, AudioFilePacketTableInfo is) {
    AudioFileID opened;
    AudioStreamBasicDescription format;
    AudioFilePacketTableInfo table;
    UInt32 type, largest, layout[8], size;
    int64_t count, bytes, offset, all = 0;
    CHECK(!AudioFileOpenURL((__bridge CFURLRef)saved(file), kAudioFileReadPermission, 0, &opened));
    CHECK(!GET(opened, kAudioFilePropertyFileFormat, type) && type == kAudioFileMP3Type && !GET(opened, kAudioFilePropertyDataFormat, format));
    CHECK(format.mFormatID == kAudioFormatMPEGLayer3 && format.mSampleRate == RATE && format.mFramesPerPacket == 1152 && format.mChannelsPerFrame == 2 && !format.mBytesPerPacket && !format.mFormatFlags);
    CHECK(!GET(opened, kAudioFilePropertyChannelLayout, layout) && layout[0] == (101u << 16 | 2) && !GET(opened, kAudioFilePropertyMaximumPacketSize, largest));
    CHECK(!GET(opened, kAudioFilePropertyAudioDataPacketCount, count) && count == (int64_t)packets.count && !GET(opened, kAudioFilePropertyAudioDataByteCount, bytes));
    CHECK(!GET(opened, kAudioFilePropertyDataOffset, offset) && offset == starts);
    CHECK(!GET(opened, kAudioFilePropertyPacketTableInfo, table) && !memcmp(&table, &is, sizeof table));
    CHECK(AudioFileGetPropertyInfo(opened, kAudioFilePropertyMagicCookieData, &size, NULL) == kAudioFileUnsupportedPropertyError);
    for (NSUInteger i = 0; i < packets.count; i++) {
        uint8_t packet[1441];
        AudioPacketRollDistanceTranslation roll = {(int64_t)i, -1};
        UInt32 read = sizeof packet, one = 1;
        CHECK(!AudioFileReadPacketData(opened, false, &read, (AudioStreamPacketDescription[1]){0}, (int64_t)i, &one, packet) && [packets[i] isEqualToData:[NSData dataWithBytes:packet length:read]] && read <= largest);
        CHECK(!GET(opened, kAudioFilePropertyPacketToRollDistance, roll) && (i ? roll.mRollDistance >= 1 : !roll.mRollDistance) && roll.mRollDistance <= (int64_t)i);
        all += read;
    }
    CHECK(all == bytes);
    AudioFileClose(opened);
}
static OSStatus refused(NSData *file) {
    AudioFileID opened = NULL;
    const OSStatus status = AudioFileOpenURL((__bridge CFURLRef)saved(file), kAudioFileReadPermission, 0, &opened);
    CHECK(!opened == !!status);
    if (opened) AudioFileClose(opened);
    return status;
}

/* ---- sound ---- */

/* All of a file's sound, after a look at it from many places in no order. */
static NSData *sound(NSData *file) {
    ExtAudioFileRef opened;
    AudioStreamBasicDescription format, floats;
    int64_t frames = 0, at;
    UInt32 size = sizeof format;
    CHECK(!ExtAudioFileOpenURL((__bridge CFURLRef)saved(file), &opened) && !ExtAudioFileGetProperty(opened, kExtAudioFileProperty_FileDataFormat, &size, &format));
    size = sizeof frames;
    CHECK(!ExtAudioFileGetProperty(opened, kExtAudioFileProperty_FileLengthFrames, &size, &frames));
    const UInt32 each = format.mChannelsPerFrame * 4;
    floats = (AudioStreamBasicDescription){format.mSampleRate, kAudioFormatLinearPCM, kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, each, 1, each, format.mChannelsPerFrame, 32, 0};
    CHECK(!ExtAudioFileSetProperty(opened, kExtAudioFileProperty_ClientDataFormat, sizeof floats, &floats));
    NSMutableData *all = [NSMutableData dataWithLength:(NSUInteger)(frames + 1) * each], *some = [NSMutableData dataWithLength:3000 * each];
    for (at = 0;;) {
        UInt32 n = (UInt32)MIN(977, frames + 1 - at);
        AudioBufferList list = {1, {{format.mChannelsPerFrame, n * each, (uint8_t *)all.mutableBytes + at * each}}};
        CHECK(!ExtAudioFileRead(opened, &n, &list));
        if (!n) break;
        at += n;
    }
    CHECK(at == frames);
    for (int64_t i = 1; i < 40; i++) {
        const int64_t from = i * 7919 % frames;
        UInt32 n = 3000;
        AudioBufferList list = {1, {{format.mChannelsPerFrame, n * each, some.mutableBytes}}};
        CHECK(!ExtAudioFileSeek(opened, from) && !ExtAudioFileRead(opened, &n, &list) && n == MIN(3000, frames - from) && !ExtAudioFileTell(opened, &at) && at == from + n);
        CHECK(!memcmp(some.bytes, (const uint8_t *)all.bytes + from * each, (size_t)n * each));
    }
    ExtAudioFileDispose(opened);
    all.length = (NSUInteger)frames * each;
    return all;
}
/* Whether it is what other decoders make of the stream, from a frame on. */
static BOOL matches(NSData *found, const short *samples, NSUInteger count, UInt32 channels, NSUInteger lead) {
    const float *is = found.bytes;
    NSUInteger compared = 0;
    for (NSUInteger i = 0; i < count; i++) {
        const NSUInteger at = i * STEP;
        if (at < lead * channels || at - lead * channels >= found.length / 4) continue;
        if (fabsf(is[at - lead * channels] * 32768 - samples[i]) > 0.6f) return NO;
        compared++;
    }
    return compared >= found.length / 4 / STEP;
}
static NSData *part(NSData *all, int64_t frame, int64_t frames) { return [all subdataWithRange:NSMakeRange((NSUInteger)frame * 8, (NSUInteger)frames * 8)]; }

static void by_objects(NSData *file, NSData *whole) {
    NSURL *url = saved(file);
    AVAudioFile *opened = [[AVAudioFile alloc] initForReading:url commonFormat:AVAudioPCMFormatFloat32 interleaved:YES error:NULL];
    AVAudioPCMBuffer *buffer = [[AVAudioPCMBuffer alloc] initWithPCMFormat:opened.processingFormat frameCapacity:5000];
    CHECK(opened.length == FRAMES && opened.fileFormat.streamDescription->mFormatID == kAudioFormatMPEGLayer3 && opened.processingFormat.channelCount == 2);
    opened.framePosition = 6789;
    CHECK([opened readIntoBuffer:buffer error:NULL] && buffer.frameLength == 5000 && !memcmp(buffer.floatChannelData[0], part(whole, 6789, 5000).bytes, 40000));

    AVAudioPlayer *player = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:NULL];
    CHECK(player && player.duration == 0.25 && [player.settings[AVFormatIDKey] isEqual:@(kAudioFormatMPEGLayer3)]);
    CHECK([[AVAudioPlayer alloc] initWithData:file error:NULL].duration == 0.25);

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
    AVAssetTrack *track = asset.tracks.firstObject;
    CHECK(asset.playable && asset.readable && CMTimeCompare(asset.duration, CMTimeMake(1, 4)) == 0 && track.decodable && track.naturalTimeScale == RATE);
    CHECK([AVURLAsset.audiovisualTypes containsObject:AVFileTypeMPEGLayer3] && [AVURLAsset isPlayableExtendedMIMEType:@"audio/mpeg"] && [AVURLAsset isPlayableExtendedMIMEType:@"audio/mpeg; codecs=\"mp3\""]);
    CHECK(![AVURLAsset isPlayableExtendedMIMEType:@"audio/mpeg; codecs=\"mp2\""]);
    for (int64_t from = 0; from < FRAMES; from += 2711) {
        const int64_t frames = MIN(4000, FRAMES - from);
        for (int plain = 0; plain < 2; plain++) {
            AVAssetReader *reader = [[AVAssetReader alloc] initWithAsset:asset error:NULL];
            NSDictionary *floats = @{AVFormatIDKey : @(kAudioFormatLinearPCM), AVLinearPCMBitDepthKey : @32, AVLinearPCMIsFloatKey : @YES};
            AVAssetReaderTrackOutput *output = [[AVAssetReaderTrackOutput alloc] initWithTrack:track outputSettings:plain ? floats : nil];
            [reader addOutput:output];
            reader.timeRange = (CMTimeRange){CMTimeMake(from, RATE), CMTimeMake(frames, RATE)};
            CHECK([reader startReading]);
            NSMutableData *all = [NSMutableData data];
            for (CMSampleBufferRef samples; (samples = [output copyNextSampleBuffer]); CFRelease(samples)) {
                CMBlockBufferRef block = CMSampleBufferGetDataBuffer(samples);
                const NSUInteger had = all.length, more = CMBlockBufferGetDataLength(block);
                [all increaseLengthBy:more];
                CHECK(!CMBlockBufferCopyDataBytes(block, 0, more, (uint8_t *)all.mutableBytes + had));
            }
            CHECK(reader.status == AVAssetReaderStatusCompleted);
            if (plain) CHECK([all isEqualToData:part(whole, from, frames)]);
            else { /* packets, from as far back as a decoder needs; so it is this file's end or part of its middle */
                const NSRange in = [file rangeOfData:all options:0 range:NSMakeRange(0, file.length)];
                CHECK(all.length && in.location != NSNotFound && sound(all).length >= (NSUInteger)frames * 8);
            }
        }
    }
}

/* ---- damage ---- */

static void damaged(NSArray<NSData *> *packets, NSData *whole) {
    const AudioFilePacketTableInfo all = {(int64_t)packets.count * 1152, 0, 0};
    NSData *stream = joined(packets);
    /* what is not a packet, between them, before them and after them */
    NSMutableData *junk = [NSMutableData dataWithLength:5000];
    for (NSUInteger i = 0; i < junk.length; i++) ((uint8_t *)junk.mutableBytes)[i] = (uint8_t)(i * i >> 3 ^ i);
    memcpy((uint8_t *)junk.mutableBytes + 2000, "\xff\xfb\x90\x64", 4); /* one that is alone */
    const NSUInteger middle = 6;
    NSArray *front = [packets subarrayWithRange:NSMakeRange(0, middle)], *back = [packets subarrayWithRange:NSMakeRange(middle, packets.count - middle)];
    packets_in(joined(@[ joined(front), junk, joined(back) ]), packets, 0, all);
    packets_in(joined(@[ joined(front), tag(3000), joined(back) ]), packets, 0, all);
    packets_in(joined(@[ [junk subdataWithRange:NSMakeRange(0, 200)], stream, junk ]), packets, 200, all);
    packets_in(joined(@[ tag(500), [NSMutableData dataWithLength:4000], stream ]), packets, 4510, all);
    CHECK(refused(joined(@[ junk, stream ])) == 'typ?'); /* it could be anything */

    /* a file that is cut off, at the end and at the start; the last packet is lost, or what is left of the first */
    NSArray *fewer = [packets subarrayWithRange:NSMakeRange(0, packets.count - 1)], *later = [packets subarrayWithRange:NSMakeRange(1, packets.count - 1)];
    const AudioFilePacketTableInfo less = {(int64_t)fewer.count * 1152, 0, 0};
    packets_in([stream subdataWithRange:NSMakeRange(0, stream.length - 1)], fewer, 0, less);
    packets_in([stream subdataWithRange:NSMakeRange(10, stream.length - 10)], later, (int64_t)packets[0].length - 10, less);

    /* A header that is damaged is a packet less; the others sound as before. */
    NSMutableData *broken = [stream mutableCopy];
    ((uint8_t *)broken.mutableBytes)[joined(front).length] = 0;
    NSMutableArray *rest = [packets mutableCopy];
    [rest removeObjectAtIndex:middle];
    packets_in(broken, rest, 0, less);
    NSData *left = sound(broken);
    CHECK([part(left, 0, middle * 1152) isEqualToData:part(whole, 0, middle * 1152)]);
    const int64_t good = (int64_t)(packets.count - 1) * 1152 - 1152;
    CHECK([part(left, good, 1152) isEqualToData:part(whole, good + 1152, 1152)]);

    /* Sound that is damaged is no error, and the file goes on after it. */
    broken = [stream mutableCopy];
    memset((uint8_t *)broken.mutableBytes + joined(front).length + 4, 0xff, packets[middle].length - 4);
    left = sound(broken);
    CHECK(left.length == whole.length && [part(left, 0, middle * 1152) isEqualToData:part(whole, 0, middle * 1152)]);
    CHECK([part(left, all.mNumberValidFrames - 1152, 1152) isEqualToData:part(whole, all.mNumberValidFrames - 1152, 1152)]);

    /* The start of files like these, and of no file */
    for (NSUInteger bytes = 0; bytes < packets[0].length; bytes += 29) CHECK(refused([stream subdataWithRange:NSMakeRange(0, bytes)]) == 'typ?');
    CHECK(refused(tag(40)) == 'typ?' && refused(junk) == 'typ?' && refused(DATA("ID3\4\0\0\x7f\x7f\x7f\x7f and then nothing")) == 'typ?');
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSData *noted = DATA(noted_stream), *stream = [noted subdataWithRange:NSMakeRange(NOTE, noted.length - NOTE)];
        const BOOL write = argc == 3 && !strcmp(argv[1], "write"); /* for heard.py */
        folder = write ? @(argv[2]) : [NSTemporaryDirectory() stringByAppendingPathComponent:[@"bitten-mp3-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        CHECK([NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSArray<NSData *> *packets = packets_of(stream);
        const int64_t all = (int64_t)packets.count * 1152;
        const AudioFilePacketTableInfo table = {FRAMES, LEAD, (int32_t)(all - FRAMES - LEAD)}, whole = {all, 0, 0};
        NSData *trimmed = sound(noted), *plain = sound(stream);
        CHECK(trimmed.length == FRAMES * 8 && [trimmed isEqualToData:part(plain, LEAD, FRAMES)]);
        if (write) {
            CHECK([noted writeToFile:[folder stringByAppendingPathComponent:@"tone.mp3"] atomically:NO] && [trimmed writeToFile:[folder stringByAppendingPathComponent:@"tone.floats"] atomically:NO]);
            return 0;
        }
        CHECK(matches(plain, noted_samples, sizeof noted_samples / 2, 2, 0) && matches(trimmed, noted_samples, sizeof noted_samples / 2, 2, LEAD));
        CHECK(matches(sound(DATA(half_stream)), half_samples, sizeof half_samples / 2, 1, 0));

        /* with tags and the encoder's note, or without */
        NSMutableSet *sizes = [NSMutableSet set];
        for (NSData *packet in packets) [sizes addObject:@(packet.length)];
        CHECK(sizes.count > 2); /* its rate varies */
        packets_in(noted, packets, NOTE, table);
        packets_in(stream, packets, 0, whole);
        packets_in(joined(@[ tag(1000), tag(0), noted, old_tag() ]), packets, 1020 + NOTE, table);
        packets_in(joined(@[ stream, DATA("APETAGEX and more"), old_tag() ]), packets, 0, whole);
        CHECK([sound(joined(@[ tag(70000), noted, old_tag() ])) isEqualToData:trimmed]);
        /* A file that is cut off has nothing of the silence after the sound. */
        packets_in([noted subdataWithRange:NSMakeRange(0, noted.length - packets.lastObject.length)], [packets subarrayWithRange:NSMakeRange(0, packets.count - 1)], NOTE,
                   (AudioFilePacketTableInfo){MIN(FRAMES, all - 1152 - LEAD), LEAD, (int32_t)(all - 1152 - LEAD - MIN(FRAMES, all - 1152 - LEAD))});
        by_objects(noted, trimmed);
        damaged(packets, plain);
        [NSFileManager.defaultManager removeItemAtPath:folder error:NULL];
    }
    puts("mp3 files ok");
    return 0;
}
