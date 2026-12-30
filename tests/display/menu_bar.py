import ctypes
import os
import signal
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

BUILD = Path(__file__).resolve().parents[2] / os.environ.get("BUILD", "build")


@unittest.skipUnless(all(shutil.which(tool) for tool in ("Xvfb", "xdotool", "xprop")), "requires X11 tools")
class MenuBar(unittest.TestCase):
    def spawn(self, *args):
        p = subprocess.Popen(args, env=self.env, stdout=subprocess.PIPE, stdin=subprocess.PIPE, text=True,
                             stderr=subprocess.DEVNULL if args[0] == "Xvfb" else None)
        self.addCleanup(p.stdin.close)
        self.addCleanup(p.stdout.close)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        return p

    def x(self, *args):
        return subprocess.run(["xdotool", *map(str, args)], env=self.env, capture_output=True, text=True).stdout.strip()

    def workarea(self, top):
        subprocess.run(["xprop", "-root", "-f", "_NET_WORKAREA", "32c", "-set", "_NET_WORKAREA",
                        f"12, {top}, 600, {340 - top}"], env=self.env, check=True)

    def bar(self, geometry):
        end = time.monotonic() + 6
        while time.monotonic() < end:
            self.assertIsNone(self.app.poll())
            window = self.x("search", "--onlyvisible", "--name", "^Menu Bar$")
            if not window and not geometry:
                return
            if window and geometry:
                result = self.x("getwindowgeometry", "--shell", window)
                fields = dict(line.split("=") for line in result.splitlines())
                if tuple(int(fields.get(k, -1)) for k in ("X", "Y", "WIDTH", "HEIGHT")) == geometry:
                    return window
            time.sleep(.05)
        self.fail(f"menu bar never reached {geometry}: {self.x('getwindowgeometry', window) if window else 'not mapped'}")

    def expect(self, line):
        signal.alarm(6)
        try:
            self.assertEqual(self.app.stdout.readline().strip(), line)
        finally:
            signal.alarm(0)

    def setUp(self):
        def stuck(*_):
            raise TimeoutError("waiting for a menu action")
        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, stuck))
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("BITTEN_")}
        server = self.spawn("Xvfb", "-displayfd", "1", "-noreset", "-screen", "0", "640x360x24")
        self.env.update(HOME=home.name, BITTEN_DISPLAY="x11", DISPLAY=":" + server.stdout.readline().strip())
        self.workarea(20)
        self.app = self.spawn(BUILD / "mrun", BUILD / "tests/display/menu_bar")
        self.bar((12, 20, 600, 25))
        self.x("search", "--name", "^Probe$", "windowfocus")

    def test_tracking(self):
        self.x("mousemove", 40, 30, "mousedown", 1, "sleep", .15, "mousemove", 65, 61, "mouseup", 1)
        self.expect("open App")
        self.expect("choice App 1 Probe")
        self.x("mousemove", 40, 30, "click", 1, "key", "Down", "Down", "Right", "Return")
        self.expect("open App")
        self.expect("open More")
        self.expect("choice More 3 Probe")
        self.x("mousemove", 40, 30, "click", 1, "key", "Right", "Right", "Up", "Return")
        self.expect("open App")
        self.expect("open File")
        self.expect("open Edit")
        self.expect("choice Edit 69 Probe")
        self.x("mousemove", 572, 30, "click", 1, "key", "Down", "Return")
        self.expect("open Status")
        self.expect("choice Status 5 Probe")
        self.x("key", "r")
        self.expect("frame 12 20 600 295 25")
        self.x("mousemove", 40, 30, "click", 1, "key", "Right", "Escape", "super+j")
        self.expect("open App")
        self.expect("open Edit")
        self.expect("choice App 1 Probe")

    def test_live_update(self):
        self.x("key", "m")
        self.expect("frame 12 20 600 295 25")
        self.x("mousemove", 40, 30, "click", 1)
        self.expect("open App")
        self.x("mousemove", 65, 137, "click", 1)
        self.expect("choice App 70 Probe")

    def test_status_only(self):
        full = self.bar((12, 20, 600, 25))
        self.x("key", "t")
        self.expect("frame 12 20 600 295 25")
        strip = self.bar((536, 20, 76, 25))
        self.assertNotEqual(strip, full)
        self.x("mousemove", 572, 30, "click", 1, "key", "Down", "Return")
        self.expect("open Status")
        self.expect("choice Status 5 Probe")
        self.x("key", "u")
        self.expect("frame 12 20 600 295 25")
        self.assertNotEqual(self.bar((12, 20, 600, 25)), strip)

    def second_client(self):
        self.lib = ctypes.CDLL("libX11.so.6")
        self.lib.XOpenDisplay.restype = ctypes.c_void_p
        self.client = ctypes.c_void_p(self.lib.XOpenDisplay(self.env["DISPLAY"].encode()))
        self.assertTrue(self.client)
        self.addCleanup(self.lib.XCloseDisplay, self.client)
        self.lib.XDefaultRootWindow.restype = ctypes.c_ulong
        self.root = ctypes.c_ulong(self.lib.XDefaultRootWindow(self.client))

    def grabs(self):
        pointer = self.lib.XGrabPointer(self.client, self.root, 0, 0, 1, 1, 0, 0, 0)
        keyboard = self.lib.XGrabKeyboard(self.client, self.root, 0, 1, 1, 0)
        self.lib.XUngrabPointer(self.client, 0)
        self.lib.XUngrabKeyboard(self.client, 0)
        self.lib.XSync(self.client, 0)
        return pointer, keyboard

    def test_stalled_submenu(self):
        self.second_client()
        self.x("key", "b", "mousemove", 40, 30, "click", 1, "key", "Down", "Down", "Right")
        self.expect("frame 12 20 600 295 25")
        self.expect("open App")
        self.expect("open More")
        self.assertEqual(self.grabs(), (1, 1))
        time.sleep(2.5)
        self.assertEqual(self.grabs(), (0, 0))
        self.app.stdin.write("\n")
        self.app.stdin.flush()
        self.x("key", "n")
        self.expect("frame 12 20 600 295 25")
        self.x("mousemove", 40, 30, "click", 1, "key", "Down", "Return")
        self.expect("open App")
        self.expect("choice App 1 Probe")

    def test_keyboard_unavailable(self):
        self.second_client()
        self.assertEqual(self.lib.XGrabKeyboard(self.client, self.root, 0, 1, 1, 0), 0)
        self.x("mousemove", 40, 30, "click", 1)
        self.expect("open App")
        time.sleep(.2)
        self.assertEqual(self.grabs(), (0, 0))
        self.x("key", "n")
        self.expect("frame 12 20 600 295 25")

    def test_layout(self):
        self.workarea(40)
        self.bar((12, 40, 600, 25))
        for hide, show in (("h", "s"), ("p", "n"), ("f", "f")):
            self.x("key", hide)
            self.expect("frame 12 20 600 300 25")
            self.bar(None)
            self.x("search", "--name", "^Probe$", "windowfocus", "key", show)
            self.expect("frame 12 20 600 275 25")
            self.bar((12, 40, 600, 25))

    def test_auto_hide(self):
        self.x("mousemove", 400, 160, "key", "a")
        self.expect("frame 12 20 600 320 25")
        self.bar((12, 20, 600, 1))
        self.x("mousemove", 45, 20)
        self.bar((12, 20, 600, 25))
        self.x("mousemove", 45, 31, "click", 1, "mousemove", 55, 61)
        self.expect("open App")
        self.x("click", 1)
        self.expect("choice App 1 Probe")
        self.bar((12, 20, 600, 1))


if __name__ == "__main__":
    unittest.main()
