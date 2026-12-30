#!/usr/bin/env python3
"""The keychain's file under GNOME Keyring on a bus of its own: encrypted, moved from the clear, locked, refused and gone."""
import os
import plistlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
from datetime import datetime
from pathlib import Path

NEEDED = ("dbus-daemon", "dbus-send", "gnome-keyring-daemon")
PASSWORD = "dummy-login"
NOT_FOUND, DUPLICATE, NOT_ALLOWED, CANCELED, UNAVAILABLE, NO_KEY, DAMAGED = -25300, -25299, -25308, -128, -25291, -25293, -26275
BUS = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path={0}/bus</listen><servicedir>{0}/services</servicedir>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>"""


class Desk:
    """A home folder with a session bus and, while it runs, a keyring."""

    def __init__(self, tmp, mrun, program):
        self.tmp, self.command, self.keyring = tmp, [mrun, program], None
        self.home = tmp / "home"
        self.folder = self.home / "Library/Keychains"
        self.sealed, self.plain = self.folder / "bitten.keychain", self.folder / "bitten.plist"
        (tmp / "services").mkdir()
        (tmp / "run").mkdir(mode=0o700)
        self.home.mkdir()
        (tmp / "bus.conf").write_text(BUS.format(tmp))
        self.env = {k: v for k, v in os.environ.items() if not k.startswith(("XDG_", "DBUS_", "GNOME_", "DISPLAY", "WAYLAND"))}
        self.env.update(HOME=str(self.home), XDG_RUNTIME_DIR=str(tmp / "run"), XDG_DATA_HOME=str(tmp / "data"),
                        DBUS_SESSION_BUS_ADDRESS=f"unix:path={tmp}/bus")
        self.bus = subprocess.Popen(["dbus-daemon", f"--config-file={tmp}/bus.conf", "--nofork", "--nopidfile"], env=self.env)
        until(lambda: (tmp / "bus").exists(), "the bus")

    def start_keyring(self):
        self.keyring = subprocess.Popen(["gnome-keyring-daemon", "--foreground", "--components=secrets", "--unlock"], env=self.env,
                                        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.keyring.stdin.write(PASSWORD.encode())
        self.keyring.stdin.close()
        until(lambda: "boolean true" in self.send("org.freedesktop.DBus", "/", "org.freedesktop.DBus.NameHasOwner", "string:org.freedesktop.secrets"), "the keyring")
        until(lambda: '"/"' not in self.service("ReadAlias", "string:default"), "the login keyring")

    def stop_keyring(self):
        self.keyring.kill()
        self.keyring.wait()

    def send(self, to, path, method, *arguments):
        return subprocess.run(["dbus-send", "--session", "--print-reply", f"--dest={to}", path, method, *arguments], env=self.env,
                              capture_output=True, text=True).stdout

    def service(self, method, *arguments):
        return self.send("org.freedesktop.secrets", "/org/freedesktop/secrets", f"org.freedesktop.Secret.Service.{method}", *arguments)

    def collection(self):
        return re.search(r'object path "([^"]+)"', self.service("ReadAlias", "string:default")).group(1)

    def lock(self):
        self.service("Lock", f"array:objpath:{self.collection()}")

    def run(self, *arguments, **env):
        out = subprocess.run([*self.command, *arguments], env={**self.env, **env}, capture_output=True, text=True, timeout=120)
        if out.returncode:
            sys.exit(f"keychain store: {arguments} ended with {out.returncode}\n{out.stdout}{out.stderr}")
        if "dummy" in out.stderr:
            sys.exit(f"keychain store: {arguments} put a secret on stderr")
        return out.stdout.strip()

    def expect(self, want, *arguments, **env):
        got = self.run(*arguments, **env)
        if got != str(want):
            sys.exit(f"keychain store: {' '.join(arguments)}: got {got!r}, expected {want!r} (line {sys._getframe(1).f_lineno})")

    def files(self):
        return sorted(p.name for p in self.folder.iterdir()) if self.folder.exists() else []

    def close(self):
        if self.keyring and self.keyring.poll() is None:
            self.stop_keyring()
        self.bus.kill()
        self.bus.wait()


def until(ready, what, seconds=20):
    end = time.monotonic() + seconds
    while not ready():
        if time.monotonic() > end:
            sys.exit(f"keychain store: {what} did not come up")
        time.sleep(0.05)


def check(condition, what):
    if not condition:
        sys.exit(f"keychain store: {what}")


def item(n, secret, **more):
    now = datetime(2026, 1, 1 + n)
    return {"class": "genp", "svce": "old", "acct": f"user-{n}", "v_Data": secret, "ref": bytes([n]) * 16, "cdat": now, "mdat": now, **more}


def write_plain(desk, items):
    desk.folder.mkdir(parents=True, exist_ok=True)
    desk.plain.write_bytes(plistlib.dumps(items, fmt=plistlib.FMT_BINARY))
    desk.plain.chmod(0o600)


def without_service(desk):
    """Kept between runs, in the clear, and it says so."""
    desk.expect(0, "old", "add", "app", "me", "dummy-1")
    desk.expect("0 dummy-1", "old", "find", "app", "me")
    desk.expect("0 dummy-1", "item", "find", "app", "me")
    desk.expect(0, "item", "add", "app", "you", "dummy-2")
    desk.expect(0, "old", "update", "app", "you", "dummy-3")
    desk.expect("0 dummy-3", "item", "find", "app", "you")
    desk.expect(0, "old", "delete", "app", "you")
    desk.expect(NOT_FOUND, "item", "find", "app", "you")
    check(desk.files() == ["bitten.plist", "bitten.plist.lock"] and desk.plain.stat().st_mode & 0o777 == 0o600, f"files in the clear: {desk.files()}")
    out = subprocess.run([*desk.command, "item", "update", "app", "me", "dummy-1"], env=desk.env, capture_output=True, text=True)
    check("saved unencrypted" in out.stderr, "nothing said that passwords are not encrypted")


def moved(desk):
    """What was in the clear is all there and nowhere to be read."""
    write_plain(desk, plistlib.loads(desk.plain.read_bytes()) + [item(n, b"dummy-%d" % n) for n in range(10, 15)])
    (desk.folder / "bitten.plist.4242").write_bytes(b"dummy left by a crash")
    desk.expect("0 dummy-1", "old", "find", "app", "me")
    check(desk.files() == ["bitten.keychain", "bitten.plist.lock"], f"after the move there are {desk.files()}")
    check(desk.sealed.stat().st_mode & 0o777 == 0o600, "the file is open to others")
    desk.expect("0 6", "count")
    for n in range(10, 15):
        desk.expect(f"0 dummy-{n}", "item", "find", "old", f"user-{n}")


def with_service(desk):
    for kind, other in (("item", "old"), ("old", "item")):
        desk.expect(NOT_FOUND, kind, "find", "svc", kind)
        desk.expect(0, kind, "add", "svc", kind, "dummy-a")
        desk.expect(DUPLICATE, other, "add", "svc", kind, "dummy-b")
        desk.expect("0 dummy-a", other, "find", "svc", kind)
        desk.expect(0, other, "update", "svc", kind, "dummy-c")
        desk.expect("0 dummy-c", kind, "find", "svc", kind)
        desk.expect(0, kind, "delete", "svc", kind)
        desk.expect(NOT_FOUND, other, "delete", "svc", kind)
    data = desk.sealed.read_bytes()
    check(data.startswith(b"bittenK1") and not any(word in data for word in (b"dummy", b"bplist", b"user-1", b"svce", "dummy".encode("utf-16-be"))),
          "something can be read in the encrypted file")
    before = data
    desk.expect(0, "item", "update", "app", "me", "dummy-1")
    check(desk.sealed.read_bytes()[8:20] != before[8:20], "a nonce was used twice")


def interrupted(desk):
    """The move had written one file and not yet removed the other; an older bitten had gone on with it."""
    write_plain(desk, [item(10, b"dummy-10"), item(11, b"dummy-newer", ref=b"x" * 16, mdat=datetime(2090, 1, 1)),
                       item(12, b"dummy-stale", ref=b"y" * 16, mdat=datetime(2001, 1, 1)), item(20, b"dummy-20")])
    (desk.folder / "bitten.keychain.new").write_bytes(b"half")
    desk.expect("0 7", "count")
    desk.expect("0 dummy-newer", "item", "find", "old", "user-11")
    desk.expect("0 dummy-12", "item", "find", "old", "user-12")
    desk.expect("0 dummy-20", "old", "find", "old", "user-20")
    check(desk.files() == ["bitten.keychain", "bitten.plist.lock"], f"after an interrupted move there are {desk.files()}")


def together(desk):
    """Programs that add at once, some of them killed: what was reported as saved is there."""
    many = [subprocess.Popen([*desk.command, "many", f"p{n}", "12"], env=desk.env, stdout=subprocess.PIPE, text=True) for n in range(4)]
    doomed = [subprocess.Popen([*desk.command, "many", f"k{n}", "5000"], env=desk.env, stdout=subprocess.PIPE, text=True) for n in range(3)]
    lines = [p.communicate()[0].splitlines() for p in many]
    for p in doomed:
        p.send_signal(signal.SIGKILL)
        lines.append([line for line in p.communicate()[0].split("\n")[:-1]])
    check(all(line.startswith("0 ") for some in lines for line in some), "an add failed beside others")
    check(all(len(some) == 12 for some in lines[:4]), "an add is missing")
    saved = [line[2:] for some in lines for line in some]
    count = int(desk.run("count").split()[1])
    # One of each killed program may have been saved without its line.
    check(len(saved) + 7 <= count <= len(saved) + 7 + len(doomed), f"{len(saved)} were saved beside 7, and there are {count}")
    for some in lines:
        for line in some[-1:]:
            desk.expect("0 dummy", "item", "find", "many", line[2:])


def locked(desk):
    desk.expect("0 7", "status")
    desk.lock()
    before = desk.sealed.read_bytes()
    desk.expect("0 6", "status")
    for how in (["quiet", "item"], ["quiet", "old"]):
        desk.expect(NOT_ALLOWED, *how, "find", "app", "me")
        desk.expect(NOT_ALLOWED, *how, "add", "app", "new", "dummy")
        desk.expect(NOT_ALLOWED, *how, "update", "app", "me", "dummy")
        desk.expect(NOT_ALLOWED, *how, "delete", "app", "me")
    desk.expect(NOT_ALLOWED, "item", "find", "app", "me", "fail")
    desk.expect(NOT_FOUND, "item", "find", "app", "me", "skip")
    check(desk.sealed.read_bytes() == before and not desk.plain.exists(), "a locked keychain was written to")


def answered(desk):
    """The keyring's own window, given up and then given the password."""
    if not all(map(shutil.which, ("Xvfb", "xdotool"))) or not Path(PROMPTER).exists():
        print("keychain store: the keyring's window is not tried, for want of Xvfb, xdotool or gcr-prompter")
        return
    read, write = os.pipe()
    screen = subprocess.Popen(["Xvfb", "-displayfd", str(write), "-screen", "0", "800x600x24"], pass_fds=[write], stderr=subprocess.DEVNULL)
    os.close(write)
    display = ":" + os.read(read, 16).decode().strip()
    os.close(read)
    prompter = None
    try:
        env = {**desk.env, "DISPLAY": display, "GDK_BACKEND": "x11", "NO_AT_BRIDGE": "1", "GSETTINGS_BACKEND": "memory"}
        prompter = subprocess.Popen([PROMPTER], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        until(lambda: "boolean true" in desk.send("org.freedesktop.DBus", "/", "org.freedesktop.DBus.NameHasOwner", "string:org.gnome.keyring.SystemPrompter"), "the prompter")

        def key(arguments, keys, want):
            program = subprocess.Popen([*desk.command, *arguments], env=desk.env, stdout=subprocess.PIPE, text=True)
            window = subprocess.run(["timeout", "30", "xdotool", "search", "--sync", "--onlyvisible", "--name", "."], env=env, capture_output=True, text=True).stdout.split()
            check(window, "the keyring asked nothing")
            time.sleep(1)
            subprocess.run(["xdotool", "windowfocus", "--sync", window[-1]], env=env, stderr=subprocess.DEVNULL)
            for k in keys:
                subprocess.run(["xdotool", *k], env=env, check=True)
            got = program.communicate(timeout=60)[0].strip()
            check(got == want, f"{' '.join(arguments)} with {keys[-1][-1]} pressed: got {got!r}, expected {want!r}")
            time.sleep(1)
        before = desk.sealed.read_bytes()
        key(["item", "find", "app", "me"], [["key", "Escape"]], str(CANCELED))
        key(["old", "add", "app", "no", "dummy"], [["key", "Escape"]], str(CANCELED))
        check(desk.sealed.read_bytes() == before and not desk.plain.exists(), "something was saved after a refusal")
        key(["old", "find", "app", "me"], [["type", "--delay", "50", PASSWORD], ["key", "Return"]], "0 dummy-1")
        desk.expect("0 dummy-1", "quiet", "item", "find", "app", "me")
    finally:
        if prompter:
            prompter.kill()
            prompter.wait()
        screen.kill()
        screen.wait()


def gone(desk):
    """No keyring: nothing is lost and nothing is written in the clear."""
    desk.stop_keyring()
    before = desk.sealed.read_bytes()
    for kind in ("item", "old"):
        desk.expect(UNAVAILABLE, kind, "find", "app", "me")
        desk.expect(UNAVAILABLE, kind, "add", "app", "new", "dummy")
        desk.expect(UNAVAILABLE, kind, "update", "app", "me", "dummy")
        desk.expect(UNAVAILABLE, kind, "delete", "app", "me")
        desk.expect(UNAVAILABLE, kind, "find", "app", "me", DBUS_SESSION_BUS_ADDRESS="")
    check(desk.sealed.read_bytes() == before and not desk.plain.exists(), "a keychain without its key was written to")
    desk.start_keyring()
    desk.expect("0 dummy-1", "old", "find", "app", "me")

    desk.sealed.write_bytes(before[:-1] + bytes([before[-1] ^ 1]))
    desk.expect(DAMAGED, "item", "find", "app", "me")
    desk.expect(DAMAGED, "old", "add", "app", "new", "dummy")
    desk.sealed.write_bytes(before)
    # The key was deleted from the keyring: a new one does not take its place.
    key = re.search(r'object path "([^"]+)"', desk.service("SearchItems", "dict:string:string:application,bitten")).group(1)
    desk.send("org.freedesktop.secrets", key, "org.freedesktop.Secret.Item.Delete")
    desk.expect(NO_KEY, "item", "find", "app", "me")
    desk.expect(NO_KEY, "old", "add", "app", "new", "dummy")
    check(desk.sealed.read_bytes() == before, "a keychain without its key was replaced")


def first_use(desk):
    """Several programs find no keychain and no key at the same moment."""
    desk.sealed.unlink()
    many = [subprocess.Popen([*desk.command, "many", f"p{n}", "3"], env=desk.env, stdout=subprocess.PIPE, text=True) for n in range(6)]
    lines = [line for p in many for line in p.communicate()[0].splitlines()]
    check(len(lines) == 18 and all(line.startswith("0 ") for line in lines), f"adding to a new keychain: {lines}")
    desk.expect("0 18", "count")
    check(not desk.plain.exists(), "something was saved in the clear")


def locked_before_the_move(desk):
    """Items in the clear can still be read when the keyring is locked, but nothing new is saved so."""
    desk.sealed.unlink()
    write_plain(desk, [item(10, b"dummy-10")])
    before = desk.plain.read_bytes()
    desk.lock()
    desk.expect("0 dummy-10", "item", "find", "old", "user-10")
    desk.expect(NOT_ALLOWED, "quiet", "item", "add", "app", "me", "dummy")
    check(desk.plain.read_bytes() == before and not desk.sealed.exists(), "something was saved with the keyring locked")


PROMPTER = "/usr/libexec/gcr-prompter"


def main():
    mrun, program = sys.argv[1], str(Path(sys.argv[1]).parent / "tests/foundation/keychain_items")
    missing = [name for name in NEEDED if not shutil.which(name)]
    if missing:
        print(f"keychain store: skipped, no {', '.join(missing)} here")
        return
    with tempfile.TemporaryDirectory() as tmp:
        desk = Desk(Path(tmp), mrun, program)
        try:
            without_service(desk)
            desk.start_keyring()
            moved(desk)
            with_service(desk)
            interrupted(desk)
            together(desk)
            locked(desk)
            answered(desk)
            gone(desk)
            first_use(desk)
            locked_before_the_move(desk)
        finally:
            desk.close()
    print("keychain store: ok")


main()
