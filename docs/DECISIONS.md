# Decisions and dead ends

## Decisions

### No virtual machine
Running macOS in QEMU inside a container works but boots a whole operating
system: gigabytes of disk, minutes to start, and a licence question. The
project owner ruled it out. Everything here runs macOS programs as ordinary
Linux processes.

### Our own layer, not Darling
[Darling](https://github.com/darlinghq/darling) is the established
open-source macOS compatibility layer for Linux. Building on it (from
source) was the recommended starting point, because a macOS userland is an
enormous surface. The owner chose a from-scratch implementation with no
third-party compatibility code. The consequences are accepted knowingly:

- Small, readable, MIT-licensed, and every line is understood.
- Command-line and server programs are reachable quickly (the Mac app server ran
  within the first day).
- Graphical apps need Objective-C, Swift, Foundation, AppKit and SwiftUI.
  These now run the target's windows, but each is a subset; a window
  opening does not mean every view works (see [TARGET-APP.md](TARGET-APP.md)).

No Darling code, headers or binaries were used.

### What counts as "third party"
bitten implements the Darwin interfaces rather than shipping Apple system
libraries or calling another compatibility layer. It can use host
facilities for the work behind those interfaces: glibc for system calls,
libcurl for URLSession, open fonts for CoreText, OpenJPEG for JPEG 2000
images and optionally libX11 for display. clang, LLVM's `ld64.lld` and the open-source Swift compiler build
bitten's Mach-O libraries; Go also produces test programs. Compiling an
uncached Metal shader needs Python and a compatible clang at runtime.

### OpenGL is the host's, through EGL
OpenGL is the same specification on both systems with the same C calling
convention, and Linux has complete implementations: Mesa (which also draws
on the CPU) and the GPU vendors' drivers. bitten binds each `gl` call to the
host's and writes what is Apple's own: CGL, GLU, the `APPLE` extensions and
AppKit's classes. This is the same line as libcurl and OpenAL: a host
facility behind a Darwin interface. Contexts draw off screen and a finished
frame is copied into the view's window, so the browser and X11 displays both
work and OpenGL never needs a Linux window. The cost is that copy.

### Implement macOS libraries natively, not by running Apple's
The alternative design keeps Apple's own userland (`libSystem.dylib`,
Foundation, ...) and emulates only the kernel beneath it. That needs Apple's
binaries, which cannot be distributed and are not in a `.dmg` anyway. So
bitten implements the library interfaces itself: C and assembly in the
Linux executable and Objective-C and Swift in Mach-O libraries.

### One registry for native implementations
The loader looks in the named Mach-O library first. Native implementations
share a registry keyed by symbol name, not library name. For unresolved
system-library imports the loader can also search other loaded images:
programs sometimes import a symbol through a different library's re-export.

### Layer on glibc rather than on raw Linux syscalls
Using glibc gives a tested `malloc`, stdio, resolver, locale and pthreads
for free. The cost is two thread-pointer registers in play (`%fs` for glibc,
`%gs` for Darwin code), which x86-64 Linux allows.

### Raw syscalls through syscall user dispatch
Options considered for `syscall` instructions inside Mach-O code: rewriting
the instructions at load time (fragile, misses generated code), seccomp
filters with `SIGSYS` (cannot tell host callers from Mach-O callers without
an address filter and cannot be changed later), and ptrace (slow, needs a
supervisor process). Syscall user dispatch is the kernel feature built for
exactly this and costs nothing on the normal path. It requires Linux 5.11.

### Real directories except for bitten's system files
The container has `/Applications`, `/Users`, `/private/tmp` and friends.
`dx_path` checks the framework root for missing read-only system files
and redirects a missing `launchctl` to `mrun`. Ordinary application paths
are left alone.

### Fail honestly
- An unimplemented strong function import is bound to a stub that names the symbol when
  called. Nothing returns made-up success by default (`BITTEN_STUBS=zero`
  exists for exploration: missing functions and unanswered Objective-C
  messages are named on stderr and return zero).
- Certificates are judged by the host's OpenSSL with the machine's roots or
  the program's own anchors; without OpenSSL 3 the answer is "not
  trusted". The override that accepts everything is opt-in and logs a warning.
