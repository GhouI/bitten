"""The compatibility runner's own logic: the queue is well formed, windows are
decoded, and verdicts and error records say what happened."""
import importlib.machinery
import importlib.util
import json
import re
import struct
import sys
import tempfile
import textwrap
import threading
import types
import unittest
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("dmg_compat", str(HERE.parents[1] / "tools" / "dmg-compat"))
spec = importlib.util.spec_from_loader(loader.name, loader)
compat = importlib.util.module_from_spec(spec)
loader.exec_module(compat)


def frame(window, w, h, pixels, title="T", flags=0, part=None):
    head = struct.pack("<BIiiIIIiI", 3 if part else 1, window, 5, 6, w, h, flags, 0, 1)
    name = title.encode()
    return head + struct.pack("<H", len(name)) + name + (struct.pack("<IIII", *part) if part else b"") + pixels


def viewer():
    screen = compat.Screen.__new__(compat.Screen)
    screen.windows, screen.lock, screen.first_content, screen.ended = {}, threading.Lock(), None, False
    screen.changed, screen.filled = compat.time.monotonic(), set()
    return screen


class Queue(unittest.TestCase):
    def test_entries(self):
        queue = json.loads((HERE / "queue.json").read_text())
        names = [a["name"] for a in queue]
        self.assertEqual(len(names), len(set(names)))
        for app in queue:
            with self.subTest(app["name"]):
                self.assertRegex(app["name"], r"^[A-Za-z0-9._-]+$")
                self.assertTrue(app["url"].startswith("https://"))
                self.assertRegex(app["sha256"], r"^[0-9a-f]{64}$")
                self.assertIn(app["kind"], ("gui", "cli"))
                self.assertTrue(app["family"] and app["program"])
                re.compile(app.get("expect", ""))


class Windows(unittest.TestCase):
    def test_frame_part_and_close(self):
        screen = viewer()
        screen.message(frame(7, 2, 2, bytes(range(16)), "Main é"))
        screen.message(frame(7, 2, 2, b"\xff" * 4, "Main é", part=(1, 1, 1, 1)))
        window, = screen.snapshot()
        self.assertEqual((window["title"], window["width"], window["x"]), ("Main é", 2, 5))
        self.assertEqual(window["pixels"], bytes(range(12)) + b"\xff" * 4)
        self.assertEqual(compat.colours(window), 4)
        self.assertIsNone(screen.first_content)
        screen.message(struct.pack("<BI", 2, 7))
        self.assertEqual(screen.snapshot(), [])

    def test_miniaturized(self):
        screen = viewer()
        screen.message(frame(1, 4, 4, bytes(range(64)), flags=compat.MINIATURIZED))
        self.assertIsNone(screen.first_content)
        self.assertEqual(screen.snapshot(), [])
        screen.message(frame(1, 4, 4, bytes(range(64))))
        self.assertIsNotNone(screen.first_content)
        self.assertEqual(len(screen.snapshot()), 1)

    def test_handing_over(self):
        """An updater's display goes away and the application's is watched instead."""
        screens, updater, program = compat.Screens(), viewer(), viewer()
        updater.message(frame(1, 4, 4, bytes(range(64)), "Updating"))
        screens.screens = {b"1": updater, b"2": program}
        self.assertEqual(len(screens.contents()), 1)
        updater.ended = True
        self.assertEqual(screens.snapshot(), [])
        program.message(frame(1, 4, 4, bytes(range(64)), "Main"))
        self.assertEqual([w["title"] for w in screens.snapshot()], ["Main"])
        self.assertEqual(screens.contents(), [updater.first_content, program.first_content])

    def test_settled(self):
        """A display or window that has only just opened gets its time to show something."""
        screens, splash, program = compat.Screens(), viewer(), viewer()
        full, empty = bytes(range(64)), bytes(64)
        self.assertFalse(screens.settled(0))

        def later():
            splash.changed -= 60
            program.changed -= 60
        screens.screens = {b"1": splash}
        splash.message(frame(1, 4, 4, full, "Starting"))
        self.assertFalse(screens.settled(10))
        later()
        self.assertTrue(screens.settled(10))
        program.changed = compat.time.monotonic()
        screens.screens[b"2"] = program
        self.assertFalse(screens.settled(10))
        later()
        for pixels in (empty, full):
            program.message(frame(1, 4, 4, pixels, "Main"))
            self.assertFalse(screens.settled(10))
            later()
            program.message(frame(1, 4, 4, pixels, "Main"))
            self.assertTrue(screens.settled(10))

    def test_screenshot(self):
        screen = viewer()
        screen.message(frame(1, 2, 1, b"\x01\x02\x03\xff\xff\xff\xff\x00", flags=1))
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "s.png"
            compat.screenshot(path, screen.snapshot())
            data = path.read_bytes()
        self.assertEqual(struct.unpack(">II", data[16:24]), compat.SCREEN)
        raw = zlib.decompress(data[data.index(b"IDAT") + 4:-16])
        row = raw[6 * (1440 * 3 + 1) + 1:]
        self.assertEqual(row[15:21], b"\x01\x02\x03\x6b\x7a\x8f")


