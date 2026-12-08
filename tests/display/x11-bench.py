"""Run with xvfb-run -a python3 tests/display/x11-bench.py (needs python-xlib)."""
import json
from pathlib import Path
import subprocess
import sys
import threading
import unittest

from Xlib import X, display


class WindowBench(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.d = display.Display()
        root = cls.d.screen().root
        cls.window = root.create_window(0, 0, 80, 80, 0, X.CopyFromParent, X.InputOutput,
                                        X.CopyFromParent, background_pixel=0,
                                        event_mask=X.KeyPressMask | X.ButtonPressMask)
        cls.window.map()
        cls.window.set_input_focus(X.RevertToParent, X.CurrentTime)
        cls.window.warp_pointer(10, 10)
        cls.d.sync()
        cls.events = []
        gc = cls.window.create_gc()

        def paint():
            while True:
                event = cls.d.next_event()
                if event.type == X.ClientMessage:
                    break
                if event.type in (X.KeyPress, X.ButtonPress):
                    cls.events.append(event.type)
                    gc.change(foreground=0xffffff if len(cls.events) % 2 else 0)
                    cls.window.fill_rectangle(gc, 0, 0, 20, 20)
                    cls.d.flush()

        cls.painter = threading.Thread(target=paint, daemon=True)
        cls.painter.start()

    @classmethod
    def tearDownClass(cls):
        from Xlib.protocol import event
        cls.window.send_event(event.ClientMessage(window=cls.window, client_type=X.NONE,
                                                  data=(32, [0]*5)))
        cls.d.flush()
        cls.painter.join(2)
        cls.d.close()

    def bench(self, *args):
        script = Path(__file__).resolve().parents[2] / "tools" / "x11-bench.py"
        return subprocess.run([sys.executable, script, "--window", str(self.window.id),
                               "--count", "3", "--poll-ms", "2", *args],
                              capture_output=True, text=True, timeout=8)

    def result(self, *args):
        run = self.bench(*args)
        self.assertEqual(run.returncode, 0, run.stderr)
        return json.loads(run.stdout)

    def test_keys(self):
        before = self.events.count(X.KeyPress)
        visible = self.result("key", "--roi", "0,0,10,10")
        self.assertEqual(visible["observed"], 3)
        self.assertIsNotNone(visible["first_observed_change"]["p95_ms"])
        outside = self.result("key", "--roi", "40,40,10,10", "--timeout-ms", "40")
        self.assertEqual(outside["no_change"], 3)
        self.assertIsNone(outside["first_observed_change"]["p50_ms"])
        self.assertEqual(self.events.count(X.KeyPress)-before, 6)

    def test_scroll(self):
        before = self.events.count(X.ButtonPress)
        result = self.result("scroll", "--tail-ms", "150", "--stall-ms", "100")
        self.assertEqual(result["observed_changes"], 3)
        self.assertGreaterEqual(result["no_change_gaps_over_threshold"], 1)
        self.assertIsNotNone(result["observed_change_gap"]["p95_ms"])
        self.assertEqual(self.events.count(X.ButtonPress)-before, 3)

    def test_invalid_roi(self):
        run = self.bench("key", "--roi", "70,70,20,20")
        self.assertNotEqual(run.returncode, 0)
        self.assertIn("ROI outside window", run.stderr)


if __name__ == "__main__":
    unittest.main()