- Revocation is looked up, by OCSP and then CRL, only when the program adds a
  revocation policy or hands over an OCSP response: with the SSL policy alone a
  revoked certificate is accepted. It is looked up last, for a chain that is
  good otherwise. When the chain fails for another reason, as an expired
  certificate does, nobody asks, so a program that makes an exception for that
  reason lets a revoked certificate through too.
- Text converts between the encodings the host's iconv knows, and two written
  here (NeXTSTEP's and non-lossy ASCII). A number that names no encoding, or
  one that is not converted (Symbol, HZ, Greek Mac OS), converts nothing. It had
  been taken for UTF-8.
- Transforms between scripts are the host ICU's. Without ICU marks can still be
  stripped, and every other transform says it failed.
- The display back end transports windows drawn by the app through
  bitten's frameworks. It is distinct from the separate terminal viewer.

### The disk-image reader is Python
`dmgx` runs once per container start, is I/O-bound, and benefits from the
standard library's zlib, bz2 and lzma. The loader stays native because it
maps and enters executable code.

### Test with real Mach-O programs
Tests are compiled to Mach-O and run under `mrun`, rather than unit-testing
translation functions on the host. A test that passes has gone through the
loader, the fixups and the ABI for real. Go programs are part of the suite
because the Go runtime is a demanding client: it uses signals to rewrite
register state, its own thread-local slot, kqueue, and `LC_UNIXTHREAD`.

### Ship higher-level frameworks as Mach-O libraries
Foundation and everything after it (AppKit, ...) is thousands of methods on
hundreds of classes. Writing those as C functions registered one by one
would be slow to write and painful to read. Instead bitten compiles its own
Objective-C sources for the macOS target and ships them as Mach-O
frameworks that `mrun` loads like any app library. Swift overlays and
frameworks such as SwiftUI use the same loader. Objective-C costs a build-time
dependency on clang and lld, and buys ARC, categories, literals and blocks
in the implementation language. The C side keeps what must exist before any
Mach-O image loads: the runtime, CoreFoundation and the bridged class
objects.

### Our own SDK headers
Tests and frameworks compile against headers written for this project
(`sdk/include`), not Apple's. They declare only what bitten implements, so
"it compiles against the SDK" is a meaningful statement about support.

### Delegated work
Three self-contained pieces were written by a second coding agent (Codex) to
written specifications and then reviewed, built and verified here: the
disk-image reader, and the CoreFoundation / Security / libproc / resolver
batch. The pull requests say so.

### Draw once; send the window to a browser or to X11
AppKit presents a bitmap and reads events through the same interface
(`src/frameworks/display`) whichever back end is selected. The browser
needs no host display server: `mrun` serves a page that receives frames
over a WebSocket, draws a canvas per window and sends input back. The
server uses port 7681 by default (`BITTEN_DISPLAY_PORT`) and binds to
loopback unless `BITTEN_DISPLAY_PUBLIC` is set; the container image sets it
so a published port works.

Any page open in the user's browser can connect to a port on this machine, so
the server judges a request by what a page cannot set (`access.c`). `Host`
must be `localhost`, `127.0.0.1` or `[::1]`, or the address must carry the
random token printed at the start. A WebSocket's `Origin`, when there is one,
must be the host and port in `Host`, token or not. Ports are compared only
with each other, since a container's may be published as another. A client
that is no browser can say any `Host`, so a connection that is not from
loopback needs the token whatever it says. In a container every connection
comes from outside, and the image says so with `BITTEN_DISPLAY_FORWARDED`;
there the `127.0.0.1:` in `-p` is what keeps the network out. The page
refuses to be shown in a frame, where another page could have the user's
own clicks and keys land in it.

Direct `mrun` uses the browser unless `BITTEN_DISPLAY=x11` requests the
X11 back end. In contrast, `docker/bitten` defaults to X11 when given a
nonempty `DISPLAY`, preserving any explicit nonempty `BITTEN_DISPLAY`.
The X11 back end gives the host window manager a window per Mac window;
on Wayland this uses Xwayland, not a native Wayland client. Xlib headers
enable the back end at build time. Only selecting it loads `libX11.so.6`;
if it cannot start, `mrun` falls back to the browser.

### The menu bar belongs to the active application
AppKit draws the same menu bar, status buttons and popup windows on the
browser page and X11. A page connects to one program's display server;
it can show many windows, not several independent applications. It sends
its viewport size in CSS pixels on connection and resize. Fit menus to
that rectangle without moving the application's virtual screen origin
when a laptop browser resizes. Viewers share one layout; the latest
viewport wins. Older protocol clients that never send a viewport retain
the separate status panel. While a menu is open, a transparent layer
catches outside clicks without changing the keyboard target. Command
shortcuts use the browser's Meta key; desktop shortcuts intercepted by
the OS or browser never reach the page.

On X11 the bar
and its menus are undecorated, outside the window manager's placement
rules. They must not take the key window away from the action's target.
Grab the pointer and keyboard only while tracking an open bar menu.
If either grab fails, cancel the menu and release any partial grab. If
AppKit stops taking events for two seconds after a press, the X11 viewer
releases both grabs independently and queues a cancellation for that
menu, without replaying input. A process stopped by `SIGSTOP` cannot
run even its viewer thread; resume it or terminate it from outside.

X focus changes hand the bar over. An X selection (`_BITTEN_MAIN_MENU`)
also lets an application without a focused window yield to the next one.
Status buttons live at the right of their application's bar. A program
with only status items gets a strip just wide enough for them, without
claiming the selection. There is no system-wide status service: items from
separate processes are not combined and independent strips can overlap.

Use the current desktop's `_NET_WORKAREA` (the window manager's allowance
for panels and their struts), or the root rectangle if it is unavailable.
Clip it to the primary RandR monitor, or the first if none is primary.
Without RandR 1.5 use the shared desktop as one screen. As elsewhere on
X11 a point is one root pixel, not a separate scale for each monitor.
`NSScreen.visibleFrame` reserves the status bar thickness below the top
of that area; hiding the bar returns that space. Auto-hide leaves a
one-pixel target. Do not set a strut ourselves: switching applications
would resize unrelated Linux windows. A window maximized by the host
can therefore extend behind the bar.

