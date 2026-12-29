#!/usr/bin/env python3
"""End-to-end tests for native Wayland and X11 MIT-SHM display backends."""
import array
import ctypes
import ctypes.util
import mmap
import os
import shutil
import socket
import struct
import subprocess
import tempfile
import threading
import time
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MRUN = os.path.join(ROOT, "build", "mrun")

PROBE_C = r"""
#include "darwin.h"

struct event {
    uint32_t type, window;
    double x, y, dx, dy;
    uint32_t button, modifiers, key_code;
    char characters[32];
    double width, height;
};

int usleep(unsigned int);
int bitten_display_present(uint32_t id, const void *pixels, size_t w, size_t h,
                           size_t row_bytes, uint32_t info, double x, double y, const char *title);
int bitten_display_present_rect(uint32_t id, const void *pixels, size_t w, size_t h,
                                size_t row_bytes, uint32_t info, double x, double y,
                                const char *title, size_t rx, size_t ry, size_t rw, size_t rh);
int bitten_display_next_event(struct event *out);
void bitten_display_close(uint32_t id);

int main(void) {
    uint8_t px[16 * 16 * 4];
    for (int i = 0; i < 16 * 16; i++) {
        px[i*4 + 0] = 0x11; /* B */
        px[i*4 + 1] = 0x22; /* G */
        px[i*4 + 2] = 0xee; /* R */
        px[i*4 + 3] = 0xff; /* A */
    }
    /* kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little = 2 | 0x2000 */
    if (bitten_display_present(1, px, 16, 16, 16 * 4, 2 | 0x2000, 10, 20, "NativeProbe") != 0)
        return 2;
    usleep(50000);
    /* Dirty rect update: make top-left 4x4 green */
    for (int r = 0; r < 4; r++)
        for (int c = 0; c < 4; c++) {
            int i = r * 16 + c;
            px[i*4 + 0] = 0x00; px[i*4 + 1] = 0xcc; px[i*4 + 2] = 0x00; px[i*4 + 3] = 0xff;
        }
    if (bitten_display_present_rect(1, px, 16, 16, 16 * 4, 2 | 0x2000, 10, 20, "NativeProbe", 0, 0, 4, 4) != 0)
        return 3;

    int got_down = 0, got_key = 0, got_close = 0;
    for (int i = 0; i < 150 && !(got_down && got_key && got_close); i++) {
        struct event e;
        while (bitten_display_next_event(&e)) {
            printf("EV type=%u win=%u x=%.0f y=%.0f btn=%u key=%u ch=%s\n",
                   e.type, e.window, e.x, e.y, e.button, e.key_code, e.characters);
            if (e.type == 1) got_down = 1;
            if (e.type == 6 && e.characters[0] == 'a') got_key = 1;
            if (e.type == 8) got_close = 1;
        }
        usleep(20000);
    }
    bitten_display_close(1);
    usleep(30000);
    printf("SUMMARY down=%d key=%d close=%d\n", got_down, got_key, got_close);
    return 0;
}
"""

# A see-through window: clear on the left, half red in the middle, blue on the right.
CLEAR_C = r"""
#include "darwin.h"

int usleep(unsigned int);
int bitten_display_set_style(uint32_t id, uint32_t flags, int32_t level);
int bitten_display_present(uint32_t id, const void *pixels, size_t w, size_t h,
                           size_t row_bytes, uint32_t info, double x, double y, const char *title);

int main(void) {
    static uint32_t px[30 * 30];
    for (int i = 0; i < 30 * 30; i++) px[i] = i % 30 < 10 ? 0 : i % 30 < 20 ? 0xc0c00000 : 0xff0000ff;
    if (bitten_display_present(1, px, 30, 30, 30 * 4, 2 | 0x2000, 40, 50, "") != 0) return 2;
    bitten_display_set_style(1, 1 | 2, 101);
    for (int i = 0; i < 40; i++) {
        bitten_display_present(1, px, 30, 30, 30 * 4, 2 | 0x2000, 40, 50, "");
        usleep(50000);
    }
    return 0;
}
"""


