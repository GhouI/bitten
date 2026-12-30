#!/usr/bin/env python3
"""What heard.py listens to, by a real PulseAudio. Its speaker is a pipe that is read as fast as a device plays; a null sink
would not do, since it takes nothing for up to two seconds after a time without sound. Skipped where there is no PulseAudio."""
import os
import shutil
import subprocess
import threading
import time

import heard


class PulseAudio:
    name = "PulseAudio"

    def start(self, tmp):
        home = tmp / "pulseaudio"
        home.mkdir(0o700)
        self.speaker = home / "speaker"
        self.env = {"PULSE_SERVER": f"unix:{home}/socket", "PULSE_COOKIE": f"{home}/cookie"}
        own = {k: v for k, v in os.environ.items() if not k.startswith("PULSE_")}
        own.update(HOME=str(home), XDG_RUNTIME_DIR=str(home), DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent")
        self.process = subprocess.Popen(["pulseaudio", "-n", "--daemonize=no", "--exit-idle-time=-1", "--use-pid-file=no", "--disable-shm=yes", "--log-level=error",
                                         "-L", f"module-native-protocol-unix auth-anonymous=1 socket={home}/socket",
                                         "-L", f"module-pipe-sink sink_name=speaker file={self.speaker} format=float32le rate=48000 channels=2"], env=own)
        for _ in range(200):
            if self.speaker.exists() and not self.tell("info", check=False):
                break
            time.sleep(0.05)
        else:
            raise TimeoutError("PulseAudio did not start")
        self.pieces = []
        self.reader = threading.Thread(target=self.read, daemon=True)
        self.reader.start()

    def tell(self, *what, check=True):
        return subprocess.run(["pactl", *what], env={**os.environ, **self.env}, check=check, timeout=20, stdout=subprocess.DEVNULL).returncode

    def read(self):
        """10 ms at a time, by a clock that makes up for a read that comes late."""
        with open(self.speaker, "rb", buffering=0) as pipe:
            due = 0
            while piece := pipe.read(3840):
                self.pieces.append(piece)
                due = max(due, time.monotonic() - 0.05) + len(piece) / 384000
                time.sleep(max(0, due - time.monotonic()))

    def listen(self, run, stuck):
        if stuck:
            self.tell("suspend-sink", "speaker", "1")
        done = threading.Event()
        def resume():
            while not done.wait(0.01):
                if stuck.exists():
                    self.tell("suspend-sink", "speaker", "0")
                    return
        if stuck and stuck is not True:
            waiter = threading.Thread(target=resume)
            waiter.start()
        self.pieces = []
        try:
            run(self.env)
        finally:
            if stuck and stuck is not True:
                done.set()
                waiter.join()
            if stuck:
                self.tell("suspend-sink", "speaker", "0")
        time.sleep(0.5)  # what is in the pipe and before it
        return b"".join(self.pieces)

    def stop(self):
        self.process.terminate()
        self.process.wait()


if __name__ == "__main__":
    if shutil.which("pulseaudio") and shutil.which("pactl"):
        heard.server = PulseAudio()
        del heard.CHECKS["media/engine_input"]  # its microphone is heard.py's own
        queue = heard.CHECKS["media/audio_queue"]
        queue.remove(heard.failed)
        queue[queue.index(heard.deep)] = heard.deep_in_both  # PulseAudio plays one channel on both sides
        heard.main()
    else:
        print("heard by PulseAudio: skipped, it is not installed")
