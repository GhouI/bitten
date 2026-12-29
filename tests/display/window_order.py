#!/usr/bin/env python3
"""X11 windows are stacked as the program ordered them, whichever is drawn
first, and the X focus is on its key window, but is not taken from others."""
import os
import shutil
import signal
import subprocess
import tempfile
import time
import unittest

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BUILD = os.path.join(ROOT, os.environ.get("BUILD", "build"))
TOOLS = ("Xvfb", "openbox", "xprop", "xdotool", "xev")


@unittest.skipUnless(all(map(shutil.which, TOOLS)), "needs " + ", ".join(TOOLS))
class WindowOrder(unittest.TestCase):
    def start(self, *command, **options):
        quiet = {"stdout": subprocess.DEVNULL, "stderr": subprocess.DEVNULL}
        p = subprocess.Popen(command, env=self.env, **{**quiet, **options})

        def stop():
            p.kill()
            p.wait()
        self.addCleanup(stop)
        return p

    def run_tool(self, *command):
        return subprocess.run(command, env=self.env, capture_output=True, text=True).stdout

    def windows(self, name):
        value = self.run_tool("xprop", "-root", name).partition("#")[2]
        ids = [w.strip() for w in value.split(",") if int(w.strip() or "0", 16)]
        return [self.run_tool("xprop", "-id", w, "WM_NAME").partition('"')[2].rpartition('"')[0] for w in ids]

    def state(self):
        """The windows, the top one last, the active one, and the one with the X focus."""
        active = self.windows("_NET_ACTIVE_WINDOW")
        return self.windows("_NET_CLIENT_LIST_STACKING"), active, self.run_tool("xdotool", "getwindowfocus", "getwindowname").split("\n")[:1]

    def expect(self, stack, active):
        want = (stack, [active], [active])
        end = time.time() + 10
        while self.state() != want and time.time() < end:
            time.sleep(0.1)
        time.sleep(0.5)                                     # and it stays so
        self.assertEqual(self.state(), want)

    def type(self, key, window):
        self.run_tool("xdotool", "key", key)
        self.assertEqual(self.app.stdout.readline(), f"{key} in {window}\n")

    def setUp(self):
        def stuck(*_):
            raise TimeoutError
        signal.signal(signal.SIGALRM, stuck)
        signal.alarm(90)
        self.addCleanup(signal.alarm, 0)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("BITTEN_") and k != "WAYLAND_DISPLAY"}
        self.env.update(BITTEN_DISPLAY="x11", HOME=tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.env["HOME"], True)
        server = self.start("Xvfb", "-displayfd", "1", "-screen", "0", "800x600x24", stdout=subprocess.PIPE, text=True)
        self.addCleanup(server.stdout.close)
        self.env["DISPLAY"] = ":" + server.stdout.readline().strip()
        self.start("openbox")
        end = time.time() + 10
        while "#" not in self.run_tool("xprop", "-root", "_NET_SUPPORTING_WM_CHECK") and time.time() < end:
            time.sleep(0.1)
        self.app = self.start(os.path.join(BUILD, "mrun"), os.path.join(BUILD, "tests/display/window_order"),
                              stdout=subprocess.PIPE, text=True)
        self.addCleanup(self.app.stdout.close)
        self.assertEqual(self.app.stdout.readline(), "main shows\n")
        self.expect(["Main", "Dialog"], "Dialog")

    def test_order_and_focus(self):
        self.type("p", "Dialog")                            # a window in front that is not key
        self.expect(["Main", "Dialog", "Palette"], "Dialog")
        self.type("m", "Dialog")                            # another becomes key
        self.expect(["Dialog", "Palette", "Main"], "Main")
        self.type("d", "Main")
        self.assertEqual(self.app.stdout.readline(), "dialog is key\n")
        self.expect(["Palette", "Main", "Dialog"], "Dialog")
        self.type("c", "Dialog")                            # the key window goes: the next takes over
        self.expect(["Palette", "Main"], "Main")
        self.type("x", "Main")

    def test_focus_is_not_taken(self):
        self.type("d", "Dialog")
        self.type("m", "Dialog")
        self.start("xev")
        end = time.time() + 10
        while self.windows("_NET_ACTIVE_WINDOW") != ["Event Tester"] and time.time() < end:
            time.sleep(0.1)
        self.assertEqual(self.app.stdout.readline(), "dialog is key\n")
        time.sleep(1)
        self.assertEqual(self.windows("_NET_ACTIVE_WINDOW"), ["Event Tester"])
        self.run_tool("xdotool", "search", "--name", "^Main$", "windowactivate")
        self.expect(["Event Tester", "Main", "Dialog"], "Dialog")   # back in the program: its key window


if __name__ == "__main__":
    unittest.main()