### A C++ standard library of our own, not LLVM's
macOS programs import several hundred functions from `libc++.1.dylib`: string
and stream members, locale facets, number parsing. Building LLVM's libc++ for
the Mach-O target would have supplied them. The owner chose instead to have
one abstract library of bitten's own cover those areas, with no LLVM code in
it. `frameworks/libcxx` is written as a whole library, by area, rather than
by collecting the symbols one app misses, so the next app finds them too.

It replaced C functions that built C++ objects by hand. C++ source gets
vtables, RTTI, construction order and mangled names from the compiler, and
`char` and `wchar_t` from one template. LLVM's published list of symbol names
served to measure coverage; it is not in the repository.

## Dead ends and corrections

- **`LC_UNIXTHREAD` means "static binary".** Wrong. Go's linker emits it for
  dynamically linked macOS executables and expects the kernel's initial
  stack layout. First treated as unsupported; now implemented.
- **argv from the host stack.** Passing Linux's `argv` straight through
  crashed Go at start: it walks past `envp` looking for
  `executable_path=`, and found the ELF auxiliary vector instead.
- **The pty failure.** `open : no such file or directory` when the Mac app created
  a terminal was first blamed on the `TIOCPTYGNAME` ioctl (implemented and
  fine), then on a missing working directory. `strace` showed
  `syscall_0x2000036`: the binary issues the ioctl as a raw Darwin system
  call. That finding produced the syscall-dispatch design.
- **Fake malloc zone.** `malloc_default_zone()` returned an opaque token;
  SQLite called through its function table and jumped to address 0.
- **`sysctl` integer width.** Returning 8 bytes for `hw.pagesize` into a
  4-byte buffer made Go abort with "failed to get system page size".
- **`SOL_LOCAL` is level 0, the same number as `IPPROTO_IP`.** Peer
  credential options were being read as IP options; they are now told apart
  by socket family.
- **A thread handle race.** `pthread_join` on a thread that had not started
  running read an unset host thread id. It showed only outside the
  debugger.
