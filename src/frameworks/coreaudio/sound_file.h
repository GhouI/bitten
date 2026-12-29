/* What is in a file of sound, for AudioFile (audio_file.c): linear PCM in a
 * WAVE, AIFF, AIFF-C or CAF file, AAC-LC in an MPEG-4 or QuickTime file or
 * an ADTS stream, or MPEG audio Layer III. Those of PCM are written too (sound_write.c), and MPEG-4
 * files (sound_movie.c). */
#ifndef BITTEN_SOUND_FILE_H
#define BITTEN_SOUND_FILE_H
#include "coreaudio.h"

/* Bytes from `at` on, as many as there are of those asked for. */
struct sound_source {
    int32_t (*read)(void *context, int64_t at, uint32_t bytes, void *to, uint32_t *got);
    void *context;
    int64_t size;
    int32_t (*write)(void *context, int64_t at, uint32_t bytes, const void *from, uint32_t *done); /* NULL for what is only read */
};
int32_t sound_read(const struct sound_source *in, int64_t at, uint32_t bytes, void *to, uint32_t *got);

enum {
    SoundTypeUnknown = FOURCC('t', 'y', 'p', '?'),   /* no kind of file that is known here */
    SoundFormatUnknown = FOURCC('f', 'm', 't', '?'), /* one that is, with what cannot be decoded */
    SoundDamaged = FOURCC('d', 't', 'a', '?'),
    SoundUnspecified = FOURCC('w', 'h', 't', '?'),

    SoundWAVE = FOURCC('W', 'A', 'V', 'E'), SoundM4A = FOURCC('m', '4', 'a', 'f'), SoundM4B = FOURCC('m', '4', 'b', 'f'),
    SoundMPEG4 = FOURCC('m', 'p', '4', 'f'), SoundADTS = FOURCC('a', 'd', 't', 's'),
    SoundAIFF = FOURCC('A', 'I', 'F', 'F'), SoundAIFC = FOURCC('A', 'I', 'F', 'C'), SoundCAF = FOURCC('c', 'a', 'f', 'f'),
    SoundMP3 = FOURCC('M', 'P', 'G', '3'),
};
struct sound_place { int64_t offset; uint32_t bytes; };
/* Packets come one right after another. Where the times of a file say that they
 * do not, those from `packet` on start at frame `at`, counted from the start of
 * the first packet. */
struct sound_break { int64_t packet, at; };
struct sound_file {
    uint32_t type;
    AudioStreamBasicDescription format;
    int64_t packets, bytes;      /* a packet of PCM is a frame */
    int64_t start;               /* of the first packet in the file */
    struct sound_place *places;  /* of each packet; NULL when they follow each other, all of one size */
    uint32_t largest;            /* packet */
    int64_t lead, frames;        /* frames before the first that is heard, and those that are */
    int64_t delay;               /* frames of silence that the file has before them, without packets */
    struct sound_break *breaks;  /* in order; `lead` and `frames` count what is decoded, without what is between packets */
    int64_t broken;              /* how many of them */
    uint32_t reach, described;   /* of packets that go on from those before: from how many bytes, without so many that only describe each; 0 if they do not */
    uint32_t layout[8];          /* an AudioChannelLayout, all 0 when the file does not say */
    uint8_t *cookie;
    uint32_t cookie_size;
    uint32_t tracks;             /* of sound; the first is the one that is read */
    bool pictures;               /* there is a track of them besides */
    int64_t size_at, count_at;   /* where the file says how long the samples are, and how many frames; 0 if it does not */
    bool last;                   /* nothing comes after the samples, so there can be more */
};
/* 0, or an error with nothing left to free. */
int32_t sound_file_open(const struct sound_source *in, struct sound_file *out);
void sound_file_free(struct sound_file *f);
/* How many packets before one have to be decoded for it to come out right. */
int64_t sound_roll(const struct sound_file *f, int64_t packet);
/* Of packets of AAC: when a decoded frame is heard, counted from the start of
 * the first packet, and the first frame that is heard at a time or after it. */
int64_t sound_time(const struct sound_file *f, int64_t frame);
int64_t sound_frame(const struct sound_file *f, int64_t time);
/* One more break, after the others; false without the memory. */
bool sound_break_at(struct sound_file *f, int64_t packet, int64_t at);

/* sound_write.c: what comes before the samples, of which there are none yet.
 * With `page` they start at SOUND_PAGE. */
enum { SOUND_PAGE = 4096 };
struct sound_header { uint8_t bytes[SOUND_PAGE]; uint32_t size; };
bool sound_can_store(uint32_t type, const AudioStreamBasicDescription *f);
int32_t sound_header_make(struct sound_header *h, uint32_t type, const AudioStreamBasicDescription *f, const void *layout, uint32_t layout_size, bool page);
int32_t sound_write(const struct sound_source *to, int64_t at, uint32_t bytes, const void *from, uint32_t *done);
/* Whether the file's sizes can say that there are so many bytes of samples;
 * and says how many there are, when they are the last in the file. */
bool sound_has_room(const struct sound_file *f, int64_t bytes);
int32_t sound_write_sizes(const struct sound_source *to, const struct sound_file *f);

/* sound_movie.c: MPEG-4 files, whose samples are packets of AAC. The tables go
 * after them, and are allocated; NULL without the memory. */
bool sound_is_movie(uint32_t type);
void sound_movie_header(struct sound_header *h, uint32_t type, bool page);
uint8_t *sound_movie_tables(const struct sound_file *f, uint32_t *size);
int32_t sound_movie_write_size(const struct sound_source *to, const struct sound_file *f);
#endif
