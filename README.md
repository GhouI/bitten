<p align="center">
  <img src="docs/images/header.jpg" alt="bitten: run macOS apps on Linux without a virtual machine. Experimental compatibility layer, open source." width="100%">
</p>

Run macOS programs from a `.dmg` inside an ordinary Docker container on Linux.

No virtual machine, no macOS installation and no borrowed compatibility
layer: bitten is its own Mach-O loader and its own implementation of the
macOS system interfaces, written from scratch on top of Linux.

```
docker build -t bitten .
docker run --rm -it -v /path/to/App.dmg:/dmg/app.dmg:ro bitten
```

That prints what is inside the image and how much of what each program needs
is implemented. You bring the `.dmg`; nothing from Apple or from any app is
in this repository or in the image.

## Progress

![Share of the macOS libraries implemented](docs/progress/coverage.svg)

bitten is one layer for every program, not a port of particular ones: a
Mac program is loaded unmodified and finds the macOS libraries it expects.
So progress is counted per library. The table takes every function, class
and constant that the real programs in `tests/compat/queue.json` import from
macOS, plug-ins and helpers included, and asks how many bitten implements.

<!-- library-coverage:start -->
**8,908 of the 8,940 macOS functions, classes and constants that 28 real programs import are implemented (99.6%).**

| Library | Implemented | Of those imported |
| --- | ---: | ---: |
| libSystem (C library, threads, files, dispatch) | 99.6% | 1,484 / 1,489 |
| Objective-C runtime | 100% | 114 / 114 |
| C++ runtime and standard library | 100% | 824 / 824 |
| Swift runtime, standard library and overlays | 100% | 1,203 / 1,203 |
| CoreFoundation | 100% | 488 / 488 |
| Foundation | 100% | 197 / 197 |
| AppKit | 98.6% | 740 / 750 |
| SwiftUI and Combine | 100% | 338 / 338 |
| CoreGraphics, CoreText, ImageIO | 99.0% | 792 / 800 |
| QuartzCore, CoreImage | 100% | 66 / 66 |
| Metal | 97.9% | 48 / 49 |
| OpenGL | 99.3% | 147 / 148 |
| Audio (CoreAudio, AudioToolbox, CoreMIDI, OpenAL) | 100% | 203 / 203 |
| Video (AVFoundation, CoreMedia, CoreVideo, VideoToolbox) | 100% | 536 / 536 |
| Security, CommonCrypto, CryptoKit | 100% | 237 / 237 |
| Networking (CFNetwork, Network, SystemConfiguration) | 100% | 188 / 188 |
| CoreServices and Carbon | 99.6% | 267 / 268 |
| IOKit | 100% | 104 / 104 |
| WebKit and JavaScriptCore | 100% | 17 / 17 |
| Open-source libraries macOS ships (zlib, ncurses, CUPS, ...) | 100% | 391 / 391 |
| Everything else | 98.8% | 524 / 530 |
<!-- library-coverage:end -->

How to read it:

- **It is a sample, not all of macOS.** Something no program in the queue
  imports is not counted, so new programs can add to the right-hand column.
- **Implemented means there is a definition to bind to**, not that every
  detail behaves as on a Mac. Importing an Objective-C class counts once,
  whatever number of its methods work.
- **A missing import rarely stops a program from opening.** It stops it
  when, and if, it is called.

