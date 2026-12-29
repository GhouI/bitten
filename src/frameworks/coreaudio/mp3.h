/* MPEG audio Layer III, decoded (mp3_decode.c), for AudioConverter, and the
 * headers of its packets, for AudioFile. */
#ifndef BITTEN_MP3_H
#define BITTEN_MP3_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* What the four bytes at the start of a packet say, which has them and all
 * that follows up to the next. */
enum { MP3_HEADER = 4, MP3_FRAMES = 1152, MP3_LARGEST = 1441 };
struct mp3_header {
    uint32_t rate, channels, frames;
    uint32_t size;    /* of the packet; 0 when it does not say, and `padded` counts */
    uint32_t start;   /* of the sound in it, after what describes it */
    uint32_t reach;   /* bytes of sound before this packet's that it can go on from */
    uint8_t index;    /* of the rate */
    bool old, checked, padded, sums, places; /* MPEG-1; has a checksum; how the channels are joined */
};
bool mp3_read_header(const uint8_t bytes[MP3_HEADER], struct mp3_header *out);
/* The frames of a packet at this rate, or 0 if there is no such rate. */
uint32_t mp3_frames(double rate);

struct mp3_decoder;
struct mp3_decoder *mp3_decoder_new(double rate, uint32_t channels);
void mp3_decoder_free(struct mp3_decoder *d);
void mp3_decoder_reset(struct mp3_decoder *d);
/* mp3_frames() frames of interleaved samples. Sound that is damaged, or that
 * goes on from packets that were not there, is silence. A packet that is cut
 * short, or is not of this rate, is false and leaves the decoder as after a
 * reset. */
bool mp3_decode(struct mp3_decoder *d, const uint8_t *packet, size_t size, float *samples);
#endif
