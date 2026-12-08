#!/usr/bin/env python3
"""Sample a visible X11 client window while injecting input (requires python-xlib).

Use an isolated display. Prepare the app state, focus the target for keys,
and place the pointer over the scrollable content for wheel events:

    python3 tools/x11-bench.py key --window 0x200001 --roi 16,16,320,64
    python3 tools/x11-bench.py scroll --window 0x200001 --button 5

ROI is x,y,width,height in client pixels; default: the whole client window.
Keep it unobscured and unresized. Exclude blinking cursors/animations unless
they are the signal. Only numeric summaries are emitted, never sampled pixels.

Key mode times from just before sending the key to completion of the first
readback different from the preceding baseline. Percentiles use nearest rank
over observed trials only; always report no_change and timeout_ms alongside.
A timeout does not prove a dropped key; count the resulting text separately.
An unrelated redraw or a late response to the previous key can be counted.

Scroll mode measures intervals between differing pixel samples, not frame
presentation times. Identical, transient or coalesced frames are invisible.
Quiet gaps include both edges of the observation, including the configured
tail; a long gap is not proof of a dropped frame or application stall. Use
content that can keep scrolling. Check capture_gap and injection_gap for
sampler overhead. Neither mode measures compositor/monitor/browser latency.
"""
import argparse
import json
import math
import time

from Xlib import X, XK, display, error
from Xlib.ext import xtest


def distribution(values):
    ordered = sorted(values)

    def percentile(p):
        return round(ordered[math.ceil(len(ordered) * p) - 1] * 1000, 3)

    return {k: percentile(p) if ordered else None
            for k, p in (("p50_ms", .50), ("p95_ms", .95), ("max_ms", 1))}


def within(node, window):
    while hasattr(node, "query_tree"):
        if node == window:
            return True
        node = node.query_tree().parent
    return False


def measure(args, d):
    if not d.has_extension("XTEST"):
        raise ValueError("XTEST extension required")
    window = d.create_resource_object("window", args.window)
    geometry = window.get_geometry()
    if window.get_attributes().map_state != X.IsViewable:
        raise ValueError("target is not viewable")
    x, y, w, h = args.roi or (0, 0, geometry.width, geometry.height)
    if min(x, y) < 0 or min(w, h) < 1 or x+w > geometry.width or y+h > geometry.height:
        raise ValueError("ROI outside window")

    def sample():
        return window.get_image(x, y, w, h, X.ZPixmap, 0xffffffff).data

    def send(press, release, detail):
        xtest.fake_input(d, press, detail)
        xtest.fake_input(d, release, detail)
        d.flush()

    clock = time.monotonic
    poll = args.poll_ms / 1000
    period = args.interval_ms / 1000
    result = dict(mode=args.mode, roi=[x, y, w, h], requested_poll_ms=args.poll_ms,
                  interval_ms=args.interval_ms, count=args.count)
    if args.mode == "key":
        symbol = XK.string_to_keysym(args.key)
        keycode = d.keysym_to_keycode(symbol)
        if not symbol or not keycode or d.keycode_to_keysym(keycode, 0) != symbol:
            raise ValueError("use a keysym in the unmodified keyboard layout")
        latencies = []
        for i in range(args.count):
            if i:
                time.sleep(period)
            if not within(d.get_input_focus().focus, window):
                raise ValueError("focus target window before key benchmark")
            baseline = sample()
            start = clock()
            send(X.KeyPress, X.KeyRelease, keycode)
            while True:
                pixels = sample()
                elapsed = clock() - start
                if elapsed > args.timeout_ms / 1000:
                    break
                if pixels != baseline:
                    latencies.append(elapsed)
                    break
                time.sleep(poll)
        return dict(result, observed=len(latencies), no_change=args.count-len(latencies),
                    timeout_ms=args.timeout_ms, first_observed_change=distribution(latencies))

    def check_pointer():
        node = geometry.root
        while node != window:
            node = node.query_pointer().child
            if not node:
                raise ValueError("place pointer over target window before scrolling")

    changes, captures, sends = [], [], []
    last = sample()
    start = due = clock()
    while True:
        if len(sends) < args.count and clock() >= due:
            check_pointer()
            sends.append(clock())
            send(X.ButtonPress, X.ButtonRelease, args.button)
            due = sends[-1] + period
        pixels = sample()
        now = clock()
        captures.append(now)
        if pixels != last:
            changes.append(now)
            last = pixels
        if len(sends) == args.count and now >= sends[-1] + args.tail_ms / 1000:
            break
        time.sleep(poll)

    def gaps(times):
        return [b-a for a, b in zip(times, times[1:])]

    quiet = gaps([start, *changes, now])
    return dict(result, observed_changes=len(changes), samples=len(captures),
                observed_change_gap=distribution(gaps(changes)),
                capture_gap=distribution(gaps(captures)), injection_gap=distribution(gaps(sends)),
                no_change_gaps_over_threshold=sum(v > args.stall_ms / 1000 for v in quiet),
                longest_no_change_ms=round(max(quiet)*1000, 3),
                stall_ms=args.stall_ms, tail_ms=args.tail_ms)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("mode", choices=["key", "scroll"])
    p.add_argument("--window", type=lambda v: int(v, 0), required=True)
    p.add_argument("--roi", type=lambda v: tuple(map(int, v.split(","))))
    p.add_argument("--count", type=int, default=20)
    p.add_argument("--poll-ms", type=int, default=5, help="pause after capture")
    p.add_argument("--interval-ms", type=int, default=50, help="inter-trial rest or minimum wheel period")
    p.add_argument("--timeout-ms", type=int, default=500, help="key observation cutoff")
    p.add_argument("--key", default="x", help="unmodified keysym")
    p.add_argument("--button", type=int, choices=[4, 5], default=5)
    p.add_argument("--tail-ms", type=int, default=150, help="observe after last wheel event")
    p.add_argument("--stall-ms", type=int, default=100, help="scroll quiet-gap threshold")
    a = p.parse_args()
    if min(a.count, a.poll_ms, a.interval_ms, a.timeout_ms, a.tail_ms, a.stall_ms) <= 0:
        p.error("counts and durations must be positive")
    if a.roi is not None and len(a.roi) != 4:
        p.error("--roi requires x,y,width,height")
    try:
        d = display.Display()
        try:
            print(json.dumps(measure(a, d)))
        finally:
            d.close()
    except (ValueError, error.XError, error.DisplayError) as e:
        p.exit(2, f"benchmark failed: {e}\n")


if __name__ == "__main__":
    main()
