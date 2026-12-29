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
                if app["kind"] == "gui":
                    self.assertNotEqual("then" in app, "starts_only" in app)
                for step in app.get("then", []):
                    self.assertLessEqual({"window"}, set(step))
                    self.assertLessEqual(set(step), {"window", "size", "maybe", "click", "type", "opens", "closes"})
                    self.assertNotEqual("click" in step, "type" in step)
                    self.assertTrue(step["window"] or "size" in step, "many windows have no title")
                    re.compile(step["window"]), re.compile(step.get("opens", ""))
                    for c in step.get("type", ""):
                        self.assertIn(compat.SHIFTED.get(c, c.lower()), compat.KEYS)
                    if re.fullmatch(step["window"], "Software Update"):
                        self.assertNotIn("type", step, "Return installs")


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


    def test_find(self):
        screens, screen = compat.Screens(), viewer()
        screens.screens = {b"1": screen}
        for window, title, flags in ((1, "Main", 0), (2, "", 0), (3, "Main menu", compat.INACTIVE)):
            screen.message(frame(window, 4, 4, bytes(range(64)), title, flags=flags))

        def found(*args):
            return [w["id"] for _, w in screens.find(*args)]
        self.assertEqual(found("Main"), [1])
        self.assertEqual(found("", [4, 4]), [2])
        self.assertEqual(found("", [4, None]), [2])
        self.assertEqual(found("", [5, None]), [])
        main, = [w for w in screens.snapshot() if w["id"] == 1]
        self.assertFalse(screens.has_keyboard(main))
        screen.message(struct.pack("<BI", 2, 2))
        self.assertTrue(screens.has_keyboard(main))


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

    def test_steps(self):
        run = {**self.RUN, "windows": [{"colours": 40}]}
        done, stuck, skipped = {"problem": None}, {"problem": "no window 'A'"}, {"problem": None, "skipped": True}
        self.assertEqual(compat.verdict({}, {**run, "steps": [done]}, ""), ("works", ""))
        self.assertEqual(compat.verdict({}, {**run, "steps": [done, stuck]}, ""), ("stuck", "step 2: no window 'A'"))
        self.assertEqual(compat.verdict({"starts_only": "why"}, run, ""), ("works", "started only: why"))
        self.assertIn("started only", compat.verdict({}, {**run, "steps": [skipped]}, "")[1])
        self.assertEqual(compat.verdict({}, {**run, "steps": [done], "crash": "reason: 'x'"}, ""),
                         ("crash", "still running after step 1: reason: 'x'"))
        ended = {**run, "steps": [stuck], "running_at_end": False}
        self.assertEqual(compat.verdict({}, {**ended, "signal": "SIGSEGV"}, ""), ("crash", "SIGSEGV after step 1"))
        self.assertEqual(compat.verdict({}, {**ended, "exit": 1, "crash": "c"}, ""), ("crash", "exit status 1 after step 1"))

    def test_crash_lines(self):
        for line in ("*** Terminating app due to uncaught exception 'NSRangeException', reason: 'beyond bounds'",
                     "2026-12-29 VLC[12]: Exception NSInvalidArgumentException, reason: '+[A b]: unrecognized selector'",
                     "libc++abi: terminating due to uncaught exception of type NSException",
                     "bitten: crashed: signal 11 (SIGSEGV), code 1, address 0x20, thread 3",
                     "render-process-gone { reason: 'crashed', exitCode: 11 }"):
            self.assertTrue(compat.CRASH.search("starting\n" + line + "\nmore\n"), line)
        for line in ("bitten: display: windows on X11 display :78", "process-gone { reason: 'killed', exitCode: 15 }",
                     "The promise rejected with the reason:", "Initialized with autoUploadCrashDumps: false",
                     "bitten: exits with status 0"):
            self.assertIsNone(compat.CRASH.search(line + "\n"), line)

    def test_errors(self):
        text = ("bitten: fatal: objc: -[NSWindow foo:]: unrecognized selector sent to instance 0x5648a0501460\n"
                "bitten: fatal: unimplemented Darwin symbol called: _pthread_atfork\n")
        self.assertEqual(compat.errors_in(text), [{"kind": "missing-symbol", "what": "_pthread_atfork"},
                                                  {"kind": "missing-selector", "what": "-[NSWindow foo:]"}])
        java = 'Exception in thread "main" java.lang.RuntimeException: java.util.ConcurrentModificationException'
        self.assertEqual(compat.errors_in(java + "\n\tat a.B.c(B.java:1)\n"), [{"kind": "exception", "what": java}])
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

    # A program with a display of its own: a notice, and what the test has it do on the input it gets.
    DISPLAY = """
        import json, os, signal, socket, struct, time
        def show(window, title, shade, flags=0):
            pixels = bytes((shade + i) % 256 for i in range(16 * 8 * 4))
            head = struct.pack("<BIiiIIIiI", 1, window, 0, 0, 16, 8, flags, 0, 1)
            data = head + struct.pack("<H", len(title)) + title.encode() + pixels
            client.sendall(struct.pack(">BBH", 0x82, 126, len(data)) + data)
        def close(window):
            client.sendall(struct.pack("<BBBI", 0x82, 5, 2, window))
        def event():
            size = f.read(6)[1] & 127
            return json.loads(f.read(size))
        server = socket.create_server(("127.0.0.1", 0))
        print(f"bitten: windows at http://localhost:{server.getsockname()[1]}/", file=sys.stderr, flush=True)
        client, _ = server.accept()
        f = client.makefile("rb")
        while f.readline() != b"\\r\\n":
            pass
        client.sendall(b"HTTP/1.1 101 Switching Protocols\\r\\n\\r\\n")
        show(1, "Notice", 0)
        """
    PRESS = {"window": "Notice", "size": [16, 8], "click": [3, -2], "closes": True, "opens": "Main"}

    def step(self, script, *steps, seconds=3):
        return self.run_with(self.DISPLAY + script, seconds, kind="gui", settle=0.5, then=list(steps))[0]

    def test_step(self):
        """A press goes to its window and what it opens is waited for; an offer that is not made is passed over."""
        result = self.step("""
        got = [event() for _ in range(3)]
        assert [(e["t"], e["w"], e["x"], e["y"]) for e in got] == [(t, 1, 3, 6) for t in ("move", "down", "up")]
        close(1)
        time.sleep(1)
        show(2, "Main", 9)
        typed = [event() for _ in range(6)]
        assert [(e["k"], e["c"], e["m"]) for e in typed[::2]] == [(4, "H", 1 << 17), (34, "i", 0), (36, "\\r", 0)], typed
        show(2, "Main", 10)
        time.sleep(60)
        """, {"window": "Software Update", "maybe": True, "click": [1, 1]}, self.PRESS, {"window": "Main", "type": "Hi\r"})
        self.assertEqual((result["verdict"], result["detail"]), ("works", ""), result["run"])
        self.assertEqual([s.get("skipped", False) for s in result["run"]["steps"]], [True, False, False])
        self.assertEqual([w["title"] for w in result["run"]["windows"]], ["Main"])

    def test_crash_after_step(self):
        result = self.step("""
        event()
        os.kill(os.getpid(), signal.SIGSEGV)
        """, self.PRESS)
        self.assertEqual((result["verdict"], result["detail"]), ("crash", "SIGSEGV after step 1"))

    def test_crash_that_keeps_the_process(self):
        result = self.step("""
        event()
        close(1)
        show(2, "Main", 9)
        print("*** Terminating app due to uncaught exception 'E', reason: '-[A b]: unrecognized selector'", file=sys.stderr, flush=True)
        time.sleep(60)
        """, self.PRESS)
        self.assertEqual(result["verdict"], "crash")
        self.assertRegex(result["detail"], "^still running after step 1: .*reason: '-\\[A b\\]")
        self.assertIn("reason:", result["fatal"])

    def test_step_without_effect(self):
        result = self.step("time.sleep(60)", self.PRESS, seconds=1.5)
        self.assertEqual((result["verdict"], result["detail"]), ("stuck", "step 1: did not do what it should"))
        result = self.step("time.sleep(60)", {**self.PRESS, "size": [16, 9]}, seconds=1.5)
        self.assertIn("no window 'Notice'", result["detail"])

    def test_keys_only_for_the_window_meant(self):
        """Keys go to the program's key window: with an update's offer up, Return would install it."""
        result = self.step("""
        show(2, "Software Update", 9)
        while True:
            print("got", event(), flush=True)
        """, {"window": "Notice", "type": "\r"})
        self.assertEqual((result["verdict"], result["detail"]), ("stuck", "step 1: another window has the keyboard"))


if __name__ == "__main__":
    unittest.main()