- **Project names.** The repository was created as `dmgbox` and renamed by
  the owner to `scion`, `galapagos` and then `bitten` during the first day.
  Environment variables are `BITTEN_*`.

### Cross-compile Swift on Linux with bitten's own SDK
The swift.org Linux compiler can emit x86-64 Mach-O without Apple's SDK.
`tests/swift` uses `-parse-stdlib` and builtin types to isolate runtime
behavior. The same compiler builds bitten's `Swift` module, overlays and
frameworks; `tests/swiftlib` imports them as a program would. The image
ships these guest libraries, not the host Swift toolchain.

### The standard library is Swift source of our own, matched by declaration
Apple's `libswiftCore` is not ours to ship, and its source is not ours to
copy. What programs bind to are symbol names, and Swift symbol names are a
function of declarations: a `public struct Int` with a
`public init(_ _value: Builtin.Int64)` in module `Swift` produces exactly
the symbols Apple's does. So `stdlib/` re-declares the public API (taken
from the demangled imports of real programs and the documented API) with
implementations written here. Layouts of `@frozen` types follow the ABI,
because programs inline against them.

### Metal source becomes C++, and clang compiles it
The Metal Shading Language is C++14 with attributes, address spaces and a
standard library, so `tools/metal/source.py` rewrites only what C++ lacks and
leaves the rest to clang, which the image already has for AIR. The standard
library and the renderer are written here; no shader cross-compiler or Metal
translation layer is used. A shader is an ordinary function on the
processor, called through the structures in `tools/metal/shader_abi.h`; its
version is part of the cache key, so raise it with every change there.

### For a graphics card, clang's LLVM IR becomes SPIR-V
`tools/metal/source.py --gpu` compiles the same C++ to LLVM IR for a machine
without particulars (`spir64`), and bitten's own translator writes a Vulkan
SPIR-V module for each shader: `llvmir.py` reads the IR, `structure.py` turns
its jumps into SPIR-V's nested blocks, and `translate.py` writes the
instructions with `spirv.py`. LLVM's SPIR-V back end and other shader
translators are not used. What follows from that:

- A shader is one function: every call is inlined, so recursion is refused.
- A pointer to a buffer is a 64-bit address. A pointer to a variable is a
  distance into an array of the variables it may refer to, and one that may
  be either says which in its top bit.
- Textures and samplers are places in tables that all shaders share.
- What the renderer has to know of a shader, such as its inputs and the
  numbers of its constants, is in a text file beside the module.
- What a card cannot do fails when the library is compiled, by name.
- A compiled library (`.metallib`) already holds LLVM IR. `air.py` writes
  Apple's `air.*` functions and each entry point's arguments in LLVM IR too,
  and the same translator takes it from there. A function it cannot translate
  is left out of the library and named on the error output. The initializers
  that Metal's compiler writes for function constants run on the processor,
  in the library's `bn_constants_set`, and the shader gets their results.

`tests/metal/translate.sh` translates the shaders of the Metal tests and has
`spirv-val` check them.

### Metal on a graphics card is the host's Vulkan driver
Linux reaches a graphics card through Vulkan as macOS does through Metal, so
`src/frameworks/metal/vk_*.c` gives Metal's work to the host's driver. The
loader is opened when a program first asks for a Metal device. `vulkan.h` is
what `frameworks/Metal` calls. It draws wherever there is a graphics card that
can do all it needs: Vulkan 1.3 with buffer addresses and tables of textures
that can be changed while in use. The device answers with what the card can
do. Elsewhere the processor renderer draws, also where Vulkan has only a
driver for the processor, as bitten's own is made for that.

`BITTEN_METAL=software` always chooses the processor renderer, part of a
device's name chooses that device, and `vulkan` the best one there is, even
in the processor. `BITTEN_METAL_DEBUG=1` says what each device lacks.

- Images stay in one layout, and one barrier for all memory stands between
  passes: Metal tracks what depends on what, and programs do not say.
- All queues share the driver's one queue and one timeline semaphore. Work
  that waits for an event is held back until what signals it has been sent.