def compile_probe(tmpdir, name="probe", source=PROBE_C):
    src = os.path.join(tmpdir, f"{name}.c")
    obj = os.path.join(tmpdir, f"{name}.o")
    exe = os.path.join(tmpdir, name)
    with open(src, "w") as f:
        f.write(source)
    subprocess.check_call([
        "clang", "-target", "x86_64-apple-macos11", "-O1", "-ffreestanding",
        "-fno-builtin", "-nostdinc", f"-I{ROOT}/tests/include",
        "-fno-stack-protector", "-c", "-o", obj, src,
    ])
    subprocess.check_call([
        "ld64.lld", "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0",
        "-e", "_main", f"-L{ROOT}/build/sdk", "-lSystem", "-o", exe, obj,
    ])
    return exe


def wl_pack_str(s):
    b = s.encode("utf-8") + b"\x00"
    pad = (4 - (len(b) % 4)) % 4
    return struct.pack("<I", len(b)) + b + b"\x00" * pad


def wl_send(conn, obj, op, payload=b""):
    size = 8 + len(payload)
    conn.sendall(struct.pack("<II", obj, (size << 16) | op) + payload)


class MockWaylandServer:
    """Minimal Wayland compositor implementing core + xdg-shell + wl_seat."""

    def __init__(self, sock_path):
        self.sock_path = sock_path
        self.srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.srv.bind(sock_path)
        self.srv.listen(1)
        self.srv.settimeout(5.0)
        self.events = []
        self.shm_pixels = []
        self.ack_count = 0
        self.pong_count = 0
        self.damage_rects = []
        self.titles = []
        self._stop = threading.Event()
        self.thread = threading.Thread(target=self._run, daemon=True)
        self.thread.start()

    def _run(self):
        try:
            conn, _ = self.srv.accept()
        except socket.timeout:
            return
        conn.settimeout(2.0)
        buf = bytearray()
        fds = []
        objs = {}  # id -> kind
        pools = {}  # pool_id -> (fd, size)
        bufs = {}  # buf_id -> (pool_id, offset, w, h, stride, fmt)
        surface_id = None
        xdg_surf_id = None
        toplevel_id = None
        pointer_id = None
        keyboard_id = None
        input_sent = False

        try:
            while not self._stop.is_set():
                try:
                    data, ancdata, _, _ = conn.recvmsg(4096, socket.CMSG_SPACE(16 * 4))
                except socket.timeout:
                    break
                if not data:
                    break
                for cmsg_level, cmsg_type, cmsg_data in ancdata:
                    if cmsg_level == socket.SOL_SOCKET and cmsg_type == socket.SCM_RIGHTS:
                        a = array.array("i")
                        a.frombytes(cmsg_data[:len(cmsg_data) - (len(cmsg_data) % a.itemsize)])
                        fds.extend(a)
                buf.extend(data)
                while len(buf) >= 8:
                    obj, word1 = struct.unpack_from("<II", buf, 0)
                    op = word1 & 0xFFFF
                    size = word1 >> 16
                    if len(buf) < size:
                        break
                    payload = bytes(buf[8:size])
                    del buf[:size]
                    kind = "wl_display" if obj == 1 else objs.get(obj, "")

                    if kind == "wl_display" and op == 1:  # get_registry
                        reg_id, = struct.unpack_from("<I", payload, 0)
                        objs[reg_id] = "wl_registry"
                        for name, iface, ver in [
                            (1, "wl_compositor", 4),
                            (2, "wl_shm", 1),
                            (3, "xdg_wm_base", 2),
                            (4, "wl_seat", 5),
                        ]:
                            wl_send(conn, reg_id, 0, struct.pack("<I", name) + wl_pack_str(iface) + struct.pack("<I", ver))
                    elif kind == "wl_display" and op == 0:  # sync
                        cb_id, = struct.unpack_from("<I", payload, 0)
                        wl_send(conn, cb_id, 0, struct.pack("<I", 1))
                    elif kind == "wl_registry" and op == 0:  # bind
                        name, slen = struct.unpack_from("<II", payload, 0)
                        swords = (slen + 3) // 4
                        iface = payload[8:8 + slen - 1].decode("utf-8")
                        ver, new_id = struct.unpack_from("<II", payload, 8 + swords * 4)
                        objs[new_id] = iface
                        if iface == "wl_seat":
                            wl_send(conn, new_id, 0, struct.pack("<I", 3))  # pointer + keyboard
                        elif iface == "xdg_wm_base":
                            wl_send(conn, new_id, 0, struct.pack("<I", 42))  # ping
                    elif kind == "wl_seat" and op == 0:
                        pointer_id, = struct.unpack_from("<I", payload, 0)
                        objs[pointer_id] = "wl_pointer"
                    elif kind == "wl_seat" and op == 1:
                        keyboard_id, = struct.unpack_from("<I", payload, 0)
                        objs[keyboard_id] = "wl_keyboard"
                    elif kind == "wl_compositor" and op == 0:
                        surface_id, = struct.unpack_from("<I", payload, 0)
                        objs[surface_id] = "wl_surface"
                    elif kind == "xdg_wm_base" and op == 2:
                        xdg_surf_id, sid = struct.unpack_from("<II", payload, 0)
                        objs[xdg_surf_id] = "xdg_surface"
                    elif kind == "xdg_wm_base" and op == 3:
                        self.pong_count += 1
                    elif kind == "xdg_surface" and op == 1:
                        toplevel_id, = struct.unpack_from("<I", payload, 0)
                        objs[toplevel_id] = "xdg_toplevel"
                    elif kind == "xdg_surface" and op == 4:
                        self.ack_count += 1
                    elif kind == "xdg_toplevel" and op == 2:
                        slen, = struct.unpack_from("<I", payload, 0)
                        self.titles.append(payload[4:4 + slen - 1].decode("utf-8"))
                    elif kind == "wl_shm" and op == 0:
                        pool_id, sz = struct.unpack_from("<II", payload, 0)
                        objs[pool_id] = "wl_shm_pool"
                        pfd = fds.pop(0)
                        pools[pool_id] = (pfd, sz)
                    elif kind == "wl_shm_pool" and op == 0:
                        bid, off, w, h, stride, fmt = struct.unpack_from("<IIIIII", payload, 0)
                        objs[bid] = "wl_buffer"
                        bufs[bid] = (obj, off, w, h, stride, fmt)
                    elif kind == "wl_surface" and op == 1:  # attach
                        bid, bx, by = struct.unpack_from("<Iii", payload, 0)
                        if bid in bufs:
                            pid, off, w, h, stride, fmt = bufs[bid]
                            pfd, psz = pools[pid]
                            mm = mmap.mmap(pfd, psz, prot=mmap.PROT_READ)
                            # Sample pixel (0,0) and pixel (8,8) as little-endian XRGB8888
                            p0, = struct.unpack_from("<I", mm, 0)
                            p8, = struct.unpack_from("<I", mm, (8 * w + 8) * 4)
                            mm.close()
                            self.shm_pixels.append((w, h, p0, p8))
                            wl_send(conn, bid, 0)  # release
                    elif kind == "wl_surface" and op == 2:  # damage
                        rx, ry, rw, rh = struct.unpack_from("<iiii", payload, 0)
                        self.damage_rects.append((rx, ry, rw, rh))
                    elif kind == "wl_surface" and op == 6:  # commit
                        if xdg_surf_id and self.ack_count == 0:
                            wl_send(conn, toplevel_id, 0, struct.pack("<iiI", 16, 16, 0))
                            wl_send(conn, xdg_surf_id, 0, struct.pack("<I", 7))
                        elif len(self.shm_pixels) >= 2 and not input_sent:
                            input_sent = True
                            if pointer_id and surface_id:
                                wl_send(conn, pointer_id, 0, struct.pack("<IIii", 1, surface_id, 5 << 8, 6 << 8))
                                wl_send(conn, pointer_id, 3, struct.pack("<IIII", 2, 10, 0x110, 1))
                            if keyboard_id and surface_id:
                                wl_send(conn, keyboard_id, 1, struct.pack("<III", 3, surface_id, 0))
                                wl_send(conn, keyboard_id, 3, struct.pack("<IIII", 4, 20, 30, 1))  # evdev 30 = 'a'
                            if toplevel_id:
                                wl_send(conn, toplevel_id, 1)  # close
        finally:
            for pfd, _ in pools.values():
                try:
                    os.close(pfd)
                except OSError:
                    pass
            conn.close()
            self.srv.close()

    def stop(self):
        self._stop.set()
        self.thread.join(timeout=3.0)


