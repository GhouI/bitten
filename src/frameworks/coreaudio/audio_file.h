/* AudioFile (audio_file.c), for ExtAudioFile. */
#ifndef BITTEN_AUDIO_FILE_H
#define BITTEN_AUDIO_FILE_H
#include "coreaudio.h"

struct audio_file;
struct ca_packet { int64_t start; uint32_t frames, bytes; };
/* Properties of our own, for AVFoundation: whether there is a track of
 * pictures beside the sound, the frames (of 64 bits) after which the sound
 * starts, and the breaks between its packets (struct sound_break). Nothing else
 * here counts those: AudioFile has packets and no times. A break is set before
 * its packet is written. */
enum { SoundHasPictures = FOURCC('v', 'i', 'd', 'e'), SoundDelay = FOURCC('l', 'a', 't', 'e'), SoundBreaks = FOURCC('g', 'a', 'p', 's') };
int32_t d_AudioFileOpenURL(const void *url, int8_t permissions, uint32_t hint, struct audio_file **out);
int32_t d_AudioFileClose(struct audio_file *f);
/* AudioFileCreateWithURL with the layout of the channels, which may be NULL. */
int32_t ca_sound_create(const void *url, uint32_t type, const AudioStreamBasicDescription *format, const void *layout, uint32_t layout_size, uint32_t flags,
                        struct audio_file **out);
int32_t d_AudioFileReadPacketData(struct audio_file *f, Boolean cache, uint32_t *bytes, struct ca_packet *descriptions, int64_t first, uint32_t *packets, void *to);
int32_t d_AudioFileWritePackets(struct audio_file *f, Boolean cache, uint32_t bytes, const struct ca_packet *descriptions, int64_t first, uint32_t *packets, const void *from);
int32_t d_AudioFileGetPropertyInfo(struct audio_file *f, uint32_t id, uint32_t *size, uint32_t *writable);
int32_t d_AudioFileGetProperty(struct audio_file *f, uint32_t id, uint32_t *size, void *out);
int32_t d_AudioFileSetProperty(struct audio_file *f, uint32_t id, uint32_t size, const void *data);

/* converter.c: frames of the input still to come that are left out. */
struct converter;
void ca_converter_skip(struct converter *c, uint32_t frames);
#endif
