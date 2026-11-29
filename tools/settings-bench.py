#!/usr/bin/env python3
"""CPU time the target app spends switching Settings pages.

    tools/settings-bench.py PROGRAM [--port 7690] [--runs 3] [--prefs PLIST]

Runs PROGRAM under build/mrun with the browser display on PORT. It opens
Settings (Cmd-,), clicks each sidebar page in turn (3.5 s apart), closes
Settings, and prints the process's user+system CPU time between the first
click and the last. Idle work (terminal cursors) is included, so compare
runs of the same build state; runs vary by 10-15%.

It needs Playwright with Chromium (/usr/bin/chromium-browser). The
sidebar positions are those of the app's Settings window at its default
size. With --prefs, that preferences file is copied before each run and
put back after it (Settings pages can change preferences).
"""
import argparse, asyncio, os, shutil, signal, subprocess, sys, tempfile, time

PAGES = [324, 354, 387, 417, 447, 477, 507, 540, 287]  # sidebar rows, top to bottom, then the first
SIDEBAR_X = 427
CLOSE = (370, 201)  # the Settings window's close button


def cpu_ticks(pid):
    with open(f"/proc/{pid}/stat") as f:
        fields = f.read().rsplit(")", 1)[1].split()
    return int(fields[11]) + int(fields[12])  # utime + stime


async def drive(port, pid):
    from playwright.async_api import async_playwright
    async with async_playwright() as p:
        b = await p.chromium.launch(executable_path="/usr/bin/chromium-browser", args=["--no-sandbox"])
        pg = await b.new_page(viewport={"width": 1400, "height": 900})
        await pg.goto(f"http://localhost:{port}/")
        await pg.wait_for_timeout(3000)
        await pg.keyboard.press("Meta+Comma")
        await pg.wait_for_timeout(4000)
        start = cpu_ticks(pid)
        for y in PAGES:
            await pg.mouse.click(SIDEBAR_X, y)
            await pg.wait_for_timeout(3500)
        used = cpu_ticks(pid) - start
        await pg.mouse.click(*CLOSE)
        await pg.wait_for_timeout(1500)
        await b.close()
        return used


def run_once(program, port, prefs):
    backup = None
    if prefs and os.path.exists(prefs):
        backup = tempfile.NamedTemporaryFile(delete=False).name
        shutil.copy(prefs, backup)
    env = dict(os.environ, BITTEN_DISPLAY_PORT=str(port))
    proc = subprocess.Popen(["build/mrun", program], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            start_new_session=True)
    try:
        time.sleep(12)
        ticks = asyncio.run(drive(port, proc.pid))
    finally:
        os.killpg(proc.pid, signal.SIGTERM)
        proc.wait()
        if backup:
            shutil.copy(backup, prefs)
            os.unlink(backup)
    return ticks / os.sysconf("SC_CLK_TCK")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("program")
    ap.add_argument("--port", type=int, default=7690)
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--prefs", help="a preferences plist to restore after each run")
    a = ap.parse_args()
    times = [run_once(a.program, a.port, a.prefs) for _ in range(a.runs)]
    for t in times:
        print(f"{t:.2f} s")
    print(f"mean {sum(times) / len(times):.2f} s over {len(PAGES)} page switches")


if __name__ == "__main__":
    sys.exit(main())
