#!/usr/bin/env python3
"""What AVPlayer, AVAudioPlayer, AVAudioEngine, an AudioQueue, NSSound and system sounds play reaches the sound server whole,
from the first frame to the last, decoded if it was compressed, and what a microphone says reaches the engine. The server is a library of
our own in the place of libpulse, which takes and gives sound in pieces as a device does."""
import array
import os
import struct
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

FRAMES = 24000  # half a second


class Pretender:
    """The server in pulse.c."""
    name = "a server of our own"

    def start(self, tmp):
        self.heard = tmp / "heard"
        self.env = {"LD_LIBRARY_PATH": str(tmp), "HEARD": str(self.heard)}
        subprocess.run(["cc", "-shared", "-fPIC", "-pthread", "-o", tmp / "libpulse.so.0", Path(__file__).with_name("pulse.c")], check=True)

    def listen(self, run, stuck, resume):
        self.heard.unlink(missing_ok=True)
        run({**self.env, **({"STUCK": "1"} if stuck else {}), **({"RESUME": str(resume)} if resume else {})})
        return self.heard.read_bytes() if self.heard.exists() else b""

    def stop(self):
        pass


server = Pretender()


def listen(tmp, program, *what, stuck=False, resume=None, **more):
    """The samples that arrive, left and right in turn."""
    env = {k: v for k, v in os.environ.items() if k != "BITTEN_AUDIO_NULL"}
    if resume:
        resume.unlink(missing_ok=True)
    return array.array("f", server.listen(lambda way: subprocess.run([*program, "heard", *what], check=True, timeout=60, env={**env, **way, **more}), stuck, resume))


def lost(tmp, program):
    """Which frames were not heard, or were not in their order."""
    samples = listen(tmp, program, tmp / "ramp.wav")
    heard = [round(v * 32768) for v in samples[::2] if v > 0]
    return "nothing was heard" if not heard else None if heard == list(range(1, FRAMES + 1)) else f"{len(heard)} frames, {heard[0]} to {heard[-1]}"


def changed(tmp, program, *way):
    """How the sound of an AAC file differs from what was encoded, if it does."""
    samples = listen(tmp, program, tmp, *way)
    wave = array.array("f", (tmp / "wave.floats").read_bytes())
    start = next((i & ~1 for i, v in enumerate(samples) if v), None)
    if start is None:
        return "nothing was heard"
    sound, after = samples[start:start + len(wave)], samples[start + len(wave):]
    noise = sum((a - b) ** 2 for a, b in zip(sound, wave)) / sum(v * v for v in wave)
    if len(sound) < len(wave) or noise > 0.001 or any(after):
        return f"{len(sound) // 2} frames, noise {noise:g} of the sound, {sum(map(bool, after))} samples after it"
    silent = sum(not any(sound[i:i + 2]) for i in range(0, len(sound), 2))
    wanted = sum(not any(wave[i:i + 2]) for i in range(2, len(wave), 2))
    return None if abs(silent - wanted) < 5 else f"{silent} frames of silence, not {wanted}"


def apart(tmp, program):
    """Packets that leave a gap, and one too short to be heard."""
    return changed(tmp, program, "apart")


