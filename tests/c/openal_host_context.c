#include "darwin.h"

extern int setenv(const char *, const char *, int);
extern void *alcOpenDevice(const char *);
extern char alcCloseDevice(void *);
extern void *alcCreateContext(void *, const int *);
extern char alcMakeContextCurrent(void *);
extern void alcDestroyContext(void *);
extern char alcIsExtensionPresent(void *, const char *);
extern void alGenBuffers(int, unsigned *);
extern void alDeleteBuffers(int, const unsigned *);
extern void alBufferData(unsigned, int, const void *, int, int);
extern int alGetError(void);

int main(void) {
    if (setenv("ALSOFT_DRIVERS", "null", 1)) return 1;
    if (alcIsExtensionPresent(NULL, "BITTEN_DOES_NOT_EXIST")) return 2;
    void *device = alcOpenDevice(NULL);
    if (!device) return 3;
    void *context = alcCreateContext(device, NULL);
    if (!context || !alcMakeContextCurrent(context)) return 4;
    unsigned buffer;
    short samples[16] = {0};
    alGenBuffers(1, &buffer);
    alBufferData(buffer, 0x1101, samples, sizeof(samples), 16000);
    if (alGetError() || !buffer) return 5;
    alDeleteBuffers(1, &buffer);
    if (alGetError() || !alcMakeContextCurrent(NULL)) return 6;
    alcDestroyContext(context);
    return !alcCloseDevice(device);
}