class Verdicts(unittest.TestCase):
    RUN = {"windows": [], "running_at_end": True, "timed_out": True, "signal": None, "exit": None}

    def test_gui(self):
        window = {"colours": 40}
        self.assertEqual(compat.verdict({}, {**self.RUN, "windows": [window]}, "")[0], "works")
        self.assertEqual(compat.verdict({}, {**self.RUN, "windows": [{"colours": 1}]}, "")[1], "blank window")
        self.assertEqual(compat.verdict({}, self.RUN, "")[0], "no window")
        refuses = {"refuses": "needs Metal"}
        self.assertEqual(compat.verdict(refuses, {**self.RUN, "windows": [window]}, ""), ("refuses", "needs Metal"))
        self.assertEqual(compat.verdict(refuses, self.RUN, "")[0], "no window")
        crash = {**self.RUN, "windows": [window], "running_at_end": False, "signal": "SIGSEGV"}
        self.assertEqual(compat.verdict({}, crash, ""), ("crash", "SIGSEGV after showing a window"))

    def test_errors(self):
        text = ("bitten: fatal: objc: -[NSWindow foo:]: unrecognized selector sent to instance 0x5648a0501460\n"
                "bitten: fatal: unimplemented Darwin symbol called: _pthread_atfork\n")
        self.assertEqual(compat.errors_in(text), [{"kind": "missing-symbol", "what": "_pthread_atfork"},
                                                  {"kind": "missing-selector", "what": "-[NSWindow foo:]"}])
        self.assertEqual(compat.cause(compat.fatal_line(text)),
                         "objc: -[NSWindow foo:]: unrecognized selector sent to")


class Run(unittest.TestCase):
    """The whole of run_app, with a stand-in for mrun and an app already unpacked."""

    def run_with(self, script, seconds=20, **entry):
        with tempfile.TemporaryDirectory() as d:
            d = Path(d)
            mrun, image = d / "mrun", d / "x.dmg"
            mrun.write_text(f"#!{sys.executable}\nimport sys\nif sys.argv[1] == '--check':\n"
                            "    print('MISSING\\tapp\\t/usr/lib/libc++.1.dylib\\t_a'); print('SUMMARY\\tmissing=1'); sys.exit(1)\n"
                            + textwrap.dedent(script))
            mrun.chmod(0o755)
            image.write_bytes(b"image")
            root = d / "cache" / "apps" / compat.sha256(image)[:16]
            root.mkdir(parents=True)
            root.with_name(root.name + ".stamp").write_text(compat.sha256(compat.ROOT / "tools" / "dmgx"))
            (root / "app").write_bytes(b"\xcf\xfa\xed\xfe\x07\x00\x00\x01")
            options = types.SimpleNamespace(out=d / "out", cache=d / "cache", mrun=mrun, timeout=seconds, revision="r",
                                            local={"App": str(image)}, images=threading.Lock())
            options.out.mkdir()
            result = compat.run_app({"name": "App", "family": "f", "program": "app", **entry}, options)
            compat.summarise([result], options)
            self.assertFalse(list((options.out / "App").glob("home-*")))
            return result, (options.out / "summary.md").read_text()

    def test_cli(self):
        result, _ = self.run_with("print('version 3')", kind="cli", expect=r"^version \d$")
        self.assertEqual((result["verdict"], result["check"]["missing"]), ("works", {"/usr/lib/libc++.1.dylib": ["_a"]}))

    def test_stdin_never_read(self):
        result, _ = self.run_with("import time; time.sleep(60)", kind="cli", stdin="x" * (1 << 20), seconds=1)
        self.assertEqual(result["verdict"], "timeout")

    def test_crash(self):
        result, summary = self.run_with("""
            import os, signal
            print('bitten: fatal: unimplemented Darwin symbol called: _a', file=sys.stderr, flush=True)
            os.kill(os.getpid(), signal.SIGILL)""", kind="gui")
        self.assertEqual((result["verdict"], result["detail"]), ("crash", "SIGILL"))
        self.assertIn("| unimplemented Darwin symbol called: _a | App |", summary)


if __name__ == "__main__":
    unittest.main()