def told(tmp, program, *without):
    """What a player that is told more does not do to the ramp, frame by frame."""
    ramp = range(1, FRAMES + 1)
    ways = {
        "twice": [*ramp, *ramp], "half": [v / 2 for v in ramp], "later": ramp[FRAMES // 2:], "left": ramp, "paused": ramp,
        "slow": [min(v / 2 + 1, FRAMES) for v in range(2 * FRAMES)],
    }
    for way, wanted in ways.items():
        if way in without:
            continue
        samples = listen(tmp, program, tmp / "ramp.wav", way)
        left, right = ([v * 32768 for v in samples[side::2]] for side in (0, 1))
        start = next((i for i, v in enumerate(left) if v), 0)
        # while it is paused there is nothing; otherwise all of it comes in one piece
        heard = [v for v in left if v] if way == "paused" else left[start:start + len(wanted)]
        if heard != list(wanted) or any(left[start + len(wanted):]) and way != "paused" or right != ([0] * len(left) if way == "left" else left):
            return f"{way}: {len(heard)} frames of {len(wanted)}"
    return None


def sound(tmp, program):
    """NSSound has neither balance nor speed."""
    return told(tmp, program, "left", "slow")


def engine(tmp, program):
    """Without a frame missing when the engine is paused, or when nodes come and go while it plays."""
    wrong = told(tmp, program, "slow")
    for way in "engine", "changes":
        samples = listen(tmp, program, tmp / "ramp.wav", way)
        left, right = ([round(v * 32768, 3) for v in samples[side::2]] for side in (0, 1))
        start = next((i for i, v in enumerate(left) if v), 0)
        sound = [v for v in left if v] if way == "engine" else left[start:start + FRAMES]
        if sound != list(range(1, FRAMES + 1)) or left != right:
            wrong = wrong or f"{way}: {len(sound)} frames of {FRAMES}"
    return wrong


def mixed(tmp, program):
    """Six channels in two: the middle and the sides at half their power, no bass."""
    level = [1000, 2000, 4000, 8000, 3000, 5000]
    data = struct.pack("<6h", *level) * 4800
    form = struct.pack("<HHIIHHHHIH14s", 0xFFFE, 6, 48000, 48000 * 12, 12, 16, 22, 16, 0x3F, 1, bytes.fromhex("000000001000800000aa00389b71"))
    (tmp / "six.wav").write_bytes(b"RIFF" + struct.pack("<I", 36 + 24 + len(data)) + b"WAVEfmt " + struct.pack("<I", len(form)) + form + b"data" + struct.pack("<I", len(data)) + data)
    samples = [v * 32768 for v in listen(tmp, program, tmp / "six.wav")]
    sound = [pair for pair in zip(samples[::2], samples[1::2]) if any(pair)]
    wanted = [level[0] + (level[2] + level[4]) * 0.5 ** 0.5, level[1] + (level[2] + level[5]) * 0.5 ** 0.5]
    good = len(sound) == 4800 and all(abs(a - b) < 0.01 for pair in sound for a, b in zip(pair, wanted))
    return None if good else f"six channels: {len(sound)} frames of {sound[:1]}, not {wanted}"


def deep(tmp, program, sides=1):
    """Files of 8 and 24 bits, exactly."""
    for width, start, count in (1, 129, 127), (3, 1, FRAMES):
        with wave.open(str(tmp / "deep.wav"), "wb") as file:
            file.setparams((1, width, 48000, count, "NONE", ""))
            file.writeframes(b"".join((start + i).to_bytes(width, "little") for i in range(count)))
        sound = [v * 2 ** (8 * width - 1) for v in listen(tmp, program, tmp / "deep.wav")[::sides] if v]
        if sound != list(range(1, count + 1)):
            return f"{8 * width} bits: {len(sound)} frames of {count}, {sound[:3]}"
    return None


def deep_in_both(tmp, program):
    """The same, one channel heard on both sides."""
    return deep(tmp, program, 2)


def others(tmp, program):
    """AIFF and CAF files, high byte first and low byte first, exactly."""
    def chunk(name, data, size):
        return name + len(data).to_bytes(size, "big") + data
    for kind, width, order in ("AIFF", 3, "big"), ("AIFC", 2, "little"), ("caff", 3, "little"), ("caff", 2, "big"):
        data = b"".join(i.to_bytes(width, order) * 2 for i in range(1, FRAMES + 1))
        if kind == "caff":
            form = struct.pack(">d4s5I", 48000, b"lpcm", 2 if order == "little" else 0, 2 * width, 1, 2, 8 * width)
            made = b"caff\0\1\0\0" + chunk(b"desc", form, 8) + chunk(b"data", bytes(4) + data, 8)
        else:
            form = struct.pack(">HIHHQ", 2, FRAMES, 8 * width, 16383 + 15, 48000 << 48) + (b"sowt\0\0" if kind == "AIFC" else b"")
            made = chunk(b"FORM", kind.encode() + chunk(b"COMM", form, 4) + chunk(b"SSND", bytes(8) + data, 4), 4)
        file = tmp / {"AIFF": "ramp.aiff", "AIFC": "ramp.aifc", "caff": "ramp.caf"}[kind]
        file.write_bytes(made)
        samples = listen(tmp, program, file)
        for side in 0, 1:
            heard = [v * 2 ** (8 * width - 1) for v in samples[side::2] if v]
            if heard != list(range(1, FRAMES + 1)):
                return f"{kind}, {8 * width} bits: {len(heard)} frames of {FRAMES}, {heard[:3]}"
    return None


def layer3(tmp, program, most=1e-6):
    """An MP3 file, as ExtAudioFile decodes it, without the silence that the encoder and the decoder put around it."""
    samples, wanted = listen(tmp, program, tmp / "tone.mp3"), array.array("f", (tmp / "tone.floats").read_bytes())
    start = next((i & ~1 for i, v in enumerate(samples) if v), 0) - next(i & ~1 for i, v in enumerate(wanted) if v)
    sound, after = samples[max(start, 0):max(start, 0) + len(wanted)], samples[max(start, 0) + len(wanted):]
    off = max((abs(a - b) for a, b in zip(sound, wanted)), default=1)
    return None if start >= 0 and len(sound) == len(wanted) and off < most and not any(after) else f"MP3: {len(sound) // 2} frames from {start // 2}, up to {off:g} off, {sum(map(bool, after))} samples after it"


def timed(tmp, program):
    """The same by a player that goes by a clock, and so may be between two samples."""
    return layer3(tmp, program, 0.02)


def microphone(tmp, program):
    """All that it says, by a tap and through the engine to the speaker; and one that is stuck, unplugged, refused or not there."""
    for way in "tap", "through", "stuck", "gone", "refused", "none":
        (tmp / "tapped").unlink(missing_ok=True)
        played = listen(tmp, program, way, tmp / "tapped", MICROPHONE="" if way == "none" else way)
        tapped = [round(v * 2 ** 24) for v in array.array("f", (tmp / "tapped").read_bytes())] if (tmp / "tapped").exists() else []
        said = [v for v in tapped if v]
        wanted = 0 if way in ("refused", "none") else 48000 if way == "tap" else 4800 if way == "stuck" else 40000
        if len(said) < wanted or said != list(range(1, len(said) + 1)) or (way != "gone" and said != tapped):
            return f"microphone, {way}: {len(said)} frames, {said[:2]} to {said[-1:]}"
        if way == "through":
            left, right = ([round(v * 2 ** 24) for v in played[side::2]] for side in (0, 1))
            start = next((i for i, v in enumerate(left) if v), 0)
            sound = left[start:]
            while sound and not sound[-1]:  # stopped, the engine is silent until the speaker is off
                sound.pop()
            if len(sound) < 40000 or sound != list(range(1, len(sound) + 1)) or right != [-v for v in left]:
                return f"microphone through: {len(sound)} frames, {sound[:2]} to {sound[-1:]}"
        elif way != "none" and any(played):
            return f"microphone, {way}: something was played"
    return None


def stuck(tmp, program):
    """A program can stop though the speaker takes nothing; it says itself whether that was soon."""
    listen(tmp, program, tmp / "ramp.wav", "stuck", stuck=True)


def interrupted(tmp, program):
    """Only the second, negative buffer may reach the speaker once it resumes."""
    listen(tmp, program, tmp / "ramp.wav", "dispose", stuck=True)
    for way in "restart", "starting", "reset":
        resume = tmp / "resume"
        sound = listen(tmp, program, resume, way, stuck=True, resume=resume)
        if [x for x in sound if x] != [-7968 / 32768] * 48000:
            return f"{way}: {sum(x > 0 for x in sound)} old samples, {sum(x < 0 for x in sound)} new"


def whole(tmp, program):
    """By a server that takes its time to answer, paused for long before the end, and stopped and started by its own callback."""
    for way, slow, level in ("slow", "1000", 0x2020), ("held", "200", 0x2020), ("again", "0", 0xe0e0 - 0x10000):
        sound = listen(tmp, program, tmp / "ramp.wav", way, SLOW=slow)
        if (count := sum(x == level / 32768 for x in sound)) != 24000:
            return f"{way}: {count} samples of 24000"


def restart(tmp, program):
    """Pause, restart, stop and restart the engine before the sink resumes."""
    sound = listen(tmp, program, tmp / "ramp.wav", "restart", stuck=True, resume=tmp / "ramp.wav.resume")
    if [x for x in sound if x] != [-0.25] * 48000:
        return f"engine restart: {sum(x > 0 for x in sound)} old samples, {sum(x < 0 for x in sound)} new"


def failed(tmp, program):
    """A server that never answers, goes away, or never acknowledges the drain."""
    for way, flag in (("opening", "NO_REPLY"), ("gone", "GONE"), ("drain", "NO_DRAIN")):
        sound = listen(tmp, program, tmp / "ramp.wav", way, **{flag: "1"})
        if len(sound) != {"opening": 0, "gone": 8640, "drain": 48000}[way]:
            return f"{way}: {len(sound)} samples"


def alert(tmp, program):
    """The alert, which is a sound of our own: a quarter of a second that is not too loud and ends in silence."""
    sound = listen(tmp, program)[::2]
    loud, count = max(map(abs, sound)), sum(map(bool, sound))
    return None if 0.05 < loud < 0.5 and 11000 < count <= 12000 and not any(sound[-100:]) else f"alert: {count} samples, up to {loud}"


CHECKS = {
    "media/avfoundation_sound": [lost, timed], "media/avfoundation_aac": [changed, apart],
    "media/audio_player": [lost, changed, told, mixed, others, layer3], "media/audio_queue": [lost, changed, deep, others, layer3, stuck, interrupted, failed, whole],
    "media/audio_engine": [lost, changed, engine, mixed, deep_in_both, others, layer3, stuck, restart],
    "media/engine_input": [microphone],
    "media/system_sound": [lost, changed, mixed, alert, others, layer3], "appkit/sound": [lost, sound, others, layer3],
}


def main():
    mrun = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory() as folder:
        tmp = Path(folder)
        with wave.open(str(tmp / "ramp.wav"), "wb") as file:
            file.setparams((2, 2, 48000, FRAMES, "NONE", ""))
            file.writeframes(array.array("h", [v for i in range(FRAMES) for v in (i + 1, i + 1)]).tobytes())
        subprocess.run([mrun, mrun.parent / "tests/media/mp3_files", "write", tmp], check=True, timeout=60)
        server.start(tmp)
        try:
            for program, check in ((p, c) for p, all_of in CHECKS.items() for c in all_of):
                for _ in range(3):  # a machine that stops for a moment makes sound jump
                    wrong = check(tmp, [mrun, mrun.parent / "tests" / program])
                    if not wrong:
                        break
                assert not wrong, f"{program}: {wrong}"
        finally:
            server.stop()
    print(f"heard whole by {server.name}: ok")


if __name__ == "__main__":
    main()
