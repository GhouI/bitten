#!/usr/bin/env python3
"""The files of sound that tests/media/sound_written makes hold the samples they were given, by decoders that are not ours:
Python's own for WAVE and AIFF files of integers, and ffmpeg for all of them where it is installed. Those of AAC that
tests/media/aac_written, asset_writer_aac and asset_writer_passthrough make say
where their packets are, when, and what is heard of them, and ffmpeg decodes them to the same sound."""
import array
import itertools
import math
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import warnings
import wave
from pathlib import Path

warnings.simplefilter("ignore", DeprecationWarning)
try:
    import aifc
except ImportError:  # gone from Python 3.13
    aifc = None


def by_python(path, order):
    with (wave if path.suffix == ".wav" else aifc).open(str(path), "rb") as file:
        assert file.getnframes() == 4801, f"{path.name}: {file.getnframes()} frames"
        samples = bytearray(file.readframes(file.getnframes()))
        if path.suffix != ".wav" and order == "le":  # it gives them all with the high byte first
            samples[::2], samples[1::2] = samples[1::2], samples[::2]
        return samples


def by_ffmpeg(path, form):
    run = subprocess.run(["ffmpeg", "-v", "warning", "-i", path, "-c:a", f"pcm_{form}", "-f", form, "-"], capture_output=True, check=True)
    usual = "Guessed Channel Layout", "Estimating duration from bitrate"  # which it says of its own files too
    said = [line for line in run.stderr.decode().splitlines() if not any(u in line for u in usual)]
    assert not said, f"{path.name}: {said}"
    return run.stdout


# ---- MPEG-4 files of AAC ----

INSIDE = {b"moov", b"trak", b"edts", b"mdia", b"minf", b"dinf", b"stbl"}


def boxes(data, start, end, found):
    while start < end:
        size, name = struct.unpack_from(">I4s", data, start)
        assert 8 <= size <= end - start and name not in found, f"{name} of {size} bytes at {start}"
        found[name] = start + 8, start + size
        if name in INSIDE:
            boxes(data, start + 8, start + size, found)
        start += size
    return found