`tools/library-coverage.py` measures it (see [Tests](#tests));
[docs/progress/coverage.csv](docs/progress/coverage.csv) has each library
on its own.

### What is left

1. **Metal on real graphics cards.** Metal is translated to Vulkan and drawn
   by the host's own driver, but this has been tried only on Mesa's driver
   for the processor. `tests/metal/card.sh` checks and times a real card.
   Without one the processor draws, slowly: about 1.6 frames a second in
   Blender 4.2 on four cores.
2. **What answers without doing the work.** Some frameworks are here and
   give the answer a Mac gives when it cannot help: AudioToolbox,
   AVFoundation and NSSound read WAVE, AIFF, CAF, MPEG-4, AAC and MP3 files with
   uncompressed sound, AAC-LC or MP3, but no other compressed sound (AudioToolbox
   and AVFAudio write the first three, uncompressed only, and AAC-LC into
   MPEG-4; AVAssetWriter writes WAVE, and AAC-LC in `.m4a` and `.mp4`), AVAudioEngine
   plays and records without effects, AVAudioConverter has the same formats, and nothing
   decodes video (programs that bring their own decoders are fine), Vision's requests fail, and Bluetooth, game controllers and
   cameras are never found. Windows, events and
   accessibility are known for the program itself only.
3. **A JavaScript engine** behind JavaScriptCore and WebKit. Scripts do not
   run today.
4. **Behaviour behind the names:** drawing and layout faults, and methods no
   test has reached. With nearly every name above in place, this is now most
   of the work.
5. **The names still missing** are mostly private window server calls, Sun
   RPC, neural networks on the graphics card, and classes newer than the
   macOS 15 that bitten reports.

## What works today

| Kind of program | Status |
| --- | --- |
| Command-line tools written in C against libSystem | Runs, within the implemented calls |
| Go programs for macOS, with or without cgo | Runs: scheduler, GC, signals, network poller, `os/exec`, ptys |
| Programs that execute raw `syscall` instructions | Runs for the BSD calls listed in `src/loader/rawsys.c` |
| Grand Central Dispatch (queues, groups, semaphores, sources) | Runs, including dispatch objects under ARC |
| CommonCrypto, zlib, libcompression, iconv | Runs: SHA/MD5/HMAC, AES, PBKDF2, inflate/deflate, LZ4, LZFSE, LZVN |
| Objective-C (runtime, ARC, blocks, NSInvocation) | Runs: messaging, categories, protocols, weak references, forwarding |
| Foundation | Mostly runs: collections, strings, data, dates, formatters, files, URLs, JSON and property lists, run loops, timers, KVC/KVO, archiving, tasks and pipes, XPC (within the process), Apple events and Cocoa scripting, URLSession over libcurl (HTTP/1.1, HTTP/2, TLS, WebSockets) |
| Swift programs | Runs: bitten has its own Swift runtime (metadata, generics, existentials, parameter packs, concurrency, key paths, reflection) and its own Swift standard library build, plus Foundation, Combine, Observation, RegexBuilder, CryptoKit, Network and other overlays |
| AppKit | Partial but large: windows, views, controls, text, menus, toolbars, popovers, alerts, open/save panels, split views, drag and drop, Auto Layout (a Cassowary solver), stack views, layers |
| SwiftUI | Partial: views, modifiers, state, environment, navigation, tables, charts; drawn through AppKit |
| CoreGraphics, CoreText, ImageIO | Runs for drawing, paths, gradients, text layout with real font files, PNG and JPEG |
| Windows on screen | A browser page served by `mrun` (default http://localhost:7681), or X11 windows; both accept mouse and keyboard input |
| OpenGL | Runs up to 4.1, with CGL, GLU and `NSOpenGLView`, on the Linux machine's own OpenGL (needs `libEGL.so.1`, from Mesa or a GPU driver) |
| Metal | Runs: shaders from compiled libraries and from source, render and compute passes, textures, drawables. Drawn by the host's Vulkan driver where a graphics card can (Vulkan 1.3; not yet tried on a real one), else on the processor, which has no compressed textures or smoothed multisampling. `BITTEN_METAL=software` keeps it on the processor. No tessellation, ray tracing or mesh shaders |
| OpenGL | Runs on the host's driver through EGL (the GPU where there is one), legacy and core contexts up to 4.1; each finished frame is copied into the window |
| Asset catalogs | AppKit and SwiftUI read named bitmap images from `Assets.car` (the main bundle's and package resource bundles'), including packed atlases and banded deepmap2 bitmaps. Vector renditions are not drawn |
| Saved passwords (keychain) | Runs, by SecItem and the older SecKeychain calls: encrypted with a key that the desktop's Secret Service keeps, or **not encrypted** where there is none, as in the container (see [Saved passwords](#saved-passwords)) |
| launchd | Emulated: `launchctl` bootstrap/bootout/kickstart/print/list work against a job table |
| Objective-C and C++ exceptions | Runs: throw, catch, rethrow, cleanups, `exception_ptr`, through Mach-O and host frames |
| C++ standard library | Runs: strings, streams, files, locales, number, money and time parsing, `<regex>` support, `system_error`, `filesystem`. Missing: `pmr`, floating-point `to_chars` |
| arm64-only binaries | No: x86-64 slices only (universal binaries are fine) |
| Disk images | HFS+, HFSX and APFS volumes. Not encrypted or segmented images |

### Programs it is checked with

`tests/compat/queue.json` lists 30 entries across AppKit, Qt, wxWidgets, SDL,
OpenGL, Metal, Electron, Java and command-line programs, among them VLC,
HandBrake, Audacity, Blender, Wireshark, Obsidian and DBeaver. In the last
full runs (2026-12-29) all 30 opened a usable window or gave the right output,
and 24 of the 25 with windows took a step past the first one (Signal waits for a
phone); in one of the two muCommander stopped at its splash window.
They are test cases: bitten has no code that asks which program is running.

"Opens" is not "every feature works". Known gaps: sign-in pages and plug-ins
that need JavaScript, printing (never tried on a real printer), and some
controls that draw wrongly.

The first yardstick, a terminal app (SwiftUI, AppKit and Metal, with a Go
server), also runs end to end, with no required import missing. Its engine
can be used without the window; replace `appcli` with the bundled CLI's name:

```
APP_DMG=/path/to/App.dmg APPCLI=appcli docker compose -f examples/mac-terminal/compose.yaml up
# open http://localhost:7680
```

## Using it

```
docker run --rm -it -v /path/App.dmg:/dmg/app.dmg:ro bitten [COMMAND]

  info                 what is in the image and what state each program is in (default)
  run [ARGS...]        run the app's main program
  exec NAME [ARGS...]  run another program from the bundle, such as a helper tool
  shell                a shell with every program in the bundle on PATH
  check NAME           list every import of NAME that is not implemented
```

Without `DISPLAY`, the container shows windows on a page at
http://localhost:7681 (add `-p 127.0.0.1:7681:7681`). The page shows the
app's windows and types in them, so only `localhost`, `127.0.0.1` and
`[::1]` may open it, and other web pages in your browser are refused. To open
it from another machine, or by any other name, use the address with
`?token=...` that bitten prints when it starts; the token is new each time.
Keep `127.0.0.1:` in `-p` unless you need that: without it, a program on your
network can claim to be `localhost`, which a container cannot check.

With `DISPLAY` set, the entrypoint selects `BITTEN_DISPLAY=x11` unless you
selected another back end. For a local X server (including Xwayland), pass in its socket
and a readable authority file:

```
docker run --rm -it -e DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix \
  -v "$XAUTHORITY":/tmp/.Xauthority:ro -e XAUTHORITY=/tmp/.Xauthority \
  -v /path/App.dmg:/dmg/app.dmg:ro bitten run
```

With Compose, from this directory:

```
DMG=/path/App.dmg docker compose run --rm app            # info
DMG=/path/App.dmg docker compose run --rm app exec appcli version
```

The container needs no extra privileges. It uses `prctl` for syscall user
dispatch (Linux 5.11 or newer) and `arch_prctl`, both allowed by Docker's
default seccomp profile.

Without Docker:

```
make                      # builds build/mrun and the frameworks (gcc, make, clang, lld, swiftc)
build/mrun path/to/macho-program args...
build/mrun --check path/to/macho-program     # what is missing (and unbound weak imports)
BITTEN_DISPLAY_PORT=7681 build/mrun App.app/Contents/MacOS/App   # windows at http://localhost:7681
BITTEN_DISPLAY=x11 build/mrun App.app/Contents/MacOS/App         # windows on the desktop ($DISPLAY)
tools/dmgx extract App.dmg outdir            # unpack a disk image
```

The page listens on this machine only. `BITTEN_DISPLAY_PUBLIC=1` opens it to
other machines, which then need the printed `?token=...`.

Outside the container, select X11 explicitly; `DISPLAY` alone does not
select it. X11 headers are optional at build time and `libX11.so.6` is
loaded at run time. If X11 cannot open, `mrun` uses the browser page.

### Settings

These are environment variables; in a container, pass them with `-e`.

| Variable | What it does |
| --- | --- |
| `BITTEN_APPEARANCE=dark` | Shows programs the dark appearance |
| `BITTEN_SCREEN=WxH` | The screen size programs are told (else the X11 screen's, or 1440x900) |
| `BITTEN_FONT_PATH=DIRS` | Colon-separated font directories, used instead of the usual ones |
| `BITTEN_CLIPBOARD=FILE` | Keeps the clipboard's text in step with this file |
| `BITTEN_OPEN=COMMAND` | Is given the links and files that programs open |
| `BITTEN_METAL=software` | Keeps Metal on the processor; `vulkan` or part of a device's name picks a device; `BITTEN_METAL_DEBUG=1` says what each lacks |
| `BITTEN_DEBUG=1` or `2` | Loader diagnostics |
| `BITTEN_CRASH_REPORT=stderr` | Prints crash reports instead of writing them to `~/Library/Logs/DiagnosticReports`; `0` turns them off |
| `BITTEN_STUBS=zero` | For exploring only: a missing function returns 0 instead of stopping the program |
| `BITTEN_INSECURE_TRUST=1` | **Unsafe:** accepts every certificate without checking it |

### Saved passwords

What programs put into the login keychain is kept in `~/Library/Keychains` of
the home folder they run with, in a file that only you can read:

- **With a Secret Service** (GNOME Keyring, KWallet) on the session bus and
  `libdbus-1.so.3` on the machine, the file is `bitten.keychain`, encrypted with
  AES-256-GCM. The key is an item named "bitten keychain key" in your keyring,
  never a file. When the keyring is locked, its own window asks for your
  password; refuse, and the program is told so as on a Mac.
- **Without one the file is `bitten.plist` and is not encrypted**, and `mrun` says
  so on standard error when it first saves something. This is so in the container,
  over most SSH logins and on machines without a desktop. A key in a file beside it
  would only look like protection, so there is none.

Items saved in the clear are encrypted once a Secret Service is there. After that
nothing is saved in the clear again: with the service gone, programs are told that
no keychain is available. If you delete the key, the passwords cannot be read again;
remove `bitten.keychain` to start anew.

A program can name the programs that may use a password or a private key it saves.
Any other has to ask you first: Allow, Deny or Always Allow. Without a display
nobody can be asked, and it is refused. This holds for programs that use macOS's
calls. It is no protection against a hostile program that you run yourself: it can
read the unencrypted file, or ask your unlocked keyring for the key.

Encryption protects the file on a disk or backup that someone else reads. It does
not keep programs apart: whatever runs as you while the keyring is unlocked can
ask it for the key. Copies of the old file that the disk or a backup still has are
not erased.

## How it works

`mrun` is a normal Linux program. It maps the x86-64 slice of a Mach-O
executable into its own address space, applies the fixups dyld would apply,
and binds each imported macOS symbol to an implementation inside `mrun` that
speaks Darwin's ABI and is built on Linux and glibc. Where the two systems
disagree, bitten translates: structure layouts, flag and errno numbers,
signals and their saved contexts, thread-local storage through `%gs`,
kqueue on epoll, and raw Darwin system calls caught with syscall user
dispatch. A program that asks for something bitten lacks is told exactly
which symbol.

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains each piece.

## Repository layout

```
src/loader/      Mach-O loader, export registry, raw-syscall dispatch, launchctl, entry point
src/libsystem/   libSystem: files, processes, threads, signals, sockets, kqueue, ttys, sysctl
src/frameworks/  C inside mrun: Objective-C and Blocks runtimes, the Swift runtime and
                 concurrency, CoreFoundation, CoreGraphics, CoreText, dispatch, Security,
                 compression, the display server, URL loading over libcurl
frameworks/      frameworks built as Mach-O: Foundation, AppKit, SwiftUI, Combine,
                 QuartzCore, Metal, Network, CryptoKit and others (Objective-C and Swift)
overlays/        Swift overlays (Darwin, Dispatch, CoreGraphics, ObjectiveC, os, ...)
stdlib/          building the Swift standard library for bitten
sdk/include/     bitten's own headers and module maps
src/include/     shared headers (Mach-O format, Darwin ABI layouts)
tools/           dmgx (.dmg extractor), code generators, the progress chart
docker/          container entrypoint and macOS-style login
examples/mac-terminal/    Compose file and terminal viewer for the target app
tests/           Mach-O tests: c, objc, foundation, appkit, swift, swiftlib, go, media, ...
docs/            architecture, roadmap, disk-image format, library coverage
```

## Tests

```
make check        # Mach-O tests; needs clang, lld and swiftc; Go tests need Go
make check-dmgx   # disk-image reader
make check-compat # the app compatibility runner's own logic
docker build --target test .   # everything, in a clean container
```

With a local image built as `bitten`, set `APP_DMG` to your disk image and
`APPCLI` to the bundled CLI's name. Then `tests/e2e/target-app.sh` checks
the server and CLI in a container, down to a command typed into bitten's
terminal viewer. It does not exercise the app's own window.

GitHub Actions builds the test and runtime images on every pull request and on
`main` (`.github/workflows/ci.yml`).

`tools/dmg-compat` runs real apps: it downloads each `.dmg` listed in
`tests/compat/queue.json` (checked against its SHA-256), unpacks it, lists
the imports bitten lacks, launches the program with no desktop, goes on past
its opening dialog with the clicks and typing the queue has for it, and writes
its output, errors, screenshots and a verdict per app, and a summary that groups
the failures by cause. A crash counts also when the program's own crash reporter
keeps its windows up. `tools/dmg-compat VLC` runs one app;
`tools/dmg-compat --help` describes the queue format.

`tools/library-coverage.py --out docs/progress --readme README.md` measures the
libraries again and rewrites the chart and table above, from the same images
(about 3 GB to download, 10 GB on disk). `--missing` lists what is not there,
most wanted first, and `--verify` compares the count with what the loader binds.

`tools/app-scan.py scan FOLDER` lists what one unpacked program asks for that
bitten lacks, methods included, without running it, and `rank` counts many such
lists together.

The tests are real Mach-O programs. C tests are compiled for
`x86_64-apple-macos` against hand-written declarations and linked with LLVM's
`ld64.lld` against a stub libSystem generated from bitten's own symbol list,
so no Apple SDK is involved. Go tests come from the Go toolchain's own macOS
linker.

## Scope and limits

- Linux x86-64 hosts and x86-64 Mach-O code only. There is no CPU emulation.
- The macOS version reported to programs is 15.0.
- Programs are not sandboxed from the container: a Mach-O program can do
  whatever a Linux program in the same container could.
- Certificates are checked by the host's OpenSSL 3; without it none is trusted.
  Revocation is looked up only when a program asks for it, so by default a
  revoked certificate is accepted.
- A file link to an application starts it only from an Applications folder or from the
  program's own bundle, as nothing here asks before a downloaded program runs.
- An MPEG-4 recording is normally complete only once its file is closed: if the
  program dies first, it cannot be opened.
- You are responsible for having the right to run the software you mount.

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): design of the loader and the layer
- [docs/ROADMAP.md](docs/ROADMAP.md): the layers still to build, in order
- [docs/DMG-FORMAT.md](docs/DMG-FORMAT.md): disk-image support

## License

MIT, see [LICENSE](LICENSE). bitten contains no Apple code. Format and
interface knowledge comes from public documentation and from observing
programs run. In a few places published open-source material was read as a
reference for behaviour, not copied: Apple's open-source libproc wrapper for
return-value conventions, the LZFSE reference implementation, and the HFS+
technical note and decmpfs layouts cited in
[docs/DMG-FORMAT.md](docs/DMG-FORMAT.md).
