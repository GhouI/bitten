/* Shared by the files of CoreAudio and AudioToolbox: pulse.c, hal.c,
 * audio_format.c, audio_unit.c, audio_queue.c and system_sound.c. */
#ifndef BITTEN_COREAUDIO_H
#define BITTEN_COREAUDIO_H
#include <stdbool.h>

#include "../corefoundation/cf.h"

enum {
    PA_SAMPLE_S16LE     = 3,
    PA_SAMPLE_FLOAT32LE = 5,
    PA_SAMPLE_S32LE     = 7,
    PA_STREAM_PLAYBACK  = 1,
    PA_STREAM_RECORD    = 2,
};

typedef struct {
    int format;
    uint32_t rate;
    uint8_t channels;
} pa_sample_spec;

#define FOURCC(a, b, c, d) (((uint32_t)(a) << 24) | ((uint32_t)(b) << 16) | ((uint32_t)(c) << 8) | (uint32_t)(d))

enum {
    kAudioFormatLinearPCM       = FOURCC('l', 'p', 'c', 'm'),
    kAudioFormatFlagIsFloat     = 1u << 0,
    kAudioFormatFlagIsBigEndian = 1u << 1,
    kAudioFormatFlagIsSignedInt = 1u << 2,
    kAudioFormatFlagIsPacked    = 1u << 3,
    kAudioFormatFlagIsAlignedHigh = 1u << 4,
    kAudioFormatFlagIsNonInterleaved = 1u << 5,

    kAudioUnitProperty_StreamFormat      = 8,
    kAudioUnitProperty_SampleRate        = 2,
    kAudioUnitProperty_SetRenderCallback = 23,

    kAudioObjectSystemObject = 1,
    kBittenOutputDeviceID    = 2,
    kBittenInputDeviceID     = 4,
};

typedef struct {
    double mSampleRate;
    uint32_t mFormatID;
    uint32_t mFormatFlags;
    uint32_t mBytesPerPacket;
    uint32_t mFramesPerPacket;
    uint32_t mBytesPerFrame;
    uint32_t mChannelsPerFrame;
    uint32_t mBitsPerChannel;
    uint32_t mReserved;
} AudioStreamBasicDescription;

typedef struct {
    uint32_t mNumberChannels;
    uint32_t mDataByteSize;
    void *mData;
} AudioBuffer;

typedef struct {
    uint32_t mNumberBuffers;
    AudioBuffer mBuffers[1];
} AudioBufferList;

typedef struct {
    double mSampleTime;
    uint64_t mHostTime;
    double mRateScalar;
    uint64_t mWordClockTime;
    uint32_t mSMPTETime[6];
    uint32_t mFlags;
    uint32_t mReserved;
} AudioTimeStamp;

typedef int32_t (*AURenderCallback)(void *inRefCon, uint32_t *ioActionFlags,
                                    const AudioTimeStamp *inTimeStamp, uint32_t inBusNumber,
                                    uint32_t inNumberFrames, AudioBufferList *ioData);

typedef struct {
    AURenderCallback inputProc;
    void *inputProcRefCon;
} AURenderCallbackStruct;

typedef struct {
    uint32_t componentType;
    uint32_t componentSubType;
    uint32_t componentManufacturer;
    uint32_t componentFlags;
    uint32_t componentFlagsMask;
} AudioComponentDescription;

#define OUTPUT_UID "BittenDefaultOutput"

/* An AudioChannelLayout that describes its channels: left and right. */
struct stereo_layout {
    uint32_t tag, bitmap, count;
    struct { uint32_t label, flags; float coordinates[3]; } channels[2];
};

typedef void (*au_listener)(void *context, void *unit, uint32_t property, uint32_t scope, uint32_t element);
struct bitten_audio_unit {
    const struct component *component;
    AudioStreamBasicDescription format;
    AURenderCallbackStruct render_cb;
    AudioStreamBasicDescription input_format; /* element 1: what is recorded */
    AURenderCallbackStruct input_cb;
    uint8_t *recorded; /* interleaved, for AudioUnitRender during input_cb */
    uint32_t recorded_frames;
    uint32_t device;
    uint32_t max_frames;
    uint32_t input_enabled;
    uint32_t output_disabled;
    struct { uint32_t id, scope, element; float value; } params[16];
    uint32_t param_count;
    struct { uint32_t property; au_listener call; void *context; } listeners[8];
    uint32_t listener_count;
    bool initialized;
    _Atomic bool running;
    pthread_t thread;
    bool thread_started;
    struct bitten_audio_unit *next;
};

/* pulse.c */
pa_sample_spec ca_asbd_to_pa(const AudioStreamBasicDescription *asbd);
size_t ca_pa_bytes_per_sample(int fmt);
bool ca_have_input(void);
/* Playing, in blocks of `most` bytes at the most; NULL without a sound server. */
struct player;
struct player *ca_player(const char *stream_name, const pa_sample_spec *ss, size_t most);
/* 1 when the block was written, 0 if it is not after so long, -1 if there is no server any more.
 * After 0 it is to be called for the same block again. */
int ca_play(struct player *p, const void *block, size_t size, int milliseconds);
bool ca_play_out(struct player *p, int milliseconds); /* whether all was played, or cannot be, after so long; no more blocks come */
void ca_play_end(struct player *p);                   /* does not wait for anything */
enum { PLAY_OUT = 500 }; /* milliseconds for what was written when it is stopped: 90 here, and what the speaker takes */
/* Recording, a block of frames at a time. */
struct recorder;
struct recorder *ca_record(const char *stream_name, const pa_sample_spec *ss, uint32_t frames);
/* 1 with the next block, 0 if there is none after so long, -1 if there will be no more. */
int ca_record_read(struct recorder *r, void *block, int milliseconds);
void ca_record_end(struct recorder *r); /* does not wait for anything */

/* hal.c */
extern uint32_t ca_hal_mute;
extern const struct stereo_layout ca_stereo_layout;
AudioStreamBasicDescription ca_hal_format(void);

/* audio_format.c: the labels of a channel layout's channels, in order, and
 * how many; -1 if it is not known or has more than `room`. */
int ca_layout_labels(const void *layout, uint32_t size, uint32_t *labels, int room);
/* The tag, and the bitmap if that is the tag, of a layout with these labels;
 * false if there is none. */
bool ca_name_layout(const uint32_t *labels, int count, uint32_t layout[2]);
/* The bitmap alone; false if it cannot say what the labels do, in their order. */
bool ca_layout_bitmap(const uint32_t *labels, int count, uint32_t *bitmap);
void ca_stereo_gains(const void *layout, uint32_t size, uint32_t channels, float (*gains)[2]);
uint32_t ca_aac_layout(uint32_t channels); /* the tag of AAC's own order */

/* ducking.c */
float ca_duck_level(void);

/* audio_unit.c */
void ca_scale(void *samples, size_t count, int format, float volume);
void *d_AudioComponentFindNext(void *after, const AudioComponentDescription *desc);
int32_t d_AudioComponentInstanceNew(void *comp, void **outInst);
int32_t d_AudioComponentInstanceDispose(void *inst);
int32_t d_AudioOutputUnitStart(void *inst);
int32_t d_AudioOutputUnitStop(void *inst);

#endif