class TestNativeDisplayBackends(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmpdir = tempfile.mkdtemp(prefix="bitten-disp-test-")
        cls.probe = compile_probe(cls.tmpdir)

    @classmethod
    def tearDownClass(cls):
        shutil.rmtree(cls.tmpdir, ignore_errors=True)

    def test_wayland_auto_detect_shm_damage_and_input(self):
        sock_name = "wayland-bitten-test"
        sock_path = os.path.join(self.tmpdir, sock_name)
        srv = MockWaylandServer(sock_path)
        env = os.environ.copy()
        env.pop("BITTEN_DISPLAY", None)
        env.pop("BITTEN_DISPLAY_PORT", None)
        env.pop("DISPLAY", None)
        env["XDG_RUNTIME_DIR"] = self.tmpdir
        env["WAYLAND_DISPLAY"] = sock_name
        try:
            res = subprocess.run([MRUN, self.probe], env=env, capture_output=True, text=True, timeout=10)
        finally:
            srv.stop()
        self.assertEqual(res.returncode, 0, f"stderr={res.stderr}\nstdout={res.stdout}")
        self.assertIn("windows natively on Wayland", res.stderr)
        self.assertIn("SUMMARY down=1 key=1 close=1", res.stdout)
        self.assertEqual(srv.pong_count, 1)
        self.assertEqual(srv.ack_count, 1)
        self.assertIn("NativeProbe", srv.titles)
        # First frame: 16x16 full red (R=0xee, G=0x22, B=0x11 -> 0xffee2211)
        self.assertGreaterEqual(len(srv.shm_pixels), 2)
        w0, h0, p0, p8 = srv.shm_pixels[0]
        self.assertEqual((w0, h0), (16, 16))
        self.assertEqual(p0, 0xFFEE2211)
        self.assertEqual(p8, 0xFFEE2211)
        # Second frame: dirty rect (0,0,4,4) turned green (0xff00cc00), pixel (8,8) untouched red
        w1, h1, q0, q8 = srv.shm_pixels[1]
        self.assertEqual((w1, h1), (16, 16))
        self.assertEqual(q0, 0xFF00CC00)
        self.assertEqual(q8, 0xFFEE2211)
        self.assertIn((0, 0, 4, 4), srv.damage_rects)

    @unittest.skipUnless(shutil.which("Xvfb"), "Xvfb not installed")
    def test_x11_mit_shm_auto_detect(self):
        disp = ":97"
        xvfb = subprocess.Popen(
            ["Xvfb", disp, "-screen", "0", "320x240x24"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        time.sleep(0.4)
        env = os.environ.copy()
        env.pop("BITTEN_DISPLAY", None)
        env.pop("BITTEN_DISPLAY_PORT", None)
        env.pop("WAYLAND_DISPLAY", None)
        env["DISPLAY"] = disp
        try:
            # Probe exits after ~3s without input events, which still verifies MIT-SHM + dirty rect blit
            res = subprocess.run([MRUN, self.probe], env=env, capture_output=True, text=True, timeout=10)
        finally:
            xvfb.terminate()
            xvfb.wait(timeout=3)
        self.assertEqual(res.returncode, 0, f"stderr={res.stderr}\nstdout={res.stdout}")
        self.assertIn("windows on X11 display :97 (MIT-SHM)", res.stderr)

    @unittest.skipUnless(shutil.which("Xvfb") and ctypes.util.find_library("X11"), "Xvfb not installed")
    def test_x11_see_through(self):
        """Clear pixels show what is behind, with nothing to blend them; a compositor gets the whole window."""
        x = ctypes.CDLL(ctypes.util.find_library("X11"))
        window, pointer = ctypes.c_ulong, ctypes.c_void_p
        for name, result, args in [
            ("XOpenDisplay", pointer, [ctypes.c_char_p]), ("XDefaultRootWindow", window, [pointer]),
            ("XSetWindowBackground", ctypes.c_int, [pointer, window, ctypes.c_ulong]), ("XClearWindow", ctypes.c_int, [pointer, window]),
            ("XInternAtom", ctypes.c_ulong, [pointer, ctypes.c_char_p, ctypes.c_int]),
            ("XCreateSimpleWindow", window, [pointer, window] + [ctypes.c_int] * 2 + [ctypes.c_uint] * 3 + [ctypes.c_ulong] * 2),
            ("XSetSelectionOwner", ctypes.c_int, [pointer, ctypes.c_ulong, window, ctypes.c_ulong]),
            ("XSync", ctypes.c_int, [pointer, ctypes.c_int]), ("XCloseDisplay", ctypes.c_int, [pointer]),
            ("XGetImage", pointer, [pointer, window] + [ctypes.c_int] * 2 + [ctypes.c_uint] * 2 + [ctypes.c_ulong, ctypes.c_int]),
            ("XGetPixel", ctypes.c_ulong, [pointer, ctypes.c_int, ctypes.c_int]),
        ]:
            getattr(x, name).restype, getattr(x, name).argtypes = result, args
        probe = compile_probe(self.tmpdir, "clear", CLEAR_C)
        disp = ":98"
        xvfb = subprocess.Popen(["Xvfb", disp, "-screen", "0", "320x240x24"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            time.sleep(0.4)
            dpy = x.XOpenDisplay(disp.encode())
            self.assertTrue(dpy)
            root = x.XDefaultRootWindow(dpy)
            x.XSetWindowBackground(dpy, root, 0x00FF00)
            x.XClearWindow(dpy, root)
            env = {k: v for k, v in os.environ.items() if k not in ("BITTEN_DISPLAY", "BITTEN_DISPLAY_PORT", "WAYLAND_DISPLAY")}
            env["DISPLAY"] = disp

            def pixels():
                x.XSync(dpy, 0)
                run = subprocess.Popen([MRUN, probe], env=env, stderr=subprocess.DEVNULL)
                try:
                    time.sleep(1.2)
                    image = x.XGetImage(dpy, root, 40, 50, 30, 30, 0xFFFFFFFF, 2)
                    return [x.XGetPixel(image, at, 15) & 0xFFFFFF for at in (5, 15, 25)]
                finally:
                    run.wait(timeout=10)

            self.assertEqual(pixels(), [0x00FF00, 0xFF0000, 0x0000FF])
            owner = x.XCreateSimpleWindow(dpy, root, 0, 0, 1, 1, 0, 0, 0)
            x.XSetSelectionOwner(dpy, x.XInternAtom(dpy, b"_NET_WM_CM_S0", 0), owner, 0)
            self.assertEqual(pixels(), [0x000000, 0xC00000, 0x0000FF])
            x.XCloseDisplay(dpy)
        finally:
            xvfb.terminate()
            xvfb.wait(timeout=3)


if __name__ == "__main__":
    unittest.main()
