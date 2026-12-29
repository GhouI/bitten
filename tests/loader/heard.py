#!/usr/bin/env python3
"""What AVPlayer plays reaches the sound server whole, from the first frame to
the last, decoded if it was compressed. The server is a library of our own in the place of libpulse-simple,
which takes sound in pieces as a device does and writes it to a file."""
import array
import os
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

SERVER = r"""
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
struct stream { FILE *file; double bytes_per_second, began; uint64_t written; };
static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}
void *pa_simple_new(const char *server, const char *name, int direction, const char *device, const char *stream,
                    const struct { int format; uint32_t rate; uint8_t channels; } *spec, const void *map, const void *attr, int *error) {
    if (direction != 1) return NULL;
    struct stream *s = calloc(1, sizeof *s);
    s->file = fopen(getenv("HEARD"), "wb");
    s->bytes_per_second = spec->rate * spec->channels * 4.0;
    s->began = now();
    return s;
}
/* The device takes 40 ms at a time out of a buffer of 90 ms. */
int pa_simple_write(struct stream *s, const void *data, size_t size, int *error) {
    const double piece = 0.04, room = 0.09;
    fwrite(data, 1, size, s->file);
    s->written += size;
    while (s->written / s->bytes_per_second - (long)((now() - s->began) / piece) * piece > room) usleep(1000);
    return 0;
}
int pa_simple_read(void *s, void *data, size_t size, int *error) { return -1; }
int pa_simple_drain(void *s, int *error) { return 0; }
void pa_simple_free(struct stream *s) { fclose(s->file); free(s); }
"""
FRAMES = 24000  # half a second


def listen(tmp, program, what):
    """The samples that arrive, left and right in turn."""
    subprocess.run([*program, "heard", what], check=True, timeout=60,
                   env={**{k: v for k, v in os.environ.items() if k != "BITTEN_AUDIO_NULL"}, "LD_LIBRARY_PATH": str(tmp), "HEARD": str(tmp / "heard")})
    return array.array("f", (tmp / "heard").read_bytes())


def lost(tmp, program):
    """Which frames were not heard, or were not in their order."""
    samples = listen(tmp, program, tmp / "ramp.wav")
    heard = [round(v * 32768) for v in samples[::2] if v > 0]
    return "nothing was heard" if not heard else None if heard == list(range(1, FRAMES + 1)) else f"{len(heard)} frames, {heard[0]} to {heard[-1]}"


def changed(tmp, program):
    """How the sound of an AAC file differs from what was encoded, if it does."""
    samples = listen(tmp, program, tmp)
    wave = array.array("f", (tmp / "wave.floats").read_bytes())
    start = next((i & ~1 for i, v in enumerate(samples) if v), None)
    if start is None:
        return "nothing was heard"
    sound, after = samples[start:start + len(wave)], samples[start + len(wave):]
    noise = sum((a - b) ** 2 for a, b in zip(sound, wave)) / sum(v * v for v in wave)
    if len(sound) < len(wave) or noise > 0.001 or any(after):
        return f"{len(sound) // 2} frames, noise {noise:g} of the sound, {sum(map(bool, after))} samples after it"
    return None


def main():
    mrun = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)
        (tmp / "server.c").write_text(SERVER)
        subprocess.run(["cc", "-shared", "-fPIC", "-w", "-o", tmp / "libpulse-simple.so.0", tmp / "server.c"], check=True)
        with wave.open(str(tmp / "ramp.wav"), "wb") as file:
            file.setparams((2, 2, 48000, FRAMES, "NONE", ""))
            file.writeframes(array.array("h", [v for i in range(FRAMES) for v in (i + 1, i + 1)]).tobytes())
        for check, program in (lost, "avfoundation_sound"), (changed, "avfoundation_aac"):
            for _ in range(3):  # a machine that stops for a moment makes sound jump
                wrong = check(tmp, [mrun, mrun.parent / "tests/media" / program])
                if not wrong:
                    break
            assert not wrong, wrong
    print("heard whole: ok")


main()