def lasting(times, lead, frames):
    """When the first of some decoded frames is heard, and how long they all take, by the times of their packets."""
    last = lead + frames - 1
    first = times[lead // 1024] + lead % 1024
    return first, times[last // 1024] + last % 1024 + 1 - first


def movie(path, channels, rate, frames, lead, delay, times=None):
    """Of the frames that the packets decode to `frames` are heard, after the first `lead`, and after `delay` frames of silence.
    The packets start at `times`, or one right after another. Returns the sizes of the packets, and all of them."""
    data = path.read_bytes()
    found = boxes(data, 0, len(data), {})

    def numbers(name, skip=8, form="I"):
        at, end = found[name]
        return struct.unpack_from(f">{(end - at - skip) // struct.calcsize(form)}{form}", data, at + skip)

    assert data[8:12] == {".m4a": b"M4A ", ".m4b": b"M4B ", ".mp4": b"mp42"}[path.suffix]
    sizes, offsets, runs = numbers(b"stsz", 12), numbers(b"stco"), numbers(b"stsc")
    assert numbers(b"stsz", 4)[:2] == (0, len(sizes))
    entries, *lengths = numbers(b"stts", 4)
    each = [length for i in range(0, 2 * entries, 2) for length in [lengths[i + 1]] * lengths[i]]
    starts = [0, *itertools.accumulate(each)]
    assert len(lengths) == 2 * entries and len(each) == len(sizes) and (times or entries == 1), f"{path.name}: {entries} kinds of length in a row"
    assert starts[:-1] == (times or [1024 * i for i in range(len(sizes))]) and each[-1] == 1024, f"{path.name}: packets at other times"
    start, end = found[b"mdat"]
    at, packet = start, 0
    for chunk, offset in enumerate(offsets, 1):  # each packet comes right after the one before it
        assert offset == at
        count = [runs[i + 1] for i in range(0, len(runs), 3) if runs[i] <= chunk][-1]
        at += sum(sizes[packet : packet + count])
        packet += count
    assert packet == len(sizes) and at == end and min(sizes) > 0
    silence = (delay, 0xFFFFFFFF, 0x10000) if delay else ()
    first, lasts = lasting(starts, lead, frames)
    assert numbers(b"elst", 4) == (2 if delay else 1, *silence, lasts, first, 0x10000) and lead + frames <= len(sizes) * 1024
    assert numbers(b"mvhd", 12)[:2] == (rate, delay + lasts) and numbers(b"tkhd", 20)[0] == delay + lasts and numbers(b"mdhd", 12)[:2] == (rate, starts[-1])
    entry = found[b"stsd"][0] + 8
    assert data[entry + 4 : entry + 8] == b"mp4a" and struct.unpack_from(">H", data, entry + 24)[0] == channels
    config = data.index(bytes((5, 128, 128, 128, 2)), entry) + 5
    kind = struct.unpack_from(">H", data, config)[0]
    rates = 96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350
    assert kind >> 11 == 2 and rates[kind >> 7 & 15] == rate and kind >> 3 & 15 == min(channels, 7)
    return sizes, data[start:end]


def at_their_times(path, times, lead, want):
    """ffmpeg finds the packets of two channels at their times, and with silence where there are none the sound is at its time."""
    asked = ["ffprobe", "-v", "error", "-show_entries", "packet=pts", "-of", "csv=p=0", path]
    said = subprocess.run(asked, capture_output=True, check=True, text=True).stdout.replace(",", " ").split()
    frames = len(want) // 2
    first, lasts = lasting(times, lead, frames)
    assert [int(pts) for pts in said] == [time - first for time in times], f"{path.name}: {said}"
    if all(b - a in range(1000, 1049) for a, b in zip(times, times[1:])):
        return  # which is too little to put silence there
    run = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-af", "aresample=async=1:min_hard_comp=0.001", "-f", "f32le", "-"], capture_output=True, check=True)
    got, whole = array.array("f", run.stdout), array.array("f", bytes(8 * lasts))
    for start in range(0, frames, 1024):
        n, at = min(1024, frames - start), lasting(times, lead + start, 1)[0] - first
        whole[2 * at : 2 * (at + n)] = want[2 * start : 2 * (start + n)]
    power, wrong = sum(a * a for a in whole), sum((a - b) ** 2 for a, b in zip(whole, got))
    assert len(got) >= len(whole) and wrong * 10**1.5 < power, f"{path.name}: {10 * math.log10(power / wrong):.1f} dB in its gaps and between them"


def same_sound(path, channels, rate, frames, delay, want, lasts=None):
    """ffmpeg gives the channels in the order that WAVE files have, and the silence that fills the last packet."""
    order = {3: (2, 0, 1), 4: (2, 0, 1, 3), 5: (2, 0, 1, 3, 4), 6: (2, 0, 1, 4, 5, 3)}.get(channels, range(channels))
    got = array.array("f", by_ffmpeg(path, "f32le"))
    assert frames <= len(got) // channels < frames + 1024, f"{path.name}: {len(got) // channels} frames"
    asked = ["ffprobe", "-v", "error", "-show_entries", "stream=start_time,duration_ts", "-of", "csv=p=0", path]
    start, long = subprocess.run(asked, capture_output=True, check=True, text=True).stdout.strip().split(",")
    assert abs(float(start) - delay / rate) < 1e-5 and (delay or int(long) == (lasts or frames)), f"{path.name}: {long} from {start} on"  # after silence it gives all the packets' frames
    if frames < 2:
        return
    for channel in range(channels):
        w, g = want[channel::channels], got[order[channel] :: channels]
        power, wrong = sum(a * a for a in w), sum((a - b) ** 2 for a, b in zip(w, g))
        assert wrong * 10**1.5 < power, f"{path.name}, channel {channel}: {10 * math.log10(power / wrong):.1f} dB"


def main():
    mrun = Path(sys.argv[1]).resolve()
    other = shutil.which("ffmpeg")
    count = {"python": 0, "ffmpeg": 0}
    with tempfile.TemporaryDirectory() as folder:
        for test in "sound_written", "aac_written", "asset_writer_aac", "asset_writer_passthrough":
            subprocess.run([mrun, mrun.parent / "tests/media" / test, "write", folder], check=True, timeout=60)
        for path in sorted(p for p in Path(folder).iterdir() if p.suffix not in (".raw", ".times")):
            samples = Path(f"{path}.raw").read_bytes()
            if path.name.startswith("aac"):
                channels, rate, lead, delay = (int(n or 0) for n in re.fullmatch(r"aac-?\w*-(\d+)-(\d+)(?:-(\d+)-(\d+))?\.\w+", path.name).groups())
                frames = len(samples) // 4 // channels
                beside = Path(f"{path}.times")
                times = list(array.array("q", beside.read_bytes())) if beside.exists() else None
                inside = movie(path, channels, rate, frames, lead or 1024, delay, times)
                if path.name.startswith(("aac-copy", "aac-apart")):
                    copied = path.with_name("aac-writer0-2-48000.m4a")
                    assert inside == movie(copied, 2, 48000, 48000, 1024, 0), f"{path.name}: other packets than in {copied.name}"
                if not lead:
                    assert len(inside[0]) * 1024 - 1024 - frames < 1024, f"{path.name}: more packets than it needs"
                count["python"] += 1
                if other and channels != 8:  # whose speakers it takes for others
                    same_sound(path, channels, rate, frames, delay, array.array("f", samples), times and lasting(times, lead, frames)[1])
                    if times:
                        at_their_times(path, times, lead, array.array("f", samples))
                    count["ffmpeg"] += 1
                continue
            bits, real, order = re.search(r"-(\d+)(f?)(|le|be)\.", path.name).groups()
            if not real and (path.suffix == ".wav" or aifc and path.suffix != ".caf"):
                assert by_python(path, order) == samples, f"{path.name}: other samples by Python's decoder"
                count["python"] += 1
            if other:
                form = f"{'f' if real else 's' if order or path.suffix != '.wav' else 'u'}{bits}{order}"
                assert by_ffmpeg(path, form) == samples, f"{path.name}: other samples by ffmpeg"
                count["ffmpeg"] += 1
    assert count["python"], "nothing was written"
    print(f"sound files: ok ({count['python']} by Python, {count['ffmpeg']} by ffmpeg)")


main()
