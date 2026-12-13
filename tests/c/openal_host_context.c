/* OpenAL host runtime bridge: exercises full device/context/buffer/source
 * lifecycle when libopenal.so.1 is installed, and verifies graceful
 * non-crashing unavailable semantics when the host library is absent. */
#include "darwin.h"

extern int setenv(const char *, const char *, int);
extern void *alcOpenDevice(const char *);
extern char alcCloseDevice(void *);
extern void *alcCreateContext(void *, const int *);
extern char alcMakeContextCurrent(void *);
extern void *alcGetCurrentContext(void);
extern void *alcGetContextsDevice(void *);
extern void alcDestroyContext(void *);
extern int alcGetError(void *);
extern char alcIsExtensionPresent(void *, const char *);
extern void alcGetIntegerv(void *, int, int, int *);
extern void alGenBuffers(int, unsigned *);
extern void alDeleteBuffers(int, const unsigned *);
extern char alIsBuffer(unsigned);
extern void alBufferData(unsigned, int, const void *, int, int);
extern void alGenSources(int, unsigned *);
extern void alDeleteSources(int, const unsigned *);
extern char alIsSource(unsigned);
extern void alSourcei(unsigned, int, int);
extern char alIsExtensionPresent(const char *);
extern int alGetError(void);

int main(void) {
    CHECK(setenv("ALSOFT_DRIVERS", "null", 1) == 0);
    CHECK(alcIsExtensionPresent(NULL, "BITTEN_DOES_NOT_EXIST") == 0);

    void *device = alcOpenDevice(NULL);
    if (!device) {
        /* Host libopenal.so.1 is not installed: verify graceful unavailable path. */
        CHECK(alcGetError(NULL) == 0xA001);
        CHECK(alcCreateContext(NULL, NULL) == NULL);
        CHECK(alcMakeContextCurrent(NULL) == 0);
        CHECK(alcGetCurrentContext() == NULL);
        CHECK(alcCloseDevice(NULL) == 0);
        CHECK(alGetError() == 0xA004);
        CHECK(alIsExtensionPresent("AL_EXT_FLOAT32") == 0);
        unsigned buf = 99;
        alGenBuffers(1, &buf);
        CHECK(buf == 0);
        unsigned src = 99;
        alGenSources(1, &src);
        CHECK(src == 0);
        int ver = 99;
        alcGetIntegerv(NULL, 0x1000, 1, &ver);
        CHECK(ver == 0);
        puts("openal unavailable (graceful fallback ok)");
        return 0;
    }

    void *context = alcCreateContext(device, NULL);
    CHECK(context && alcMakeContextCurrent(context));
    CHECK(alcGetCurrentContext() == context);
    CHECK(alcGetContextsDevice(context) == device);

    unsigned buffer = 0, source = 0;
    short samples[16] = {0};
    alGenBuffers(1, &buffer);
    CHECK(buffer != 0 && alIsBuffer(buffer));
    alBufferData(buffer, 0x1101 /* AL_FORMAT_MONO16 */, samples, (int)sizeof samples, 16000);
    CHECK(alGetError() == 0);

    alGenSources(1, &source);
    CHECK(source != 0 && alIsSource(source));
    alSourcei(source, 0x1009 /* AL_BUFFER */, (int)buffer);
    CHECK(alGetError() == 0);
    alSourcei(source, 0x1009 /* AL_BUFFER */, 0);
    alDeleteSources(1, &source);
    alDeleteBuffers(1, &buffer);
    CHECK(alGetError() == 0);

    CHECK(alcMakeContextCurrent(NULL) != 0);
    alcDestroyContext(context);
    CHECK(alcCloseDevice(device) != 0);
    puts("openal host context ok");
    return 0;
}