- Shaders that read their colour target get a copy of it before each draw.
- A finished frame is read back into memory and drawn in the program's window
  like any other layer. Showing it without that copy is left to do.
- Three frames of a layer are under way at most, as on macOS.

`tests/metal/vulkan.sh` runs the Metal tests this way with Khronos's
validation layer (`BITTEN_VULKAN_VALIDATE=1`). Mesa's driver for the
processor, lavapipe, is enough for that. Its speed says nothing of a card's.
`tests/metal/card.sh` checks and times a real card.

### Open source libraries macOS ships are the host's copy
ICU, expat, ncurses with panel, libedit, CUPS, libxml2, libxslt and SQLite are the same source on both
systems, so a program's imports bind straight to the host's library
(`src/frameworks/hostlib`). That is right only where the structures are the
same too. Compared by their headers and by what programs do with them, these are not,
and have a wrapper in between: ncurses' `cchar_t` (the host's carries a colour
pair more), its mouse masks (64 bits and six per button against 32 and five),
and every call that takes one of Darwin's `FILE`s. Names known to differ are
listed in `hostlib.c` and never bound, so a program that needs one is told its
name instead of being handed the wrong layout. A host without the library
costs the program that library, not its start.

### Devices and services that are not here say so as a Mac does

Programs look for Bluetooth, game controllers, cameras, smart cards, passkeys,
Vision's models and the like. Each of these frameworks has its real classes,
and answers what macOS answers on a Mac without the thing: a manager tells its
delegate that it is unsupported, a browser ends its search with nothing found,
a request fails with the framework's own error. None pretends to have looked:
a barcode request fails rather than finding no codes. What is only data
(haptic patterns, CoreML's arrays, a controller a program makes itself, MIDI
event lists) works in full. Disks and accounts are the host's own, read from
`/sys`, `/proc` and the C library; Kerberos is the host's MIT library, behind
wrappers because macOS packs its structures to two bytes.

### Applications are looked up where they are, not in a database

macOS keeps a database of every application it has seen. bitten has none: it reads
the `Info.plist` of the applications a program brings with it, of the one it is
inside of, and of those in the Applications folders, each time it is asked. One
that is started gets the URLs meant for it in its environment, as no process here
delivers Apple events to another. The Linux desktop's own programs are not
listed, but for the opener that web and mail links go to.

The running applications are this user's processes that this loader runs, whoever
started them, read from `/proc`. A menu bar application and its login helper
each start the other unless it runs, so one that saw only what it started itself
would go on for ever. A link always starts a new process, so two applications that
answer links with links have no such end: the ninth in a row is refused.

### A link starts only installed applications

`openURL:` with a file link to an application starts it only from an Applications
folder or from the program's own bundle, going by where symbolic links lead. Any other is refused, and either way a line says so. Programs
hand the links of documents and web pages to `openURL:`. On a Mac, Gatekeeper asks
before a downloaded application first runs; nothing asks here, so one click could
have run whatever lay in a downloads folder. The calls that name an application to
start (`openApplicationAtURL:`, `launchApplication:` and the like) start it from anywhere,
as there it is the program's own choice.

### Compressed sound is decoded by our own code
`coreaudio/aac_decode.c` decodes AAC-LC, beside the encoder that was already
here and from the same tables of the standard. FFmpeg's libraries on the host
would have covered more formats at once, but with licences of their own and
versions that differ between distributions, and the program would lose its
sound where they are missing. As on macOS there is one decoder, which
AudioConverter has. Files are found their way around in one place too,
`coreaudio/sound_file.c`, below AudioFile; ExtAudioFile decodes on top of
that, and AVFoundation reads files through both.

- What is not decoded fully is not opened: HE-AAC that says so, frames of 960
  samples, coupling channels, channels described by a program config element.
  HE-AAC that does not say so plays without its upper half, as in any LC
  decoder.
- AVFoundation refuses a file with a video track as a whole: there would be no
  picture, and a player would not say so. AudioFile, which is asked for the
  sound alone, reads it.
- `coreaudio/mp3_decode.c` decodes MPEG audio Layer III, all of it but
  checksums, which are skipped. Its Huffman codes were not taken from another
  decoder's source: they were found by giving two decoders frames made by hand
  and seeing what each code came out as, and both gave the same complete codes.
