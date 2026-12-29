#!/usr/bin/env python3
"""The files of sound that tests/media/sound_written makes hold the samples they were given, by decoders that are not ours:
Python's own for WAVE files of integers, and ffmpeg for all of them where it is installed."""
import re
import shutil
import subprocess
import sys
import tempfile
import wave
from pathlib import Path


def by_python(path):
    with wave.open(str(path), "rb") as file:
        assert file.getnframes() == 4801, f"{path.name}: {file.getnframes()} frames"
        return file.readframes(file.getnframes())


def by_ffmpeg(path, bits, real, order):
    form = "u8" if bits == 8 and order == "" else f"{'f' if real else 's'}{bits}{order}"
    run = subprocess.run(["ffmpeg", "-v", "warning", "-i", path, "-c:a", f"pcm_{form}", "-f", form, "-"], capture_output=True, check=True)
    said = [line for line in run.stderr.decode().splitlines() if "Guessed Channel Layout" not in line]
    assert not said, f"{path.name}: {said}"
    return run.stdout


def main():
    mrun = Path(sys.argv[1]).resolve()
    other = shutil.which("ffmpeg")
    count = {"python": 0, "ffmpeg": 0}
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run([mrun, mrun.parent / "tests/media/sound_written", "write", folder], check=True, timeout=60)
        for path in sorted(p for p in Path(folder).iterdir() if p.suffix != ".raw"):
            bits, real = re.search(r"-(\d+)(f?)\.", path.name).groups()
            samples = Path(f"{path}.raw").read_bytes()
            if not real:
                assert by_python(path) == samples, f"{path.name}: other samples by Python's decoder"
                count["python"] += 1
            if other:
                assert by_ffmpeg(path, int(bits), real, "" if bits == "8" else "le") == samples, f"{path.name}: other samples by ffmpeg"
                count["ffmpeg"] += 1
    assert count["python"], "nothing was written"
    print(f"sound files: ok ({count['python']} by Python, {count['ffmpeg']} by ffmpeg)")


main()
