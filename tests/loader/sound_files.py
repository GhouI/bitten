#!/usr/bin/env python3
"""The files of sound that tests/media/sound_written makes hold the samples they were given, by decoders that are not ours:
Python's own for WAVE and AIFF files of integers, and ffmpeg for all of them where it is installed."""
import re
import shutil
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


def by_ffmpeg(path, bits, real, order):
    form = f"{'f' if real else 's' if order or path.suffix != '.wav' else 'u'}{bits}{order}"
    run = subprocess.run(["ffmpeg", "-v", "warning", "-i", path, "-c:a", f"pcm_{form}", "-f", form, "-"], capture_output=True, check=True)
    usual = "Guessed Channel Layout", "Estimating duration from bitrate"  # which it says of its own files too
    said = [line for line in run.stderr.decode().splitlines() if not any(u in line for u in usual)]
    assert not said, f"{path.name}: {said}"
    return run.stdout


def main():
    mrun = Path(sys.argv[1]).resolve()
    other = shutil.which("ffmpeg")
    count = {"python": 0, "ffmpeg": 0}
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run([mrun, mrun.parent / "tests/media/sound_written", "write", folder], check=True, timeout=60)
        for path in sorted(p for p in Path(folder).iterdir() if p.suffix != ".raw"):
            bits, real, order = re.search(r"-(\d+)(f?)(|le|be)\.", path.name).groups()
            samples = Path(f"{path}.raw").read_bytes()
            if not real and (path.suffix == ".wav" or aifc and path.suffix != ".caf"):
                assert by_python(path, order) == samples, f"{path.name}: other samples by Python's decoder"
                count["python"] += 1
            if other:
                assert by_ffmpeg(path, int(bits), real, order) == samples, f"{path.name}: other samples by ffmpeg"
                count["ffmpeg"] += 1
    assert count["python"], "nothing was written"
    print(f"sound files: ok ({count['python']} by Python, {count['ffmpeg']} by ffmpeg)")


main()