- Sound in a packet of MP3 that is damaged, or that goes on from packets that are
  not there, is silence and no error, so that a file plays on after it. A packet
  that is not a whole one of the stream's rate is an error, as in AAC.
- An MP3 file has no table of its packets, so `sound_file.c` walks through all of
  it when it is opened. It trims the encoder's delay and padding when the
  encoder's note (LAME's) tells them, and nothing otherwise. A place in the middle
  is decoded from as many packets before it as it needs to come out bit for bit as in
  a pass from the start; `kAudioFilePropertyPacketToRollDistance` tells how many.

### A file of sound is whole while it is written
`coreaudio/sound_write.c` makes the start of a file, and AudioFile learns what
it has made by reading that with `sound_file.c`, so there is one idea of each
format. After each write the sizes in the file are brought up to date: two or
three small writes more, and a recording whose program dies can still be
played. A program that wants it otherwise says so
(`kAudioFilePropertyDeferSizeUpdates`). For the same reason
`ExtAudioFileWriteAsync` does not keep anything back.

MPEG-4 files are the exception (`sound_movie.c`). Their tables name every
packet and come after all of them, so to renew them after each write would cost
more the longer a recording gets. They are written when the file is closed or
optimized, and after each write only for a program that turns the same property
off. A recording whose program dies before that cannot be opened. On a full disk
the last packets give their room to the tables, since the rest is worth nothing
without them, and closing says so with an error.

`AVAssetWriter` gives such a file its sounds at their times. An edit list could
say where there is nothing, but many readers, ours too, take one stretch of
sound only, so gaps are encoded as silence. Times that are only rounded, or a little late in a
recording, would make clicks: up to a tick of their scale, or a tenth of a
second where the input expects its data in real time, they are not taken for
gaps. The distance is reckoned from the session's start, so it cannot add up.
WAVE files are written as before, one sample after another.

Packets that are passed through have nothing to encode silence with, and cannot
be cut. All of them go into the file, and its edit says what is heard: from the
session's start to its end, without what is trimmed, after an empty edit if the
sound starts later. What the file cannot say is an error: packets that overlap,
or trimmed frames in the middle. The packets before it stay as a file.

Where such packets leave a gap, or their clock drifts from the one that times
them, the file says so by how long a packet lasts (`stts`), which is what other
readers go by. Filling the gap would put packets there that nobody gave, and
closing it would move all that follows. How closely times are followed depends
on what they are:

- Times in the file's own frames are kept to the frame.
- Rounded ones are kept within their rounding, and a packet moves only as far as
  that asks for, so that rounding does not become a gap at each packet.
- In a recording in real time they say when a packet arrived. There the packets
  follow the average of about 256, to 5 milliseconds and by a frame for each
  packet at most. That is quicker than clocks drift. A tenth of a second at once
  is a gap.

An overlap is told from drift by its size: two frames in a thousand, and a
millisecond over that. What is decoded from such a file follows the times to a
millisecond, a frame at a time, and the player holds the last sample over a hole
of less than that, since silence there would click. AudioFile and what is
built on it have packets without times, and so give the sound without its gaps,
as they do without the silence before it.

### AVAudioEngine's nodes are pulled, by the unit that plays or by hand
The output asks the nodes that lead to it for floats, a quantum at a time
(`AVFAudio/AVAudioNode.m`), on the thread of the same output unit that everything else
plays through. Rendering by hand asks the same way, so the tests that
compare samples there speak for what is heard.

- One lock is held while a quantum is rendered and while connections change. That
  is what makes a node that was cut off safe to free. What a program asks for often
  (whether it runs, formats, times, volumes, everything about a player) never
  takes it, since a block that is rendering may itself be waiting for the thread
  that asks.
- Each node counts its frames on the engine's timeline, also one that was
  attached late, so that two players told the same time start together.
- A node that several others read keeps what one has had and another has not:
  they may read at different rates.
- The output unit runs at the rate of what is connected to the output, and the sound
  server converts it if it has to. A mixer that was given no format takes the
  output's, so sound is converted once at the most.
