#!/usr/bin/env python3
"""How much of each macOS library bitten implements, as real programs see it.

    tools/library-coverage.py --mrun build/mrun [--cache DIR] [--out DIR] [--readme README.md]
    tools/library-coverage.py --verify ...      also compare with `mrun --check`

There is no public list of everything macOS exports that this repository may
carry, so the yardstick is what programs ask for: every function, class and
constant that any x86-64 Mach-O file inside the disk images of
tests/compat/queue.json imports from a macOS library, each counted once. That
includes plug-ins and helpers the program may never load. It counts as done
when bitten has a definition to bind it to.

A bound symbol is not proof that it behaves as on macOS, and importing an
Objective-C class says nothing about its methods, so read the numbers as an
upper bound on "done". No program is named and nothing from an image is
written out: only counts.

Run tools/dmg-compat first, or let this download the images (about 3 GB).
Writes coverage.csv and coverage.svg in --out and, with --readme, the table
between the `library-coverage` marks. Standard-library Python plus llvm-nm and llvm-otool."""
import argparse
import collections
import concurrent.futures
import csv
import ctypes
import datetime
import importlib.machinery
import importlib.util
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MARKS = ("<!-- library-coverage:start -->", "<!-- library-coverage:end -->")
SYSTEM = ("/usr/lib/", "/System/Library/")
MACHO = (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf")

# Rows of the README table: a name and the libraries in it. Every library not
# named here goes in the last row, so nothing imported is left out.
GROUPS = [
    ("libSystem (C library, threads, files, dispatch)", ["libSystem*", "libdispatch", "libpthread", "libc", "libm"]),
    ("Objective-C runtime", ["libobjc"]),
    ("C++ runtime and standard library", ["libc++", "libc++abi", "libstdc++"]),
    ("Swift runtime, standard library and overlays", ["libswift*"]),
    ("CoreFoundation", ["CoreFoundation"]),
    ("Foundation", ["Foundation"]),
    ("AppKit", ["AppKit", "Cocoa"]),
    ("SwiftUI and Combine", ["SwiftUI", "SwiftUICore", "Combine", "Observation"]),
    ("CoreGraphics, CoreText, ImageIO", ["CoreGraphics", "CoreText", "ImageIO", "ApplicationServices", "ColorSync"]),
    ("QuartzCore, CoreImage", ["QuartzCore", "CoreImage"]),
    ("Metal", ["Metal", "MetalKit", "MetalPerformanceShaders"]),
    ("OpenGL", ["OpenGL", "GLUT"]),
    ("Audio (CoreAudio, AudioToolbox, CoreMIDI, OpenAL)",
     ["CoreAudio", "AudioToolbox", "AudioUnit", "CoreMIDI", "OpenAL", "AVFAudio", "CoreAudioKit"]),
    ("Video (AVFoundation, CoreMedia, CoreVideo, VideoToolbox)",
     ["AVFoundation", "AVKit", "CoreMedia", "CoreVideo", "VideoToolbox", "CoreMediaIO", "IOSurface"]),
    ("Security, CommonCrypto, CryptoKit", ["Security", "CryptoKit", "LocalAuthentication", "SecurityInterface"]),
    ("Networking (CFNetwork, Network, SystemConfiguration)",
     ["CFNetwork", "Network", "SystemConfiguration", "CoreWLAN", "libresolv", "libcurl", "libpcap"]),
    ("CoreServices and Carbon", ["CoreServices", "Carbon"]),
    ("IOKit", ["IOKit"]),
    ("WebKit and JavaScriptCore", ["WebKit", "JavaScriptCore"]),
    ("Open-source libraries macOS ships (zlib, ncurses, CUPS, ...)",
     ["libz", "libsqlite3", "libxml2", "libxslt", "libbz2", "libiconv", "libcharset", "libexpat", "libncurses",
      "libedit", "libffi", "libcompression", "liblzma", "libicucore", "libarchive", "libpanel", "libform", "libcups", "libxar"]),
]
REST = "Everything else"

# The chart's seven areas (drawn by tools/progress.py) and the rows each adds up.
AREAS = {"System": (0, 1, 2, 4, 14, 16, 17), "Swift": (3,), "Foundation": (5,), "Graphics": (8, 9, 10, 11),
         "AppKit": (6,), "SwiftUI": (7,)}


def find(tool):
    for name in [tool] + [f"{tool}-{v}" for v in range(21, 15, -1)]:
        if shutil.which(name):
            return name
    sys.exit(f"library-coverage: no {tool} on PATH")


def output(*command):
    return subprocess.run([str(c) for c in command], capture_output=True, text=True, errors="replace").stdout


def library_name(path):
    """/usr/lib/libz.1.dylib -> libz; .../AppKit.framework/Versions/C/AppKit -> AppKit"""
    base = path.rsplit("/", 1)[-1]
    return re.sub(r"(\.[0-9A-Z]+)*\.dylib$", "", base)


def group_of(library):
    for name, libraries in GROUPS:
        for entry in libraries:
            if library == entry or entry.endswith("*") and library.startswith(entry[:-1]):
                return name
    return REST


def machos(root):
    """Every Mach-O file under root, once: links are not followed."""
    for folder, _, files in os.walk(root):
        for name in files:
            path = pathlib.Path(folder, name)
            if path.is_symlink() or not path.is_file():
                continue
            with open(path, "rb") as f:
                head = f.read(8)
            # a Java class file has a fat file's magic; its version is above any slice count
            if head[:4] in MACHO and (head[0] == 0xCF or int.from_bytes(head[4:8], "big") < 20):
                yield path


def imports(path, nm, otool):
    """{(library path, symbol)} that the x86-64 slice of path imports from macOS."""
    names = {}
    for line in output(otool, "-L", "-arch", "x86_64", path).splitlines():
        m = re.match(r"\s+(/.+?) \(compatibility", line)
        if m:
            base = m[1].rsplit("/", 1)[-1]
            names.setdefault(re.sub(r"(\.[0-9A-Z]+)*\.dylib$", "", base), m[1])
    found = set()
    for line in output(nm, "-m", "-u", "--arch=x86_64", path).splitlines():
        m = re.search(r"external (\S+) \(from (.+)\)$", line)
        if not m or m[1].startswith("__swift_FORCE_LOAD_$"):      # the linker's own marks
            continue
        library = names.get(library_name(m[2]), "")
        if library.startswith(SYSTEM):
            found.add((library_name(library), m[1]))
    return found


# What the loader answers itself, without exporting it.
LOADER = {"dyld_stub_binder", "__tlv_bootstrap"}


def implemented(mrun, nm):
    """Every symbol bitten can bind an import to: mrun's own and its Mach-O libraries'."""
    symbols = set(output(mrun, "--list-exports").split())
    if not symbols:
        sys.exit(f"library-coverage: {mrun} --list-exports printed nothing")
    for path in machos(pathlib.Path(mrun).resolve().parent / "root"):
        for line in output(nm, "-g", "-U", "-j", "--arch=x86_64", path).splitlines():
            symbols.add(line.strip())
    return symbols | LOADER


def host_library():
    """Whether the host's own copy answers for a symbol, as in src/frameworks/hostlib."""
    def load(name):
        try:
            return ctypes.CDLL(name)
        except OSError:
            return None
    expat = load("libexpat.so.1")
    icu = next(((v, [load(f"libicuuc.so.{v}"), load(f"libicui18n.so.{v}")])
                for v in range(99, 49, -1) if load(f"libicuuc.so.{v}")), (0, []))
    if not expat or not icu[0]:
        sys.exit("library-coverage: needs the host's expat and ICU, which bitten binds to")

    def has(library, symbol):
        if library == "libexpat":
            return hasattr(expat, symbol[1:])
        return library == "libicucore" and any(l and hasattr(l, f"{symbol[1:]}_{icu[0]}") for l in icu[1])
    return has


def compat():
    loader = importlib.machinery.SourceFileLoader("dmg_compat", str(ROOT / "tools" / "dmg-compat"))
    spec = importlib.util.spec_from_loader("dmg_compat", loader)
    module = importlib.util.module_from_spec(spec)
    loader.exec_module(module)
    return module


def verify(mrun, module, apps, bound, nm, otool):
    """Where `mrun --check`, which really binds, and the symbol lists disagree.
    It looks at every image each program loads at launch."""
    over, under = set(), set()
    for app, root in apps:
        program = module.find_program(root, app["program"])
        reported, loaded = set(), set()
        for line in output(mrun, "--check", program).splitlines():
            part = line.split("\t")
            if part[0] in ("MISSING", "WEAK") and part[2].startswith(SYSTEM):
                reported.add((library_name(part[2]), part[3]))
            elif part[0] == "DEP":
                loaded.add(part[1])
        over |= {key for key in reported if bound(*key)}
        for path in machos(root):
            if path == program or path.name in loaded and path.name != program.name:
                under |= {key for key in imports(path, nm, otool) if not bound(*key)} - reported
    for what, keys in ("counted as done, but the loader cannot bind", over), ("bound, but not counted as done", under):
        print(f"verify: {len(keys)} symbols {what}")
        for library, symbol in sorted(keys):
            print(f"  {library}\t{symbol}")


def draw(out, count):
    """The ring in the README: the same numbers, by area."""
    sys.path.insert(0, str(ROOT / "tools"))
    import progress
    totals, missing = dict.fromkeys(progress.AREA_NAMES, 0), dict.fromkeys(progress.AREA_NAMES, 0)
    area = {GROUPS[i][0]: name for name, rows in AREAS.items() for i in rows}
    for group, (done, total) in count.items():
        totals[area.get(group, "Other")] += total
        missing[area.get(group, "Other")] += total - done
    progress.draw(str(out), totals, missing, [], "", datetime.date.today().isoformat())
    os.replace(out / "progress.svg", out / "coverage.svg")


def table(rows, programs):
    total = sum(r[2] for r in rows)
    done = sum(r[1] for r in rows)
    lines = [f"**{done:,} of the {total:,} macOS functions, classes and constants that {programs} real programs "
             f"import are implemented ({percent(done, total)}).**", "",
             "| Library | Implemented | Of those imported |", "| --- | ---: | ---: |"]
    lines += [f"| {name} | {percent(d, n)} | {d:,} / {n:,} |" for name, d, n in rows]
    return "\n".join(lines)


def percent(done, total):
    # never round up to "100%" while something is missing
    return "100%" if done == total else f"{min(int(1000 * done / total) / 10, 99.9):.1f}%"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--mrun", default=ROOT / "build" / "mrun", type=pathlib.Path)
    p.add_argument("--cache", default=pathlib.Path.home() / ".cache" / "bitten-compat", type=pathlib.Path)
    p.add_argument("--out", type=pathlib.Path)
    p.add_argument("--readme", type=pathlib.Path)
    p.add_argument("--verify", action="store_true")
    p.add_argument("--missing", action="store_true", help="list what is missing, most wanted first")
    o = p.parse_args()
    nm, otool = find("llvm-nm"), find("llvm-otool")
    module = compat()
    queue = json.loads((ROOT / "tests" / "compat" / "queue.json").read_text())
    queue = queue if isinstance(queue, list) else queue["apps"]
    symbols, host = implemented(o.mrun, nm), host_library()

    def bound(library, symbol):
        return symbol in symbols or host(library, symbol)

    images, apps, skipped = {}, [], []
    for app in queue:
        if app["sha256"] not in images:
            try:
                images[app["sha256"]] = module.unpack(module.download(app, o.cache), o.cache)[0]
            except RuntimeError as error:
                images[app["sha256"]] = None
                skipped.append(app["name"])
                print(f"skipping {app['name']}: {str(error)[:200]}", file=sys.stderr)
        if images[app["sha256"]]:
            apps.append((app, images[app["sha256"]]))

    wanted = collections.defaultdict(set)      # (library, symbol) -> images that import it
    files = 0
    with concurrent.futures.ThreadPoolExecutor() as pool:
        for sha, root in images.items():
            if not root:
                continue
            for found in pool.map(lambda path: imports(path, nm, otool), machos(root)):
                files += 1
                for key in found:
                    wanted[key].add(sha)

    count = collections.defaultdict(lambda: [0, 0])
    library_count = collections.defaultdict(lambda: [0, 0])
    for library, symbol in wanted:
        for c in (count[group_of(library)], library_count[library]):
            c[0] += bound(library, symbol)
            c[1] += 1
    order = [name for name, _ in GROUPS] + [REST]
    rows = [(name, *count[name]) for name in order if count[name][1]]
    programs = len({root for _, root in apps})
    text = table(rows, programs)
    print(text)
    print(f"\n{files} Mach-O files in {programs} disk images; skipped: {', '.join(skipped) or 'none'}")
    if o.missing:
        for (library, symbol), who in sorted(wanted.items(), key=lambda kv: (-len(kv[1]), kv[0])):
            if not bound(library, symbol):
                print(f"{len(who)}\t{library}\t{symbol}")
    if o.verify:
        verify(o.mrun, module, apps, bound, nm, otool)
    if o.out:
        o.out.mkdir(parents=True, exist_ok=True)
        with open(o.out / "coverage.csv", "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["library", "implemented", "imported"])
            w.writerows((name, *c) for name, c in sorted(library_count.items()))
        draw(o.out, count)
    if o.readme:
        old = o.readme.read_text()
        start, end = old.index(MARKS[0]) + len(MARKS[0]), old.index(MARKS[1])
        o.readme.write_text(old[:start] + "\n" + text + "\n" + old[end:])


if __name__ == "__main__":
    main()
