/* AAC-LC, encoded (aac.c) and decoded (aac_decode.c), for AudioConverter. */
#ifndef BITTEN_AAC_H
#define BITTEN_AAC_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum { AAC_FRAMES = 1024, AAC_PACKET_PER_CHANNEL = 768 };
struct aac;
/* NULL if AAC has no such sampling rate or number of channels. */
struct aac *aac_new(double rate, uint32_t channels, uint32_t bits_per_second);
void aac_free(struct aac *a);
void aac_reset(struct aac *a);
/* The nearest that there is, which it returns. */
uint32_t aac_set_bit_rate(struct aac *a, uint32_t bits_per_second);
/* Encode AAC_FRAMES frames of interleaved samples (-1 to 1), channels in
 * AAC's order. The packet decodes to the frames before these: the first is
 * silence, and the last needs one more packet after it. Returns its size, at
 * most AAC_PACKET_PER_CHANNEL bytes for each channel. */
size_t aac_encode(struct aac *a, const float *samples, uint8_t *packet);
/* The two bytes of AudioSpecificConfig; false if AAC has no such stream. */
bool aac_config(double rate, uint32_t channels, uint8_t config[2]);
/* The magic cookie around an AudioSpecificConfig, whose size it returns: an
 * elementary stream descriptor, with the largest packet and the bits per
 * second, which are 0 when they are not known. */
enum { AAC_LONGEST_CONFIG = 90, AAC_AROUND_CONFIG = 37 };
uint32_t aac_cookie(const uint8_t *config, uint32_t size, uint32_t largest, uint32_t bits_per_second, uint8_t *cookie);

struct aac_decoder;
struct aac_decoder *aac_decoder_new(double rate, uint32_t channels);
void aac_decoder_free(struct aac_decoder *d);
void aac_decoder_reset(struct aac_decoder *d);
/* AAC_FRAMES frames of interleaved samples, channels in AAC's order. A packet
 * that is damaged, or uses what is not here, is false and leaves the decoder
 * as after a reset. */
bool aac_decode(struct aac_decoder *d, const uint8_t *packet, size_t size, float *samples);

/* What a magic cookie says: an elementary stream descriptor, or the
 * AudioSpecificConfig alone. False if it is not of an AAC-LC stream. HE-AAC
 * has one inside, and gives the rate it has with its upper half. */
struct aac_stream { uint32_t rate, channels, full_rate; bool parametric; };
bool aac_read_cookie(const uint8_t *cookie, size_t size, struct aac_stream *out);
#endif