- A rate is changed by AudioConverter, by a filter and not by interpolation. The
  filter reads 64 frames ahead, and is not the converter's default: programs that do
  not ask for quality get the frames they always got.
- `AVAudioConverter` always asks for the filter. It gives packets to AudioConverter one
  by one, as AudioQueue does, so that a damaged one is the only one lost.
- The microphone is a second output unit with only its input on, on a thread of its own.
  A tap has the frames from there, all of them. The output has another clock, so between
  the two is a queue: it is let run full to 0.3 s and then loses its oldest frames, and
  a rate is not bent to keep it even.
- Units and queues use libpulse's threaded main loop directly. The thread with the
  samples reads or writes as much as it can before waiting. A stop can wake that
  wait, unlike a read or write through libpulse-simple. There is no extra handoff
  for each block and no thread left waiting for a device to come back.
- The unit or queue lock protects the stream pointer; the main loop lock protects
  the stream. Callbacks from libpulse only need the latter. What is being stopped
  has half a second **without progress**, not a limit on how much sound a program may
  queue, and none of it passes while the queue is paused. Before a stop there is no
  limit: a device may need seconds to wake up. An immediate queue stop or reset
  discards the stream; a pause corks it for the next start.
- Whether the sink is suspended does not shorten a stop. After a pause the sink may
  still be asleep when the sound goes on, and that sound would be lost.

### PDF files are read, drawn and written by our own code
CoreGraphics draws PDF pages with the same paths, glyphs, images and layers
as anything else, so `pdf_draw.c` turns a page's operators into them. The
other way round, a context made by `CGPDFContextCreate` hands each drawing
call to `pdf_paint.c`, which writes it as operators, with the outlines of the
fonts it used. A page drawn into such a context is copied with its objects,
not drawn again.

- A damaged file is read by looking for its objects, since most viewers do.
- Files that need a password open locked. One to be written with a password
  is refused: we do not encrypt, and an open file would not be what was asked.
- Annotations are not drawn: that is PDFKit's part.
- Not covered: JBIG2 images, ICC profiles (the device space nearest to them
  is used), knockout groups, overprint and transfer functions, and the
  predefined Chinese, Japanese and Korean character maps that are not Unicode
  or identity ones.

### Event taps and window lists know this program alone
There is no session of other programs to look at: the display gives each
program the input for its own windows. That is what event taps
(`eventtap.c`) see, change or keep, what event sources count, and where
`CGEventPost` puts an event. A tap is asked on the thread that takes the event
from the display, since the answer is needed before the event goes on, and only
once its run loop source has been made. `CGWindowListCopyWindowInfo` and
`CGWindowListCreateImage` (`windowlist.c`) likewise cover the program's own
windows, as macOS lets a program see those without asking. The screen itself is
not shown to it: those calls answer as macOS does without that permission.

### The keychain's key is the Secret Service's, or there is none
The login keychain is one file, sealed with AES-256-GCM as a whole, so account
names are as hidden as passwords and a changed byte is noticed. Its key is random
and kept by the desktop's Secret Service, which locks with the user's login; it is
asked for at each request, so a keyring that is locked counts at once. libdbus is
loaded when it is there, like libpulse, and is not a dependency.

- **No Secret Service: the file is in the clear**, and says so. The alternatives
  were a key file beside it, which hides nothing from whoever can read both; a
  password of bitten's own, asked for by programs that expect none; and refusing to
  save, which signs people out at every start. The store was in the clear before.
- **Sealed once, never in the clear again.** With the service gone calls fail
  (`errSecNotAvailable`), else stopping it would turn encryption off.
- **What is in the clear can be read while the keyring is locked**, without a
  question, but saving asks, and fails when the user refuses.
- **A new key only for a new file.** One that is there and cannot be opened is
  left alone (`errSecAuthFailed` when the keyring has no key, `errSecDecode` when
  the file is damaged), as is a damaged `bitten.plist`, which used to be
  overwritten.
- The sealed file has another name than the old one: an older bitten starts a
  `bitten.plist` of its own beside it instead of overwriting it, and what it saves
  there is taken in later.
