#!/usr/bin/env python3
"""Where X11 windows are: a program moves one, the user moves one, and the
title bar a window manager adds does not push it down."""
import ctypes
import ctypes.util
import os
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BUILD = os.path.join(ROOT, os.environ.get("BUILD", "build"))
WIN_GRAVITY, STATIC = 1 << 9, 10


class Hints(ctypes.Structure):
    _fields_ = [("flags", ctypes.c_long)] + [(f"n{i}", ctypes.c_int) for i in range(16)] + [("win_gravity", ctypes.c_int)]


@unittest.skipUnless(shutil.which("Xvfb") and ctypes.util.find_library("X11"), "needs Xvfb and libX11")
class X11Moves(unittest.TestCase):
    def setUp(self):
        self.x = x = ctypes.CDLL(ctypes.util.find_library("X11"))
        window, pointer, number, ref = ctypes.c_ulong, ctypes.c_void_p, ctypes.c_int, ctypes.POINTER
        for name, result, args in [
            ("XOpenDisplay", pointer, [ctypes.c_char_p]), ("XDefaultRootWindow", window, [pointer]),
            ("XQueryTree", number, [pointer, window, ref(window), ref(window), ref(ref(window)), ref(ctypes.c_uint)]),
            ("XTranslateCoordinates", number, [pointer, window, window, number, number, ref(number), ref(number), ref(window)]),
            ("XMoveWindow", number, [pointer, window, number, number]), ("XSync", number, [pointer, number]),
            ("XGetWMNormalHints", number, [pointer, window, ref(Hints), ref(ctypes.c_long)]), ("XCloseDisplay", number, [pointer]),
        ]:
            getattr(x, name).restype, getattr(x, name).argtypes = result, args
        server = subprocess.Popen(["Xvfb", "-displayfd", "1", "-screen", "0", "320x240x24"], stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True)
        self.addCleanup(server.stdout.close)
        self.addCleanup(server.wait)
        self.addCleanup(server.terminate)
        self.display = ":" + server.stdout.readline().strip()
        self.dpy = x.XOpenDisplay(self.display.encode())
        self.assertTrue(self.dpy)
        self.addCleanup(x.XCloseDisplay, self.dpy)
        self.root = x.XDefaultRootWindow(self.dpy)

    def find(self):
        a, b, children, n = ctypes.c_ulong(), ctypes.c_ulong(), ctypes.POINTER(ctypes.c_ulong)(), ctypes.c_uint()
        end = time.time() + 10
        while time.time() < end:
            self.x.XQueryTree(self.dpy, self.root, a, b, children, n)
            if n.value:
                return children[0]
            time.sleep(0.05)
        self.fail("no window")

    def expect(self, window, want):
        px, py, child, end = ctypes.c_int(), ctypes.c_int(), ctypes.c_ulong(), time.time() + 5
        while True:
            self.x.XTranslateCoordinates(self.dpy, window, self.root, 0, 0, px, py, child)
            if (px.value, py.value) == want or time.time() > end:
                break
            time.sleep(0.05)
        self.assertEqual((px.value, py.value), want)

    def test_moves(self):
        home = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, home, True)
        env = {k: v for k, v in os.environ.items() if not k.startswith("BITTEN_") and k != "WAYLAND_DISPLAY"}
        env.update(BITTEN_DISPLAY="x11", DISPLAY=self.display, HOME=home)
        with subprocess.Popen([os.path.join(BUILD, "mrun"), os.path.join(BUILD, "tests/display/x11_moves")], env=env, text=True,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as app:
            def say(line):
                app.stdin.write(line + "\n")
                app.stdin.flush()
                return app.stdout.readline().strip()
            try:
                self.assertEqual(app.stdout.readline(), "shown\n")
                window = self.find()
                self.expect(window, (40, 50))
                hints, supplied = Hints(), ctypes.c_long()
                self.assertTrue(self.x.XGetWMNormalHints(self.dpy, window, hints, supplied))
                self.assertTrue(hints.flags & WIN_GRAVITY)
                self.assertEqual(hints.win_gravity, STATIC)
                say("90 70")
                self.expect(window, (90, 70))
                self.x.XMoveWindow(self.dpy, window, 20, 30)
                self.x.XSync(self.dpy, 0)
                self.assertEqual(say("follow"), "20 30")
                self.expect(window, (20, 30))
                say("90 70")
                self.expect(window, (90, 70))
                say("20 30")    # where the user had it: the program's own move this time
                self.expect(window, (20, 30))
            finally:
                app.kill()


if __name__ == "__main__":
    unittest.main()
