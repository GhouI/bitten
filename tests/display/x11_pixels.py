#!/usr/bin/env python3
"""What X11 windows show, to the byte: opaque, partly clear and clear pixels in
runs of every length, in windows that are opaque, cut out and blended."""
import ctypes
import ctypes.util
import os
import random
import shutil
import subprocess
import tempfile
import time
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BUILD = os.path.join(ROOT, os.environ.get("BUILD", "build"))
WIDTH, HEIGHT, X, Y = 101, 60, 40, 50
PART = (13, 7, 70, 41)
BACKGROUND = 0x00FF00
BORDERLESS, TRANSPARENT = 1, 2


def picture(rng):
    """Premultiplied (red, green, blue, alpha), in runs of one kind."""
    out = []
    while len(out) < WIDTH * HEIGHT:
        kind = rng.randrange(4)
        for _ in range(rng.randint(1, rng.choice((4, 40)))):
            a = 255 if kind < 2 else rng.randrange(256) if kind == 2 else 0
            out.append(tuple(rng.randint(0, a) for _ in range(3)) + (a,))
    return out[:WIDTH * HEIGHT]


def straight(p):
    a = p[3]
    return p[:3] if a in (0, 255) else tuple(min(255, (c * 510 + a) // (2 * a)) for c in p[:3])


def packed(rgb):
    return rgb[0] << 16 | rgb[1] << 8 | rgb[2]


SHOWN = {   # what each kind of window makes of a pixel
    "opaque": lambda p: packed([(c * p[3] + 0xEC * (255 - p[3])) // 255 for c in straight(p)]),
    "cut out": lambda p: packed(straight(p)) if p[3] >= 128 else BACKGROUND,
    "blended": lambda p: packed([c * p[3] // 255 for c in straight(p)]),
}


@unittest.skipUnless(shutil.which("Xvfb") and ctypes.util.find_library("X11"), "needs Xvfb and libX11")
class X11Pixels(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir, True)
        self.x = ctypes.CDLL(ctypes.util.find_library("X11"))
        window, pointer, number = ctypes.c_ulong, ctypes.c_void_p, ctypes.c_int
        for name, result, args in [
            ("XOpenDisplay", pointer, [ctypes.c_char_p]), ("XDefaultRootWindow", window, [pointer]),
            ("XSetWindowBackground", number, [pointer, window, ctypes.c_ulong]), ("XClearWindow", number, [pointer, window]),
            ("XInternAtom", ctypes.c_ulong, [pointer, ctypes.c_char_p, number]),
            ("XSetSelectionOwner", number, [pointer, ctypes.c_ulong, window, ctypes.c_ulong]), ("XSync", number, [pointer, number]),
            ("XCreateSimpleWindow", window, [pointer, window] + [number] * 2 + [ctypes.c_uint] * 3 + [ctypes.c_ulong] * 2),
            ("XGetImage", pointer, [pointer, window] + [number] * 2 + [ctypes.c_uint] * 2 + [ctypes.c_ulong, number]),
            ("XGetPixel", ctypes.c_ulong, [pointer, number, number]), ("XCloseDisplay", number, [pointer]),
        ]:
            getattr(self.x, name).restype, getattr(self.x, name).argtypes = result, args
        server = subprocess.Popen(["Xvfb", "-displayfd", "1", "-screen", "0", "320x240x24"], stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True)
        self.addCleanup(server.stdout.close)
        self.addCleanup(server.wait)
        self.addCleanup(server.terminate)
        self.display = ":" + server.stdout.readline().strip()
        self.dpy = self.x.XOpenDisplay(self.display.encode())
        self.assertTrue(self.dpy)
        self.addCleanup(self.x.XCloseDisplay, self.dpy)
        self.root = self.x.XDefaultRootWindow(self.dpy)
        self.x.XSetWindowBackground(self.dpy, self.root, BACKGROUND)
        self.x.XClearWindow(self.dpy, self.root)
        self.x.XSync(self.dpy, 0)

    def screen(self):
        image = self.x.XGetImage(self.dpy, self.root, X, Y, WIDTH, HEIGHT, 0xFFFFFFFF, 2)
        return [self.x.XGetPixel(image, i % WIDTH, i // WIDTH) & 0xFFFFFF for i in range(WIDTH * HEIGHT)]

    def expect(self, kind, pixels):
        want = [SHOWN[kind](p) for p in pixels]
        end = time.time() + 10
        while (got := self.screen()) != want and time.time() < end:
            time.sleep(0.1)
        wrong = [(i % WIDTH, i // WIDTH, pixels[i], hex(got[i]), hex(want[i])) for i in range(len(want)) if got[i] != want[i]]
        self.assertEqual(wrong[:5], [], f"{len(wrong)} pixels")

    def show(self, kind, flags):
        rng = random.Random(kind)
        first, second = picture(rng), picture(rng)
        for name, pixels in ("first", first), ("second", second):
            with open(os.path.join(self.dir, name), "wb") as f:
                f.write(b"".join(bytes((b, g, r, a)) for r, g, b, a in pixels))
        env = {k: v for k, v in os.environ.items() if not k.startswith("BITTEN_") and k != "WAYLAND_DISPLAY"}
        env.update(BITTEN_DISPLAY="x11", DISPLAY=self.display, HOME=self.dir)
        with subprocess.Popen([os.path.join(BUILD, "mrun"), os.path.join(BUILD, "tests/display/x11_pixels"), "first", str(flags), "second",
                               *map(str, PART)], cwd=self.dir, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, text=True) as app:
            try:
                self.assertEqual(app.stdout.readline(), "whole\n")
                self.expect(kind, first)
                app.stdin.write("\n")
                app.stdin.flush()
                self.assertEqual(app.stdout.readline(), "part\n")
                x, y, w, h = PART
                self.expect(kind, [second[i] if x <= i % WIDTH < x + w and y <= i // WIDTH < y + h else p for i, p in enumerate(first)])
            finally:
                app.kill()

    def test_opaque(self):
        self.show("opaque", BORDERLESS)

    def test_cut_out(self):
        self.show("cut out", BORDERLESS | TRANSPARENT)

    def test_blended(self):
        owner = self.x.XCreateSimpleWindow(self.dpy, self.root, 0, 0, 1, 1, 0, 0, 0)
        self.x.XSetSelectionOwner(self.dpy, self.x.XInternAtom(self.dpy, b"_NET_WM_CM_S0", 0), owner, 0)
        self.x.XSync(self.dpy, 0)
        self.show("blended", BORDERLESS | TRANSPARENT)


if __name__ == "__main__":
    unittest.main()