- The key crosses the bus by the service's "plain" algorithm: who can listen on
  the user's own socket can ask for it as well.
- Access groups, and the keychains a program makes for itself, are kept apart in
  what the calls find.
- **Access lists are checked by the calls, and guard against no more than that.**
  A program that is not on an item's list has to ask the user before it reads a
  password, before it reads or exports a private key, signs with it or uses it for
  TLS, and before it changes the list. A key object has its item's list with it,
  into another keychain too. This stops programs that go by the calls. It does not
  stop a hostile one of the same user: Security runs inside each program here,
  where a Mac has a process of its own for it. Such a program can read
  `bitten.plist` itself where there is no Secret Service, and can ask an unlocked
  service for the key where there is one.
- An item without a list is any program's, where a Mac would trust its maker alone.
  Any program may delete an item or give it other contents, as before.
  `SecItemImport` does not act on a list in its parameters: what it imports has none.
- A program is known by its executable's digest, as unsigned code is on a Mac, so an
  updated one has to ask the user again.

### Scroll bars overlay the content unless the user says otherwise
Apple's page for `+[NSScroller preferredScrollerStyle]` gives the rule: the
user's "Show scroll bars" setting decides, and on "Automatically based on
mouse or trackpad" the pointing devices that are connected do. A Mac with a
trackpad shows overlay bars, one with a plain mouse legacy bars that take
their room from the content.

bitten follows the setting (`AppleShowScrollBars`: `Always` is legacy,
`WhenScrolling` and `Automatic` are overlay), also when it changes while a
program runs: every scroll view takes the new style, and then
`NSPreferredScrollerStyleDidChangeNotification` goes out. A program can be
started with `-AppleShowScrollBars Always` to see its other layout.

Without the setting it is overlay, whatever is plugged in, because:

- The display does not say which device a scroll came from, and with the
  browser display the pointer may be on another computer.
- Events say `hasPreciseScrollingDeltas`, as a trackpad's do. Legacy bars
  would tell the program of another device than its events do.
- A preview should look the same on every machine, and in CI. A Mac's
  built-in display comes with a trackpad, so this is what most users see.

The cost: someone who uses a mouse on a Mac sees bars all the time, and a
layout narrower by 15 points, which here takes the setting to see.

As documented, a scroll view keeps legacy bars when a scroller's class does not
say it is `compatibleWithOverlayScrollers`; a program that draws its own bars
has only those. Apple gives no numbers for how long an overlay bar stays (0.7 s
here), how it fades (0.25 s) or how slim it is: those are ours.

### Carbon's services work within the program
There is one program to a session here, so what macOS passes between programs
reaches the caller's own process and no other:
- Apple events (`aedesc.c`) are real records and lists. One sent to the
  program itself runs the C handler it installed; to any other process it is
  `procNotFound`. NSAppleEventManager keeps its own handlers.
- Carbon events (`events.c`) are made, queued and handled, but typing and
  clicking go to NSApplication. The exception is a registered hot key: it
  fires, and is used up, when typed in one of the program's own windows.
- Accessibility (`ax.c`, `AppKitAXBridge.m`) answers for the program's own
  windows and views, and says `kAXErrorCannotComplete` for others.
- Shared file lists are property lists under the user's Library. Nothing
  starts the login items at login.
- Aliases, print settings and page formats are kept as data of our own form.
  What a Mac wrote is refused, not misread.

### QuickLook generators run inside the program
macOS runs `.qlgenerator` plug-ins in a process of its own, so one that
crashes costs only its thumbnail. Here they are loaded into the program that
asks (`frameworks/QuickLook`): there is no QuickLook service to keep running,
and a program's own generators are the ones that matter to it. The price is
that a generator that crashes takes the program down with it.

Generators come from the application's `Contents/Library/QuickLook`, then
`~/Library/QuickLook` and `/Library/QuickLook`. The one whose claimed type is
nearest to the file's makes the thumbnail or preview; pictures, and in the
preview panel text and web pages, need none.

The types an application declares in its Info.plist, and those of the plug-ins
inside it, are known while it runs. macOS knows those of every installed
application; there is no such register here.
