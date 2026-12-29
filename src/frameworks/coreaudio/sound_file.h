/* What is in a file of sound, for AudioFile (audio_file.c): linear PCM in a
 * WAVE, AIFF, AIFF-C or CAF file, or AAC-LC in an MPEG-4 or QuickTime file or
 * an ADTS stream. */
#ifndef BITTEN_SOUND_FILE_H
#define BITTEN_SOUND_FILE_H
#include "coreaudio.h"

/* Bytes from `at` on, as many as there are of those asked for. */
struct sound_source {
    int32_t (*read)(void *context, int64_t at, uint32_t bytes, void *to, uint32_t *got);
    void *context;
    int64_t size;
};
int32_t sound_read(const struct sound_source *in, int64_t at, uint32_t bytes, void *to, uint32_t *got);

enum {
    SoundTypeUnknown = FOURCC('t', 'y', 'p', '?'),   /* no kind of file that is known here */
    SoundFormatUnknown = FOURCC('f', 'm', 't', '?'), /* one that is, with what cannot be decoded */
    SoundDamaged = FOURCC('d', 't', 'a', '?'),

    SoundWAVE = FOURCC('W', 'A', 'V', 'E'), SoundM4A = FOURCC('m', '4', 'a', 'f'), SoundM4B = FOURCC('m', '4', 'b', 'f'),
    SoundMPEG4 = FOURCC('m', 'p', '4', 'f'), SoundADTS = FOURCC('a', 'd', 't', 's'),
    SoundAIFF = FOURCC('A', 'I', 'F', 'F'), SoundAIFC = FOURCC('A', 'I', 'F', 'C'), SoundCAF = FOURCC('c', 'a', 'f', 'f'),
};
struct sound_place { int64_t offset; uint32_t bytes; };
struct sound_file {
    uint32_t type;
    AudioStreamBasicDescription format;
    int64_t packets, bytes;      /* a packet of PCM is a frame */
    int64_t start;               /* of the first packet in the file */
    struct sound_place *places;  /* of each packet; NULL when they follow each other, all of one size */
    uint32_t largest;            /* packet */
    int64_t lead, frames;        /* frames before the first that is heard, and those that are */
    uint32_t layout[8];          /* an AudioChannelLayout, all 0 when the file does not say */
    uint8_t *cookie;
    uint32_t cookie_size;
    uint32_t tracks;             /* of sound; the first is the one that is read */
    bool pictures;               /* there is a track of them besides */
};
/* 0, or an error with nothing left to free. */
int32_t sound_file_open(const struct sound_source *in, struct sound_file *out);
void sound_file_free(struct sound_file *f);
#endif
