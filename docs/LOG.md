# Work log

## 2026-11-24: scaffold

- Mach-O loader (`src/loader`): fat slices, segment mapping, classic
  rebase/bind opcodes, chained fixups, export tries, thread-local variables,
  initialisers, unimplemented-import stubs, `--check` import report.
- Darwin thread layer: per-thread `%gs` block, pthread objects layered on the
  host's, ulock on futex.
- First libSystem slice (stdio, strings, memory, locale, dyld API).
- A Mach-O test built with clang + ld64.lld (no Apple SDK) runs: chained
  fixups, a constructor and a thread-local variable.

## 2026-11-24: libSystem core (PR: libsystem-core)

- Files (`fs.c`): Darwin `stat`/`statfs`/`dirent` layouts, open/fcntl/at-flag
  translation, xattrs, `sendfile`.
- Processes (`proc.c`): ids, passwd/group, rlimits, wait-status translation,
  `fork`, `exec*` (Mach-O targets re-enter the loader, ELF and scripts run
  natively), a complete `posix_spawn` with file actions and attributes.
- Signals (`signal.c`): number mapping, 32-bit signal sets, and handlers that
  receive a Darwin `siginfo`/`ucontext`/`mcontext64` and can edit registers.
- Terminals (`tty.c`): Darwin `termios`, tty/pty ioctl request codes, ptys.
- VM/time/sysctl (`sys.c`): mmap/madvise flags, Mach time, `mach_vm_region`,
  clock ids, `sysctl`/`sysctlbyname`, `sysconf`, `uname`.
- Loader: Darwin-style contiguous `argv/envp/apple` vector (the Go runtime
  walks past `envp` to find `executable_path=`); `--argv0`.
- The Go runtime inside the unmodified `appcli` helper now starts: scheduler,
  threads, signals and memory all come up, and it runs until the first
  unimplemented import. 87 of its 291 imports remain (sockets, kqueue,
  libproc, CoreFoundation, Security, resolver).
- Tests: `files`, `threads` (TSD destructors, static-initialised mutex/cond,
  TLV per thread, `SA_SIGINFO` delivery).

## 2026-11-24: sockets, kqueue, Go binaries (PR: net-kqueue)

- `net.c`: BSD `sockaddr` (length byte, `AF_INET6` = 30), socket-option and
  `MSG_*` numbering, `msghdr`/control-message repacking (fd passing),
  `getaddrinfo`/`getnameinfo` with Darwin's `addrinfo` layout and EAI codes,
  `poll`, `select`.
- `kqueue.c`: kqueue emulated on epoll. Read/write filters (level, `EV_CLEAR`,
  `EV_ONESHOT`, `EV_DISPATCH`, `EV_EOF`), `EVFILT_USER` on an eventfd,
  `EVFILT_TIMER` on timerfds, `EVFILT_PROC` exit on pidfds, `EVFILT_VNODE` on
  inotify, `kevent64`.
- Loader: `LC_UNIXTHREAD` entry. Go's own linker emits it for pure-Go macOS
  executables and expects the kernel's start-of-process stack, so the loader
  builds that stack and jumps instead of calling.
- `sysctl`: name-to-MIB lookups (`sysctlnametomib` and the `{0,3}` request).
- Tests: three Go programs cross-compiled to darwin/amd64 (`hello`: scheduler,
  GC, signal-based preemption; `netio`: TCP/UDP/unix sockets, deadlines,
  `net/http`; `procs`: `os/exec` of Linux and Mach-O children, signals,
  files) plus C tests for kqueue filters and ptys. 8/8 pass.

Dead end worth recording: the first attempt treated `LC_UNIXTHREAD` as
"static binary, unsupported". Go binaries are dynamically linked against
libSystem but still use that load command.

## 2026-11-24: DMG extractor (PR: dmgx)

- `tools/dmgx`: our own disk-image reader in standard-library Python: UDIF
  (zlib, bzip2, LZMA, LZFSE/LZVN, ADC, raw, zero chunks), GPT and Apple
  partition maps, HFS+/HFSX with extents overflow, hard links, symlinks and
  decmpfs transparent compression. `info`, `list`, `extract`, `find-apps`.
- Checked against an independent extraction of a real 72 MB HFS+/LZMA image:
  125 of 125 files byte-identical. Unit tests use synthetic images only.
- Not supported yet: APFS volumes (clear error), encrypted or segmented
  images. See `docs/DMG-FORMAT.md`.
- Written by a delegated Codex agent to a spec, then reviewed and verified.

## 2026-11-24: raw Darwin syscalls, malloc zones, peer credentials (PR: app-helper)

Driven by running the real target: the `appcli` helper bundled in App.dmg (an
unmodified universal Mach-O Go binary with cgo and an embedded SQLite).

- `appcli version` works. `appcli server run` reaches "the Mac app server ready"; the CLI
  talks to the server over its unix socket; a persistent server starts,
  reports status and stops.
- **Raw syscalls** (`src/loader/rawsys.c`): the helper opens its pty with
  `syscall` instructions carrying Darwin numbers (`0x2000036` = ioctl), which
  Linux answers with ENOSYS. Fixed with Linux Syscall User Dispatch: Mach-O
  images are kept below `0x400000000000`, host code above, and a syscall
  instruction below the line raises SIGSYS, which is decoded and served by
  the same implementations libSystem calls use (carry flag + Darwin errno
  on failure). Armed per thread and re-armed after fork. Genuine SIGSYS
  signals still reach the program's own handler.
- **malloc zones** are real `malloc_zone_t` tables: SQLite calls
  `zone->size()` directly instead of `malloc_size()`.
- **`LOCAL_PEERCRED` / `LOCAL_PEERPID`** on unix sockets (the server
  authorises clients by peer uid), mapped to `SO_PEERCRED`.
- Fixed a race: `pthread_join`/`pthread_kill` on a thread that had not started
  yet read an unset host handle.
- New test `rawsyscall` (results in rax/rdx, carry flag, errors, per-thread
  arming). 9/9 pass.

Dead ends: first read the pty failure as a missing `TIOCPTYGNAME` ioctl
(the libSystem path was fine; the binary never called it), then as a missing
working directory. `strace` showing `syscall_0x2000036` settled it.

## 2026-11-24: CoreFoundation, Security, libproc, resolver (PR: frameworks)

- `src/frameworks/corefoundation`: reference-counted object model with
  strings (UTF-8 inside, UTF-16 lengths outside), data, arrays, dictionaries,
  sets, numbers, booleans, dates, errors, locales, UUIDs and basic URLs.
- `src/frameworks/security`: certificate, policy and trust objects. Trust
  evaluation is **not implemented** and says so: `SecTrustEvaluateWithError`
  returns false with `errSecNotTrusted` unless `BITTEN_INSECURE_TRUST=1`.
  Keychain queries report "item not found".
- `src/libsystem/libproc.c`: `proc_listpids`, `proc_pidinfo` (BSD info, task
  info, cwd, descriptors), `proc_pidpath`, `proc_pidfdinfo`,
  `proc_regionfilename`, and the `KERN_PROC` / `KERN_PROCARGS2` sysctls, all
  read from `/proc`, with Darwin structure sizes asserted at compile time.
- `src/libsystem/resolv.c`: `res_9_*` over glibc's resolver, keeping the host
  state behind the caller's Darwin-sized buffer.
- `src/frameworks/objc`: placeholder. `objc_msgSend` reports that there is no
  Objective-C runtime; selectors are interned strings.
- With these, every one of the 291 imports of the Mac app helper is implemented,
  and the end-to-end flow works: `appcli server start`, `appcli new`, a shell in a
  The Mac app terminal, `appcli send`, `appcli capture` printing the shell's output.
- Tests `cf` and `libproc`. Suite: 11/11 in a clean Debian container
  (`docker build --target test .`), which also caught two portability bugs
  (a missing `<linux/sockios.h>` and the versioned path of `ld64.lld`).
- This batch was written by a delegated Codex agent to a written spec and
  reviewed, built and run against the real target before merging.

## 2026-11-24: container, the Mac app example, documentation (PR: docker)

- `Dockerfile`: multi-stage. Build stage compiles `mrun`; an optional `test`
  stage runs the whole suite; the runtime image is Debian slim with `mrun`,
  `dmgx`, the entrypoint, zsh, the directories macOS programs expect and a
  macOS-style `/usr/bin/login`. Runs as an unprivileged user with Docker's
  default seccomp profile.
- `docker/bitten` entrypoint: finds the mounted `.dmg`, unpacks it, picks the
  app, and offers `info`, `run`, `exec`, `shell`, `check`. Generic: nothing
  in it knows about the Mac app.
- `compose.yaml` (any image) and `examples/mac-terminal/compose.yaml`.
- `examples/mac-terminal/terminal.py`: a browser and `--tty` view of a Mac app terminal,
  driven only through the real CLI (`appcli capture`, `appcli send`). Found on the
  way: The Mac app starts shells with `login -fpl user ...` (macOS option letters),
  hence the login shim.
- Verified from a clean state with the real disk image:
  `docker run ... bitten info` (2 s including unpacking), `exec appcli version`,
  and `docker compose -f examples/mac-terminal/compose.yaml up` serving a zsh login
  shell inside a Mac app terminal on `http://localhost:7680`.
- Docs: README rewritten with a support matrix; `ARCHITECTURE.md`,
  `TARGET-APP.md` (import coverage: helper 291/291, GUI 311/5,688) and
  `DECISIONS.md`.
- CI: a GitHub Actions workflow is written but not active. It sits in
  `ci/github-actions.yml` because the token used here lacks the `workflow`
  scope; copying it to `.github/workflows/ci.yml` enables it. Until then the
  suite is run locally with `docker build --target test .` before each merge.

Where it stops: the Mac app window itself (`Contents/MacOS/App`) cannot start.
It needs an Objective-C runtime, a Swift runtime and standard library,
Foundation, AppKit, SwiftUI and Metal. `TARGET-APP.md` sizes each.

## 2026-11-24: provenance note (PR: provenance-note)

The delegated agent's final report for the frameworks batch arrived after the
merge and matched the merged files (209 exports: CoreFoundation 149,
Security 33, resolver 10, libproc 9, Objective-C 8). It disclosed reading
Apple's open-source libproc wrapper for return-value conventions, so the
README's licensing section now lists the open-source references that were
consulted instead of claiming documentation alone.

## 2026-11-24: Objective-C runtime and Blocks (PR: objc-runtime)

Direction from the owner: keep building every missing library in-house, with
The Mac app as the yardstick, for developers who want Mac containers in Docker.
`docs/ROADMAP.md` lays out the layers.

- `src/frameworks/objc/runtime.c`: selectors, lazy class realisation from
  compiler metadata (big and relative method lists, non-fragile ivar
  sliding), categories, protocols, `+load` and `+initialize`, method caches,
  dynamic resolution, forwarding targets, class pairs created at run time,
  and about 90 functions of the public runtime API.
- `msgsend.S`: `objc_msgSend`, `_stret`, `_fpret`, `_fp2ret`, `Super`,
  `Super2` and their struct-return forms, `method_invoke`.
- `arc.c`: side-table reference counts, weak references, associated objects,
  autorelease pools, property helpers, `@synchronized`, the ARC entry
  points, and `NSObject`.
- `blocks.c`: the Blocks runtime.
- Loader: `dx_image_section`, and hooks that give the runtime each image
  after fixups and run `+load` before initialisers.
- Tests: `tests/objc/runtime.m` (one program exercising all of the above
  under ARC) and `tests/objc/threads.m` (8 threads hammering dispatch,
  retain/release and weak loads while caches grow). Suite: 13/13.
- The Mac app window imports still unimplemented: 5,377 -> 5,352.

Found while testing: without the autoreleased-return handshake an object
returned from a weak property getter stays in the enclosing pool, which
changes when `dealloc` runs compared with macOS. The handshake is now
implemented by recognising the caller's instructions, as the real runtime
does on x86-64.

Not done: Objective-C exceptions (`objc_exception_throw` aborts with the
class name), `NSInvocation`-based forwarding, tagged pointers.

## 2026-11-24: toll-free bridging and the first of Foundation (PR: cf-bridging)

- CoreFoundation objects now start with an isa pointer. `bridge.c` creates
  the public classes (`NSString`, `NSArray`, `NSDictionary`, `NSNumber`,
  `NSData`, ...) and the CF-backed concrete classes inside `mrun`, with
  retain/release/hash/isEqual wired to CF. Constant strings emitted by the
  compiler are recognised and mapped to CF strings; CF functions accept
  foreign Objective-C objects; the shared empty collections `__NSArray0__`
  and `__NSDictionary0__` exist.
- `sdk/include`: bitten's own headers (C subset, `objc/runtime.h`,
  `CoreFoundation/CoreFoundation.h`, `Foundation/Foundation.h`).
- `frameworks/Foundation`: written in Objective-C under ARC and built as a
  Mach-O framework that `mrun` loads from its framework root. First slice:
  `NSString`/`NSMutableString` (creation, formatting with `%@`, UTF-16
  semantics, searching, splitting, case, numeric values, paths), `NSNumber`,
  `NSArray`/`NSMutableArray`, `NSDictionary`/`NSMutableDictionary` (literals,
  subscripts, fast enumeration, blocks, sorting, descriptions), `NSNull`,
  `NSLog`, `NSAutoreleasePool`, `NSStringFromClass` and friends.
- `tests/foundation/basics.m` compiles against the SDK headers and passes.
  Suite: 14/14. The Mac app window imports unimplemented: 5,352 -> 5,340.
- Docker: the build stage now needs clang and lld; the image carries the
  framework root at `/usr/local/lib/bitten/root`.

Bugs found on the way: a scripted edit that made CF string functions accept
constant strings skipped a one-line function (`CFStringGetLength`), so
non-ASCII literals reported length 0; caught by the test. Also noted for
later: CFDictionary is a linear list, which is correct but slow for large
tables.

## 2026-11-24: CommonCrypto, zlib, libcompression, iconv (PR: crypto-zlib)

Written by a delegated Codex agent from the public specifications (FIPS
180-4, 197, 198-1; RFC 1321, 1950-1952, 2898; SP 800-38A/D), reviewed and
re-run here. No host libz or libcrypto is linked.

- CommonCrypto: MD5, SHA-1/224/256/384/512 (one-shot and streaming with
  Apple's context sizes), HMAC, AES-128/192/256 in ECB/CBC/CTR/GCM with
  PKCS7, PBKDF2, `CCRandomGenerateBytes`, `SecRandomCopyBytes`.
- zlib: our own inflate (stored, fixed, dynamic Huffman; zlib, gzip and raw
  wrappers; streaming) and deflate (stored and fixed-Huffman blocks with
  LZ77), checksums, `compress`/`uncompress`, the `gz*` file API.
- libcompression: raw DEFLATE, LZ4 and LZ4_RAW through the buffer API,
  streaming for DEFLATE.
- iconv forwarded to the C library with macOS encoding names mapped.
- Tests `crypto`, `zlib`, `iconv` use published vectors. The delegate also
  checked 12 emitted streams and 120 random cases against reference zlib and
  LZ4 outside the suite. Suite: 17/17.

Limits: deflate never emits dynamic-Huffman blocks, so output is larger than
real zlib's (it is valid and interoperable). AES uses table lookups and is
not constant-time. DES/3DES/RC4/Blowfish, MD2/MD4, LZFSE and LZMA in
libcompression are not implemented and say so through their documented
failure values.

## 2026-11-24: libdispatch (PR: libdispatch)

Grand Central Dispatch, written by a delegated Codex agent from the public
API documentation and the Blocks ABI, reviewed and stress-run here.

- Queues: serial, concurrent, global and main; `dispatch_async/sync`,
  barriers, `dispatch_apply`, `dispatch_after`, `dispatch_once`, target
  queues, suspend/resume, queue-specific data, `dispatch_block_*`,
  `dispatch_main`. A worker pool that grows on demand; workers are created
  through the Darwin pthread layer so app code running on them has its
  `%gs` thread block.
- Groups, semaphores, sources (timer, read, write, signal, process exit,
  data add/or, best-effort vnode) driven by one epoll manager thread,
  `dispatch_data`, `dispatch_read`/`dispatch_write`.
- Dispatch objects are Objective-C objects through `dx_os_object_class`, so
  ARC code can hold them in strong variables and ivars.
- Hooks for the future run loop: an eventfd that is readable while the main
  queue has work, and a drain function.
- Tests: `tests/c/dispatch.c`, `tests/c/dispatch_sources.c` (30 consecutive
  passes by the author, 15 more here) and `tests/objc/dispatch_arc.m`
  (queues in ARC ivars, 1,064 captured objects released exactly once).
  Suite: 20/20. The Mac app window imports unimplemented: 5,327.

Limits: `dispatch_io_*` is absent; QoS is recorded but does not change
scheduling; timer leeway is ignored; a signal source observes a signal only
until the program installs its own handler for it afterwards.

## 2026-11-24: path redirection regression (PR: fix-path-redirect)

Giving `mrun` a default framework root (for Foundation) switched on the
path redirection that had only ever run with `BITTEN_ROOT` set. It
redirected any not-yet-existing path under `/Users`, `/Library`, `/private`
and others into the framework root, so the Mac app server could not create its
socket in the container. The unit suite did not see it; the container smoke
test did, after the merge.

- Redirection now applies only to `/System/Library/` and `/usr/lib/swift/`,
  and only when the file exists in the framework root.
- `tests/c/paths.c` pins both halves: framework files resolve, new files and
  sockets are created where asked.
- `tests/e2e/target-app.sh` automates the container check with a real App.dmg
  (`info`, `appcli version`, a command typed into a Mac app terminal). It is run
  before merging anything that touches the loader, paths or the image.
  Suite: 21/21, e2e ok.

## 2026-11-24: Foundation, second slice; CFDictionary hash index (PR: foundation-2)

From here on all work is done in one thread, at the owner's request (no
delegated agents).

- CoreFoundation: dictionaries and sets keep their compact entry array and
  gain an open-addressing index once they pass eight entries. 20,000
  inserts, lookups, removals and reinserts with string keys now take
  milliseconds (`tests/c/cfdict.c`).
- Foundation, written in Objective-C:
  `NSData`/`NSMutableData` (files, Base64), `NSDate`, `NSError` and the
  Cocoa/POSIX error constants, `NSSet`/`NSMutableSet`, `NSEnumerator`,
  `NSValue`, `NSCharacterSet`/`NSMutableCharacterSet` with string trimming
  and splitting, `NSException` (raising terminates with the macOS message),
  `NSProcessInfo`, `NSUUID`, `NSFileManager` (existence, listing, recursive
  create/copy/move/remove, attributes, symlinks), string file I/O and path
  standardisation, `NSURL` (parsing, file URLs, path edits),
  `NSJSONSerialization` (reader and writer), `NSNotificationCenter`,
  `NSLock`/`NSRecursiveLock`/`NSCondition`, `NSThread`,
  `NSHomeDirectory`/`NSTemporaryDirectory`/`NSUserName`.
- SDK headers gained `sys/stat.h`, `dirent.h`, `fcntl.h`, `pthread.h`,
  `pwd.h` with Darwin layouts.
- `tests/foundation/more.m`: about 90 assertions across all of the above.
  Suite: 23/23; container end-to-end check passes. The Mac app window imports
  unimplemented: 5,327 -> 5,307.

Bug found by the test: URL components were held in a struct of unretained
pointers. With the autoreleased-return handshake working as on macOS, the
substrings were released immediately instead of lingering in a pool, and the
getters returned garbage. They are held strongly now.

Approximations to know about: character-set membership outside Latin-1 is
by block, not by the Unicode character database; case mapping covers ASCII
and Latin-1; `NSDate` descriptions are always UTC.

## 2026-11-24: pause point (PR: resume-notes)

Ran the Mac app window binary under `mrun` after PR #13. It now loads, registers
its Objective-C metadata, runs `+load` and its initialisers, and stops at
its first Swift runtime call, `swift_getSingletonMetadata`. Classified its
5,307 missing imports by library and kind; 1,723 are Swift runtime and
standard-library symbols, of which 149 are C-ABI runtime functions.
`docs/NEXT.md` records the state, the checks to run, and the order of work
for the Swift layer and for the smaller independent items.

## 2026-11-25: Swift runtime groundwork (PR: swift-base)

- Tests can now be real Swift compiler output. The open-source Swift
  toolchain for Linux (swift.org, 6.3.1 here) compiles for
  `x86_64-apple-macos11` with `-parse-stdlib`: no standard library and no
  Apple files are involved, and the objects import only Swift runtime entry
  points. `tests/swift/NAME.swift` + a C driver `tests/swift/NAME.c` build when
  `swiftc` is on `PATH` (or in `/opt/swift/usr/bin`). This settles the open
  question in `NEXT.md` without Apple's toolchain package.
- `src/frameworks/swift/`: `swift_abi.h` (compiler-fixed layouts: metadata,
  value witnesses, context descriptors, generic patterns, conformances),
  `swift_internal.h` (the contract between the runtime's files), `images.c`
  (records every image's `__swift5_*` sections through a new loader hook,
  `dx_swift_image_added`).
- `tests/swift/layout`: struct metadata, its descriptor, field offsets and
  value witness table read through those layouts.
- Measured here: the Mac app window has 5,360 unimplemented imports with this
  build (`NEXT.md` recorded 5,307 on the previous machine; the difference is
  being looked into, the deltas below are against 5,360).

## 2026-11-25: Swift heap objects (PR: swift-heap)

- `src/frameworks/swift/heap.c`: `swift_allocObject`, strong retain/release
  (`_n`, nonatomic), `swift_tryRetain`, unowned counts, native weak
  references, deallocation (class instances, partial and uninitialised
  objects), stack and static objects, uniqueness checks, boxes
  (`swift_allocBox`, `swift_projectBox`, `swift_makeBoxUnique`, the shared
  empty box), `swift_once`, `swift_beginAccess`/`endAccess`, and the value
  witness tables of `Builtin.NativeObject`/`UnknownObject`/`BridgeObject`
  and of closures (`$sBoWV`, `$sBOWV`, `$sBbWV`, `$syycWV`).
- Facts taken from compiler output rather than assumed: a static object is
  emitted with a zero refcount word and an 8-byte once-token right before
  it, and `swift_initStaticObject` must fill the header in (we make it
  immortal); `swift_once` predicates are tested inline against ~0; a
  heap object's destroyer (`metadata[-2]`) and a class's ivar destroyer
  take the object in r13 (Swift `self`), so the runtime calls them through
  a small assembly thunk (`callconv.S`); pointer extra inhabitants are the
  even values below 4 GiB; the x86-64 spare-bit mask is
  0xFF00000000000007.
- The refcount word is ours (strong count, unowned count, deiniting, a
  has-weak bit). Native weak references are bitwise-takable, so they point
  at a shared per-object record instead of being registered by address.
  Exclusivity checks are accepted without tracking (documented in heap.c).
- `src/frameworks/swift/objc.c`: the root class `_TtCs12_SwiftObject`,
  whose `-retain`/`-release`/`-autorelease`/`-retainCount`/`-dealloc` use
  Swift counting (`objc_retain` on a Swift object reaches it by message),
  `swift_unknownObject*` and `swift_bridgeObject*` retain/release.
  `arc.c` exposes `dx_objc_object_destroyed` so a Swift object's `__weak`
  variables and associated objects are cleared when it is freed.
- `tests/swift/heap`: deinit order, counts, unowned, closures and their
  contexts, static objects, lazy globals, stack-promoted objects, boxes and
  value witnesses; passes at `-O` and `-Onone`. Suite: 22/22 (no Go
  toolchain on this machine); `tests/e2e/target-app.sh` not run (no Docker here).
- The Mac app window imports unimplemented: 5,484 -> 5,434 (5,484 is what
  `fdecc90` gives on this machine, not the 5,360 recorded in the previous
  entry).

## 2026-11-25: Swift weak and unowned references to any object (PR: swift-weak)

- `swift_unknownObjectWeak*` and `swift_unknownObjectUnowned*` (references
  through `AnyObject` and class-bound protocols), in
  `src/frameworks/swift/objc.c`. Unlike native weak references, these are
  not bitwise-takable, so they use the Objective-C `__weak` table for both
  kinds of object; an unowned reference to a Swift object holds its unowned
  count instead.
- `arc.c`: a class with its own reference counting now decides whether a
  weak reference may be formed or loaded, through `-allowsWeakReference` and
  `-retainWeakReference` as on macOS. Swift's root class answers from the
  Swift counts, so `objc_loadWeak*` returns nil once a Swift object's deinit
  has started. The weak functions are reachable from C through `dx_objc.h`.
- Tests can be compiled as the module `Swift` (first line
  `// module: Swift`): the compiler finds `Optional`, needed for `weak`, in
  the standard library by name, so `tests/swift/weak.swift` declares it.
  The test covers native weak references becoming nil, copies of structs
  holding weak references, `AnyObject` weak and unowned references to Swift
  and Objective-C objects. Passes at `-O` and `-Onone`; suite 23/23.
- The Mac app window imports unimplemented: 5,434 -> 5,423.

## 2026-11-25: Swift objects in Objective-C; class metadata and casts (PR: swift-objc)

- `src/frameworks/swift/objc.c`: `swift_getObjCClassMetadata` (a Swift
  class is its own metadata; a plain Objective-C class gets a cached
  ObjCClassWrapper), `swift_getObjCClassFromMetadata` (+`Conditional`),
  `swift_getObjCClassFromObject`, `swift_getInitializedObjCClass`,
  `swift_dynamicCastObjCClass{,Unconditional}`,
  `swift_dynamicCastObjCClassMetatype{,Unconditional}`, the foreign-class
  (CoreFoundation) casts, and `swift_isaMask`.
- `tests/swift/objc`: a swiftc-compiled class seen from Objective-C: its
  class is registered under its mangled name with SwiftObject as superclass,
  answers the NSObject-protocol basics, and `-retain`/`objc_retain`,
  autorelease pools and `__weak` variables all use Swift counts;
  `+alloc` from Objective-C makes a Swift-counted object whose last release
  runs the Swift deinit; unknown-object and bridge-object counting (spare
  bits stripped, tagged and immortal values untouched); casts and wrapper
  metadata. Passes at `-O` and `-Onone`; suite 24/24.
- The Mac app window imports unimplemented: 5,423 -> 5,418.

## 2026-11-25: Swift mangled type names and protocol conformances (PR: swift-demangle)

- `src/frameworks/swift/demangle.c`: the type grammar of the Swift
  mangling, parsed postfix onto a stack the way the grammar is defined,
  with symbolic references (direct/indirect context descriptors, accessor
  functions, Objective-C protocols), word and node back references,
  standard-library substitutions (`Si`, `Sg`, `Sa`, `SD`, `Sc*`...), bound
  generics with per-level argument lists, tuples, functions (conventions,
  `async`/`throws`/`@Sendable`/global actors, `inout` and other parameter
  flags), metatypes, existentials, generic parameters and associated type
  paths, builtins, opaque result types, extensions and private names.
  Resolution to metadata runs against a generic environment (a context
  descriptor's signature plus key arguments, or a GenericEnvironment), and
  checks the requirements of generic types before instantiating them.
  Types named rather than referenced are found by qualified name in an
  index of every image's `__swift5_types`/`__swift5_protos`. Standard
  library, builtin and structural metadata are reached through their
  exported symbols, so `Optional`, `Int` and friends resolve as soon as a
  standard library exports `$sSqMn`, `$sSiN`...; until then the lookup
  returns NULL and `BITTEN_DEBUG=1` says what was asked and why it failed.
  Entry points: `swift_getTypeByMangledNameInContext{,2}`,
  `...InMetadataState{,2}`, `...InEnvironment{,InMetadataState}{,2}`,
  `swift_getOpaqueTypeMetadata{,2}`, `swift_getOpaqueTypeConformance{,2}`,
  `swift_getTypeName` and `swift_demangle` (types only). The printer matches
  `swift-demangle` exactly on all 1,099 type symbols of the Mac app window and
  on 8,255 of the 8,482 in the Swift toolchain's own libraries (the rest are
  local types and other forms runtime names never use).
- `src/frameworks/swift/protocols.c`: `__swift5_proto` of every image,
  current and future, indexed by type descriptor (by name for non-unique
  imported descriptors, by name or class for Objective-C classes);
  `swift_conformsToProtocol{,2,Common}` walk superclasses, check conditional
  requirements and cache per (type, protocol), negative answers until the
  next image with conformances. `swift_getWitnessTable` instantiates
  generic and resilient witness tables (defaults, resilient witnesses,
  conditional conformances in the private area, instantiator);
  `swift_getAssociatedTypeWitness` and
  `swift_getAssociatedConformanceWitness` resolve the tagged mangled names
  and accessor references in witness tables.
- Loader fix: `dx_image_section` only looked in `__DATA*` segments, so
  every `__swift5_*` section (they are in `__TEXT`) was invisible to the
  Swift runtime.
- `tests/swift/demangle`: printer cases, symbolic references from field
  descriptors and built in place, lookups by name, conformances including
  inherited ones, an associated type and an associated conformance
  requested by compiled generic code, an opaque result type. Generic types
  wait for `metadata.c`. Passes at `-O` and `-Onone`; suite 25/25. No
  Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window imports unimplemented: 5,418 -> 5,406.

## 2026-11-25: Swift metadata, part 1: builtins, structs, singletons, generics (PR: swift-metadata)

- `src/frameworks/swift/metadata.c`: value witness tables and metadata of
  the plain builtin types (`$sBi{1,7,8,16,32,63,64,128,256,512}_`, `Bw`,
  `Bp`, `$sBf{16,32,64,80,128}_`, `WV` and `N`) and of the empty tuple
  (`$sytWV`, `$sytN`). The `N` symbols name the full metadata
  `{witnesses, kind}`, as compiled code expects (it adds one word); the
  demangler now does the same. Extra inhabitants measured against swiftc:
  `Int1` has 254 (values 2...255), `RawPointer` only null; metatypes and
  function pointers have 2^31-1 (values below 4 GiB, metatypes with the low
  bit clear).
- Metadata states: entries for every metadata the runtime builds, one
  recursive lock, completion functions retried after their dependencies are
  completed; `swift_checkMetadataState`. `swift_getSingletonMetadata`
  publishes the type's cache (which compiled accessors read directly) once
  complete. `swift_initStructMetadata`: field layout, size/stride/alignment,
  POD, bitwise-takable and inline flags, extra inhabitants of the richest
  field; the compiler's constant VWT pattern is copied unless the flags say
  it is writable.
- `generic.c`: `swift_getGenericMetadata` with an instantiation cache keyed
  by descriptor and key arguments (entries inserted before completion so
  recursive requests see them), `swift_allocateGenericValueMetadata` (extra
  data pattern, VWT pattern, generic arguments).
- `tuple.c`: `swift_getTupleTypeMetadata{,2,3}` (uniqued by elements and
  labels, with runtime value witnesses that run each element's),
  `swift_getTupleTypeLayout{,2,3}`, `swift_getMetatypeMetadata`. Helpers
  for the demangler and casts: `sw_get_tuple_metadata`,
  `sw_get_metatype_metadata`, `sw_get_generic_metadata`,
  `sw_generic_key_argument_count`, `sw_descriptor_name`,
  `sw_descriptor_qualified_name`.
- `enum.c` (start): `swift_{get,store}EnumTagSinglePayloadGeneric`, the
  single-payload tag encoding compiled witnesses call.
- `swift_abi.h`: tuple element offsets are 32-bit (compiled code loads an
  i32; the field was a `size_t`).
- Tests: `tests/swift/NAME.lib.swift` is built as a separate resilient
  module the test imports (that is what makes swiftc emit singleton
  initialisation), `NAME.flags` adds swiftc flags. `tests/swift/metadata`:
  generic structs at several types and nested, tuples, metatypes, a C-defined
  non-POD type with counted copies/destroys and its extra inhabitants seen
  through compiled and runtime witnesses, generic code calling the runtime.
  `tests/swift/singleton`: structs holding resilient fields, nested and
  generic. Suite 27/27 at `-O` and at `-Onone`. No Docker here:
  `tests/e2e/target-app.sh` not run.
- The Mac app window imports unimplemented: 5,453 -> 5,382. `mrun` on it now gets
  through `swift_getSingletonMetadata` for `TargetMacOSApp` and stops at
  `$s7SwiftUI28NSApplicationDelegateAdaptorVMa`, a SwiftUI metadata accessor.

## 2026-11-25: Swift metadata, part 2: enums (PR: swift-enums)

- `src/frameworks/swift/enum.c`: `swift_initEnumMetadataSingleCase`,
  `swift_initEnumMetadataSinglePayload` (extra inhabitants first, then 1, 2
  or 4 tag bytes after the payload with the case index spread over the
  payload's first four bytes), `swift_initEnumMetadataMultiPayload` (payload
  area as large as the largest payload, stored in the metadata at the
  descriptor's payload-size offset; tag bytes after it; no spare bits),
  `swift_getEnumCaseMultiPayload`, `swift_storeEnumTagMultiPayload`.
- Multi-payload enums' `getEnumTagSinglePayload`/`storeEnumTagSinglePayload`
  witnesses are the runtime's: the compiler's own witnesses for generic
  multi-payload enums call back through the VWT, so the runtime must
  install them. Their extra inhabitants are the unused tag values counted
  down from all ones (inhabitant i is tag ~i), as swiftc does for fixed
  multi-payload layouts.
- `demangle.c`: names are looked up in loaded images before the registry
  (as dyld would), so a Mach-O image that defines standard-library types
  itself (a test compiled as the module Swift) resolves `Sq` and friends.
- `tests/swift/enums`: Optional, single-payload with and without enough
  extra inhabitants, multi-payload with 8- and 1-byte payloads, 300 empty
  cases over two tags, nested Optionals and Optional of a multi-payload
  enum. Each generic construction (runtime layout) is compared byte for
  byte with the compiler's fixed layout of the same type. Suite 28/28 at
  `-O` and `-Onone`. No Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window imports unimplemented: 5,382 -> 5,378. `mrun` still stops at
  `$s7SwiftUI28NSApplicationDelegateAdaptorVMa`.

## 2026-11-25: Swift dynamic casts and errors (PR: swift-casts)

- `src/frameworks/swift/casts.c`: `swift_dynamicCast` opens the source
  (opaque, class, error and metatype existentials; Optionals) and casts by
  target kind: same type, Optional (payload cast, nil kept), existentials
  (conformance to every protocol, class and superclass constraints, then
  the container: inline buffer or `swift_allocBox` box, class reference,
  error box, metatype, with the witness tables in the existential's order),
  classes (by the object's real class), metatypes. Take/destroy flags are
  honoured by destroying the source; unconditional failures print the
  macOS message ("Could not cast value of type 'A' (0x...) to 'B' (0x...)")
  and abort. Also `swift_dynamicCastClass{,Unconditional}`,
  `swift_dynamicCastMetatype{,Unconditional}`,
  `swift_dynamicCastObjCProtocol{Conditional,Unconditional}` and
  `swift_dynamicCastTypeToObjCProtocol{Conditional,Unconditional}`.
- `src/frameworks/swift/errors.c`: error boxes (heap objects of kind
  ErrorObject holding type, Error conformance and value):
  `swift_allocError`, `swift_deallocError`, `swift_getErrorValue` (also for
  Objective-C objects thrown as errors), `swift_errorRetain/Release`,
  `swift_willThrow` (an assembly entry that keeps r12/r13 and logs the error
  at `BITTEN_DEBUG=2`), `swift_willThrowTypedImpl`, `swift_errorInMain` and
  `swift_unexpectedError` (the macOS messages, with the enum case name read
  from the field descriptor, then abort).
- `tests/swift/casts`, compiled as the module `Swift` so it can declare
  `Error`: class, metatype and Objective-C protocol casts, values into and
  out of `any P` (inline and boxed, then called through by compiled code),
  class-bound existentials with inherited conformances, `any P.Type`, an
  error boxed by a cast and one thrown and caught by compiled code.
  Existential metadata is built by hand until `metadata.c` makes it.
  The `sw_get_*_metadata` helpers are now linked directly. Passes at `-O` and `-Onone`; suite 29/29. No Docker here:
  `tests/e2e/target-app.sh` not run.
- The Mac app window imports unimplemented: 5,378 -> 5,366.

## 2026-11-25: Swift generic type names, conformances and witness tables tested (PR: swift-generic-names)

- With `metadata.c` merged, `tests/swift/demangle` now covers generic
  types: `Pair<S, QQ>` named by symbolic references built in C and by name
  resolves to the same uniqued metadata compiled code gets; field types in
  the environment of a type's key arguments (`x`, `q_`, `T.A` through the
  witness table among the key arguments, a tuple, `Pair<T.B, T>`); generic
  requirements checked (`Box<QQ>` is refused); the conditional conformance
  `Pair: P where T: P` instantiates a generic witness table holding the
  `S: P` table in its private area, whose associated type (`T.A`) and
  associated conformance (`T.B: Q`) compiled generic code resolves. Box's
  metadata completion itself calls `swift_getTypeByMangledNameInContext`
  for its field types.
- `swift_getTypeName` prints nested generic types with each level's own
  arguments (`demangle.Outer<demangle.S>.Inner<demangle.QQ>`); unqualified
  names are the innermost type with its arguments.
- Suite 29/29 at `-O` and `-Onone`. The Mac app window imports unimplemented:
  5,366 (unchanged; tests and printing only). The Mac app still stops at
  `$s7SwiftUI28NSApplicationDelegateAdaptorVMa`.

## 2026-11-25: Swift metadata, part 3: functions, existentials, foreign types (PR: swift-structural)

- `tuple.c`: `swift_getFunctionTypeMetadata{,0,1,2,3}`,
  `...Differentiable`, `...GlobalActor` and
  `swift_getExtendedFunctionTypeMetadata`, uniqued by every field. Layout:
  kind, flags word, result, parameters, then 32-bit parameter flags
  (padded), differentiability kind, global actor, extended flags, thrown
  error type. Witnesses by convention: escaping Swift closures `$syycWV`
  (heap.c), non-escaping ones a POD pair, thin and C function pointers a
  POD word (extra inhabitants: values below 4 GiB), blocks the unknown-object
  table.
- `existential.c`: `swift_getExistentialTypeMetadata`,
  `swift_getExistentialMetatypeMetadata`, and the static `Any` and
  `AnyObject` metadata the compiler refers to by symbol (`$sypN`/`$sypWV`,
  `$syXlN`/`$syXlWV`). Opaque existentials (3-word buffer, type, witness
  tables; values boxed when not inline), class-bound ones (unknown-object
  reference, witness tables), `any Error` (one reference), existential
  metatypes (POD). Extra inhabitants measured against swiftc: the type word
  of an opaque existential and the reference of a class-bound one, value
  i << 1, 2^31-1 of them.
- `metadata.c`: `swift_getForeignTypeMetadata` (imported C types: the first
  candidate registered under a name wins; foreign completion run if any).
- `sw_utable.h`: the uniquing table shared by the structural metadata.
- `tests/swift/weak.c`: the abort-on-call stand-ins for the generic
  metadata entry points are gone (the runtime has them now).
- `tests/swift/structural`: function types (conventions, throws, parameter
  flags), Any/AnyObject/compositions/class-bound protocols and their
  metatypes, extra inhabitants through generic Optional against the
  compiler's fixed layouts, opaque existential witnesses, a closure passed
  through generic code. Suite 30/30 at `-O` and `-Onone`. No Docker here:
  `tests/e2e/target-app.sh` not run.
- The Mac app window imports unimplemented (total `^MISSING` lines, with
  Foundation built): 5,366 -> 5,361. The "before" figures in the two
  previous metadata entries were measured without `build/root` (Foundation)
  and are too high; with it, main measured 5,366 before this PR. `mrun`
  still stops at `$s7SwiftUI28NSApplicationDelegateAdaptorVMa`.
## 2026-11-25: the standard library begins (PR: swift-stdlib-proto)

- `libswiftCore.dylib` is now built from Swift source of our own
  (`stdlib/`), compiled as the module `Swift` with `-parse-stdlib` and
  library evolution, and linked as a Mach-O dylib into
  `build/root/usr/lib/swift/`. Declaring the same public API as Apple's
  standard library makes the compiler emit the same symbol names (`$sSiN`,
  `$sSiSQsWP`, `$sSqMn`...), so programs bind to it; Apple's protocols are
  resilient, so their requirements are reached through dispatch thunks and
  descriptors and need not be in the same order. `@frozen` types must keep
  Apple's layout and are declared accordingly. The C runtime stays in
  `mrun`; the loader falls back to the registry for anything the dylib does
  not export.
- First slice: precedence groups and operators, `Bool`, the ten fixed-width
  integer types (generated by `tools/gen-integers.py`), `Optional`,
  `Equatable`, `Comparable`, the literal protocols, `Never`, `Sendable`.
- The build also emits `build/swift/Swift.swiftmodule` (and an empty
  `SwiftOnoneSupport`), so tests can now be **ordinary Swift**:
  `tests/swiftlib/NAME.swift` + a C driver, compiled against our module.
  `tests/swiftlib/basics`: arithmetic, comparisons, Bool logic, nested
  Optionals, at -O and -Onone.
- The Mac app window (total `^MISSING`): 5,366 -> 5,304.

## 2026-11-25: integer protocol tower (PR: stdlib-numeric)

- `AdditiveArithmetic`, `Numeric`, `SignedNumeric`, `Strideable`,
  `BinaryInteger`, `FixedWidthInteger`, `SignedInteger`, `UnsignedInteger`,
  with all ten integer types conforming: checked/clamping/truncating generic
  conversions, overflow-reporting arithmetic, smart shifts, bit counts, byte
  swapping, strides. Requirements that need types we do not have yet
  (Hashable, String, floating point, `words`) come later.
- One declared difference from Apple: `FixedWidthInteger` requires
  `Stride: SignedInteger` but not also `Stride: FixedWidthInteger`. With
  both, this compiler's requirement machine does not terminate on our
  declarations; no program we have looked at binds to the descriptor the
  dropped half produces.
- `tests/swiftlib/numerics`: the tower used generically; at -Onone this goes
  through the runtime's witness tables and generic metadata.
- The Mac app window (total `^MISSING`): 5239.

## 2026-11-25: Swift metadata, part 4: classes (PR: swift-classes)

- `src/frameworks/swift/class.c`: `swift_allocateGenericClassMetadata`
  (metadata bounds from the descriptor, or computed and stored for classes
  with a resilient superclass; extra data pattern with the metaclass and
  both class_ro, immediate-members pattern, header, generic arguments),
  `swift_initClassMetadata2` (superclass from its mangled name, SwiftObject
  for root classes; ancestors' generic arguments, field offsets and vtables
  copied; own vtable and override table unless the vtable is static; field
  layout after the superclass's instance size), `swift_updateClassMetadata2`
  (layout only), and the pre-5.4 `swift_initClassMetadata` /
  `swift_updateClassMetadata`.
- Objective-C side: class_ro gets the instance start and size, generic
  instantiations a name (their Swift type name, unique per instantiation),
  an ivar list copied with offsets pointing into the field offset vector
  (field offset globals updated only when wrong: they are read-only when
  the compiler knew the offset), the metaclass's superclass, then the class
  is realised and registered by name.
- `swift_abi.h`: the generic class metadata pattern was wrong. After
  {destroy, ivar destroyer, class flags} come four 16-bit word offsets into
  the extra data (class_ro, metaclass object, metaclass class_ro,
  reserved), not relative pointers; added the vtable, method, override and
  stored-bounds layouts. `swift_getSingletonMetadata` now stops with a clear
  message for a class with a resilient superclass (metadata relocation is
  not implemented).
- `tests/swift/classes` (+ `classes.lib.swift`): generic classes three
  levels deep at two argument types, a non-generic subclass of a generic
  class (singleton initialisation, static vtable), a class with a resilient
  stored property (`swift_updateClassMetadata2`); field offsets, instance
  sizes, superclass and metaclass chains, Objective-C names, lookup by name,
  ivar offsets, objects allocated by compiled code, dynamic dispatch through
  the runtime-built vtables. Suite 34/34 at `-O` and `-Onone`. No Docker
  here: `tests/e2e/target-app.sh` not run.
- The Mac app window imports unimplemented: 5,239 -> 5,236. `mrun` still stops at
  `$s7SwiftUI28NSApplicationDelegateAdaptorVMa`.

## 2026-11-25: standard library: StaticString, text literal protocols, failure reports (PR: stdlib-staticstring)

- `stdlib/StaticString.swift`: `StaticString` (@frozen: start word, UTF-8
  count, flags byte; pointer or single-scalar representation) with all the
  literal conformances, `Unicode` and `Unicode.Scalar` (@frozen `UInt32`,
  validating initializers, Equatable/Comparable, `UInt8(ascii:)`).
- `stdlib/Core.swift`: the unicode-scalar, grapheme-cluster and string
  literal protocols (builtin and public), with their default initializers.
- `stdlib/Assert.swift`: `_fastPath`/`_slowPath`, the assert-configuration
  queries, `_precondition`, `_preconditionFailure`, `_debugPrecondition`,
  `_overflowChecked`, and the entry points compiled code calls:
  `_fatalErrorMessage`, `_assertionFailure` (StaticString form),
  `_diagnoseUnexpectedNilOptional` (now reports instead of only trapping),
  `_diagnoseUnexpectedEnumCase{,Value}` (type name from the runtime),
  `_diagnoseUnavailableCodeReached`, `_unimplementedInitializer` and the C
  entry points `_swift_stdlib_reportUnimplementedInitializer{,InFile}`.
  Reports are written to stderr in one write, in today's macOS format
  `<file>:<line>: Fatal error: <message>`, then the process traps. As on
  macOS, a force-unwrap of nil reports only in debug (`-Onone`) builds.
- Not yet: `fatalError`, `precondition`, `assert` and the other forms with a
  `String` message, and the output protocols (`TextOutputStream`,
  `CustomStringConvertible`...) whose requirements are written in `String`;
  they come with String.
- `tools/gen-integers.py`: `Int`/`UInt` from and to `Builtin.Word`.
- `tests/swiftlib/failures`: literals, scalars, and each failure in a forked
  child (report text and death by signal), at -O and -Onone. Suite 34/34 at
  both. No Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 5,236 -> 5,217.

## 2026-11-25: standard library: Hashable and Hasher (PR: stdlib-hashable)

- `stdlib/Hashing.swift`: `Hashable` (with the default `_rawHashValue(seed:)`
  and `_hashValue(for:)`, which synthesized conformances call), and
  `Hasher`: SipHash-1-3 written here, in Apple's @frozen layout (a tail
  buffer word and eight state words, 72 bytes, as `MemoryLayout` reports on
  the Linux toolchain). The seed is per process, from `arc4random`, chosen
  on first use; `SWIFT_DETERMINISTIC_HASHING=1` (or true/yes) makes it zero.
  With it, our hashes are bit-for-bit the ones Apple's standard library
  gives (checked against values printed by the swift.org toolchain).
  All the entry points programs bind to: `init()`, `init(_seed:)`,
  `init(_rawSeed:)`, `combine`, `_combine` for every width and
  `(bytes:count:)`, `_finalize`, `finalize`, the static `_hash` forms. Not
  yet: `combine(bytes: UnsafeRawBufferPointer)` (no pointer types).
- Conformances: the ten integer types (generated; `BinaryInteger` now
  inherits `Hashable`), `Bool`, `Optional where Wrapped: Hashable`, `Never`
  (also Equatable/Comparable), `Unicode.Scalar`; `ObjectIdentifier`
  (@frozen raw pointer; Equatable, Comparable, Hashable, `UInt/Int(bitPattern:)`),
  `===` and `!==`, and the Dictionary/Set "violates Hashable" reports.
- `tests/swiftlib/hashing`: deterministic hashes equal Apple's, random seeds
  differ between processes, and hashValue / `_rawHashValue` / `Hasher`
  agree for integers, Optional, ObjectIdentifier and a struct whose
  conformance the compiler synthesizes. Suite 35/35 at -O and -Onone. No
  Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 5,217 -> 5,181.

## 2026-11-25: fixes found by the standard library's collections (PR: swift-runtime-fixes)

- Loader: libraries were placed at their linked address whenever the
  header lacked `MH_PIE`, but that flag only exists on executables. A dylib
  linked at 0 (as `ld64.lld` links them) therefore landed on page zero when
  the kernel allowed it (running as root), so NULL dereferences would read
  the library. Libraries now always slide, as with dyld.
- Witness tables of resilient conformances: base-protocol entries arrive as
  tagged references to an accessor (`\xFF\x07` + offset), like associated
  conformances, but compiled code reads `wt[n]` directly as the base
  protocol's table. They are now resolved while the table is instantiated.
  Found by a generic `MutableCollection.sort()` from our stdlib on a
  conformance in another module, at -Onone.
- `swift_coroFrameAlloc`: frames of `modify`/`read` coroutines that do not
  fit the caller's buffer (plain malloc; the compiler frees them).

## 2026-11-25: the collection protocols (PR: stdlib-collections)

- `IteratorProtocol`, `Sequence`, `Collection`, `BidirectionalCollection`,
  `RandomAccessCollection`, `MutableCollection`,
  `RangeReplaceableCollection`, `RangeExpression`, with their default
  implementations (counting, indexing, `first`/`last`, `firstIndex`,
  `prefix`/`suffix`/`dropFirst`, range subscripts, `reduce`, `contains`,
  `allSatisfy`, `elementsEqual`, `partition`, an in-place `sort`,
  `reverse`, `swapAt`, `removeAll(where:)`...).
- Types: `Range`, `ClosedRange`, the partial ranges and `UnboundedRange`,
  `Slice`, `DefaultIndices`, `IndexingIterator`, `EnumeratedSequence`,
  `Zip2Sequence`/`zip`, `PrefixSequence`, `IteratorSequence`,
  `CollectionOfOne`, `EmptyCollection`, `Repeated`, and the generic
  `~=`, `min`, `max`.
- Left for the pointer and Array work: the `Sequence` requirements that
  mention buffer pointers or `ContiguousArray`, and everything returning an
  array (`map`, `filter`, `sorted`, `compactMap`...).
- `tests/swiftlib/collections`: a user-defined mutable random-access
  collection and a forward-only sequence driven through the defaults.
- The Mac app window (total `^MISSING`): 5,181 -> 4,983.

## 2026-11-25: standard library: AnyHashable (PR: stdlib-anyhashable)

- `stdlib/AnyHashable.swift`: `AnyHashable` in Apple's @frozen layout (one
  existential of the internal box protocol, 40 bytes), `base`, `==`,
  `hash(into:)`, `hashValue`, `_rawHashValue(seed:)`, `_convertToAnyHashable`
  (the compiler's implicit conversion), and `_HasCustomAnyHashableRepresentation`
  (AnyHashable of an AnyHashable is itself). Equality unboxes the other side
  with a dynamic cast and tries both directions, so a subclass instance and
  a base-class instance compare through the base class's `==`. As on macOS,
  an Optional holding a value is that value (`AnyHashable(Optional(5)) ==
  AnyHashable(5)`, same hash and base), found through an internal
  conformance of Optional checked with a metatype cast.
- Not yet: the numeric canonicalization (`AnyHashable(1 as UInt8) ==
  AnyHashable(1)` on macOS) and `description` (String).
- Found on the way, already fixed on main by #30: base-protocol entries of
  instantiated witness tables were left as tagged mangled names (Hashable's
  `Equatable` slot crashed `==` through the box).
- `tests/swiftlib/anyhashable`: ints, a synthesized struct, nesting, classes
  from both sides, Optionals, implicit conversion. Suite 37/37 at -O and
  -Onone. No Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 4,983 -> 4,972.

## 2026-11-25: floating point (PR: stdlib-float)

- `FloatingPoint` and `BinaryFloatingPoint`, `FloatingPointSign`,
  `FloatingPointClassification`, `FloatingPointRoundingRule`, and `Float`,
  `Double`, `Float80` (`@frozen` around `Builtin.FPIEEE32/64/80`, generated
  by `tools/gen-floats.py`): IEEE arithmetic and comparisons (NaN unordered),
  rounding by every rule, `squareRoot`, fused multiply-add, IEEE `remainder`,
  the bit-level view (`bitPattern`, sign/exponent/significand fields,
  `ulp`, `nextUp`, `binade`, `significandWidth`, NaN payloads), `.pi`
  (rounded toward zero, as documented), literals, `Strideable` with
  `Stride == Self`.
- Conversions both ways: concrete `IntN(Double)`/`init?(exactly:)` for every
  integer and float type, and the generic ones (`BinaryInteger`'s
  `init<T: BinaryFloatingPoint>` requirements, `BinaryFloatingPoint`'s
  integer and cross-format inits). Generic conversions go through `Float80`,
  which holds any Float or Double, and any integer up to 64 bits, exactly,
  so they round once.
- Runtime: `swift_intToFloat32/64` (integer literals wider than 64 bits,
  reached through the literal witness at run time). libSystem: `fma`,
  `fmaf`, `remainderf`, `nearbyintf` and the `long double` functions the
  compiler calls for `Float80` (`floorl`, `fmodl`, `sqrtl`...).
- `Hashable` (equal values hash alike: both zeros as +0), and for the three
  enums. Left out until their protocols exist: `description`/
  `TextOutputStreamable`, `CVarArg`, Codable, the `RawRepresentable`
  conformance of `FloatingPointSign` (its `rawValue`/`init?(rawValue:)` are
  there). `Float16` does not exist on
  x86-64 macOS and the Mac app does not use it.
- `CGFloat` is not a libswiftCore symbol: The Mac app imports it (4 symbols, mangled
  in module `CoreGraphics`) from `libswiftCoreFoundation.dylib`.
- `tests/swiftlib/floats`: IEEE corner cases, rounding, bit-level
  properties, conversions (exactness, ranges, NaN), Float80, at -O and
  -Onone; values checked from C in xmm registers. No Docker here:
  `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 4,972 -> 4,964 (`Double`/`Float` metadata
  and descriptors, `Double: Equatable` and `BinaryFloatingPoint`
  conformances, `Double.hash(into:)`,
  `Double(sign:exponentBitPattern:significandBitPattern:)`).

## 2026-11-25: pointers (PR: stdlib-pointers)

- `MemoryLayout`, the `_Pointer` protocol, `UnsafePointer`,
  `UnsafeMutablePointer`, `UnsafeRawPointer`, `UnsafeMutableRawPointer`,
  `OpaquePointer`, `AutoreleasingUnsafeMutablePointer`, the four buffer
  pointers (random-access collections; the mutable ones mutable
  collections), `withUnsafe(Mutable)Pointer`, `withUnsafe(Mutable)Bytes`,
  `Optional.map`/`flatMap`, integer `init(bitPattern:)`, and the
  `Sequence`/`MutableCollection` requirements that mention buffer pointers.
- Typed pointers are declared as plain generics: Apple's are
  `Pointee: ~Copyable` but keep their pre-Swift-6 mangling, which plain
  generics reproduce.
- The compiler allows implicit pointer conversions (`&x`, mutable to
  immutable) only when all pointer types and five conversion intrinsics
  exist (`ASTContext::hasPointerArgumentIntrinsics`). The array and string
  ones are placeholders until Array and String land.
- Runtime: `swift_arrayInitWithCopy`, `...TakeNoAlias/FrontToBack/
  BackToFront`, `swift_arrayAssignWithCopy*`, `swift_arrayAssignWithTake`,
  `swift_arrayDestroy` (new `src/frameworks/swift/array.c`), which the
  compiler emits for bulk pointer operations on non-trivial types.
- `tests/swiftlib/pointers`: copies, overlapping moves and destruction of
  class references checked through deinit counts; buffer sorting and
  slicing; raw loads and stores.
- The Mac app window (total `^MISSING`): 4,964 -> 4,913.

## 2026-11-25: C type names (PR: stdlib-ctypes)

- `CInt`, `CLong`, `CChar`, `CBool`, `CDouble` and the rest of the C type
  aliases. The compiler maps C types to Swift through them, both when
  importing headers and when it needs a C signature (`@_cdecl` functions,
  calls into imported C functions); without them IRGen crashed.
- With them, Swift code compiled for macOS imports our own SDK headers as
  Clang modules and calls into them (tried with CoreFoundation from a
  scratch SDK layout); that is the base for the Swift overlays.
- `tests/swiftlib/cdecl`: `@_cdecl` functions called from C.

## 2026-11-25: our own SDK and the Swift overlays (PR: swift-overlays)

- `build/MacOSX.sdk`: bitten's SDK headers (`sdk/include`) with a Clang
  module map (`sdk/include/module.modulemap`, CoreFoundation for now), so
  Swift code compiled for macOS imports our C and Objective-C modules.
  Swift compilations get a resource directory of our own
  (`build/swift-res`: only the Clang builtin headers and shims), because
  the toolchain's Linux CoreFoundation/Dispatch modules would shadow ours.
- Swift overlays: each `overlays/NAME/*.swift` is built against the SDK
  into `build/root/usr/lib/swift/libswiftNAME.dylib` with its module in
  `build/swift`. First one: CoreFoundation (`_CFObject` through CFHash and
  CFEqual, and `CGFloat`, which keeps its original mangled module
  `CoreGraphics` through `@_originallyDefinedIn`).
- Standard library: `unsafeBitCast`, `unsafeDowncast`, `numericCast`,
  `withExtendedLifetime`, `_fixLifetime`.
- The Mac app window: 8 of its 9 imports from libswiftCoreFoundation now resolve
  (the last, `CGFloat: CVarArg`, needs Array). Total `^MISSING`:
  4,913 -> 4,905.

## 2026-11-25: resume notes rewritten (PR: next-notes)

`docs/NEXT.md` now describes the Swift state (runtime done, standard
library in progress, overlays and our own SDK), the three kinds of Swift
tests, how the standard library is matched to Apple's by declaration, the
work in flight, and what comes after it (Foundation's Swift surface, then
SwiftUI with AppKit and the drawing stack).

## 2026-11-25: String, part 1: the representation (PR: stdlib-string)

- `stdlib/StringObject.swift`: `_StringObject` (count-and-flags word plus a
  `Builtin.BridgeObject`), `_StringGuts`, and the native storage class
  `__StringStorage` (header, real capacity, count and flags, UTF-8 at
  offset 32 followed by a NUL). The bit layout is Apple's x86-64 one, read
  off compiled code: small strings inline up to 15 bytes with discriminator
  `0xE0|n` (ASCII) or `0xA0|n` in the top byte, empty is
  `(0, 0xE000_0000_0000_0000)`; literals are `(0xD000_0000_0000_0000|n,
  0x8000_0000_0000_0000|(address-32))` (`0x1000...|n` when not ASCII);
  native strings `(0xF000...|n` or `0x3000...|n, storage pointer)`.
  Verified both ways: The Mac app's code builds literals with exactly these
  constants (`0xD000000000000011` with a pointer 32 bytes before the bytes,
  `0xE000000000000000` for "", `0xE4...` for 4-byte literals), and our -O
  test code folds its literals into the same constants.
- `stdlib/String.swift`: literals (small or immortal, inlinable so the
  optimizer constant-folds them), `+`, `+=`, `append`, `reserveCapacity`
  with copy on write (`swift_isUniquelyReferenced_nonNull_native` on the
  storage), `==`/`<` through Apple's entry points
  `_stringCompareWithSmolCheck` / `_stringCompareInternal`, hashing (UTF-8
  then 0xFF), `init(cString:)` (both), `init?(validatingCString:)`,
  `withCString` (literals and native strings are already NUL-terminated),
  `String(repeating:count:)`, `init(unsafeUninitializedCapacity:...)`,
  `hasPrefix`/`hasSuffix`, `lowercased`/`uppercased` (ASCII and Latin-1 for
  now), and the internal entry points the Mac app imports (`_StringGuts.grow`,
  `_uncheckedFromUTF8`, `_fromUTF8Repairing`, `_StringObject.sharedUTF8`).
  `stdlib/UTF8.swift`: validation (RFC 3629) and repair with U+FFFD per
  maximal subpart.
- `_convertConstStringToUTF8PointerArgument` is real: it passes the bytes
  of literals and native strings directly and copies small ones.
- Output protocols (`TextOutputStream`, `TextOutputStreamable`,
  `CustomStringConvertible`, `CustomDebugStringConvertible`,
  `LosslessStringConvertible`) with String's conformances; `fatalError`,
  `precondition`, `preconditionFailure`, `assert`, `assertionFailure` and the
  two `_assertionFailure` entry points with a String message.
- Approximations, to be replaced by tables generated from the UCD: strings
  that are not known NFC (non-ASCII ones) compare and hash by their bytes
  rather than by canonical equivalence. Shared and foreign (bridged)
  representations trap.
- `tests/swiftlib/strings`: the layout word by word, literals small, large
  and non-ASCII, copy on write, comparison, hashing, C strings both ways.
  Suite 41/41 at -O and -Onone. No Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 4,905 -> 4,866.

## 2026-11-25: standard library: Array, ContiguousArray, ArraySlice (PR: stdlib-array)

- Apple's representation on Darwin, checked against the code swiftc inlines
  into our tests and against the Mac app's own inlined array code: `Array` is one
  `Builtin.BridgeObject` (`_ArrayBuffer` / `_BridgeStorage<__ContiguousArrayStorageBase>`):
  native storage, bit 62 for an NSArray, bit 1 for native storage whose
  elements still need a type check (both sides test `0xC000000000000003`
  for "native and type-checked", mask the pointer with
  `0x00FFFFFFFFFFFFF8`). `ContiguousArray` is one storage reference;
  `ArraySlice` is {owner, subscript base address, startIndex,
  endIndex << 1 | native}. Storage is a tail-allocated `@_fixed_layout`
  class: count at +16, capacity << 1 | bridgedVerbatim at +24, elements at
  +32. The empty array is the runtime's immortal `_swiftEmptyArrayStorage`
  (array.c), whose isa is set to the stdlib's `__EmptyArrayStorage` when
  libswiftCore loads; Swift takes its address as a thin function value
  with that symbol name. `__StaticArrayStorage` exists for constant arrays.
- The mutation entry points programs inline and call keep Apple's names
  and meanings (`_makeUniqueAndReserveCapacityIfNotUnique`,
  `_reserveCapacityAssumingUniqueBuffer`, `_appendElementAssumeUniqueAndCapacity`,
  `_createNewBuffer`, `_consumeAndCreateNew`, `_getElementSlowPath`,
  `_typeCheckSlowPath`, `_adoptStorage`, `_allocateUninitialized`...),
  with the `AnyObject` pre-specializations (`@_specialize(exported:)`,
  `...yXl_Ts5`) the Mac app binds to.
- Array literals (`_allocateUninitializedArray`, `_finalizeUninitializedArray`,
  `_deallocateUninitializedArray`), `ExpressibleByArrayLiteral`, the real
  array-to-pointer conversions, `Sequence._copyToContiguousArray` (new
  requirement), `Array(seq)`, append/insert/remove/replaceSubrange/
  reserveCapacity/removeAll with copy on write, `withUnsafe(Mutable)BufferPointer`,
  the collection conformances, conditional Equatable/Hashable,
  `isKnownUniquelyReferenced`, `swap`. NSArray bridging traps
  (`_CocoaArrayWrapper`); the representation leaves room for it.
- Build: the stdlib is compiled with `-enforce-exclusivity=unchecked`, as
  Apple's is; otherwise every inlined access to array storage called
  `swift_beginAccess`.
- Runtime: generic value metadata patterns reference their value witness
  table through an indirectable pointer (a builtin type's table in another
  image: `[Int]`'s is `$sBbWV`), which was read as direct; new
  `swift_getObjectType`, `swift_lookUpClassMethod` (resilient classes'
  `CMu`), `swift_bufferAllocate`, `swift_isClassType`,
  `_swift_isClassOrObjCExistentialType`.
- `tests/swiftlib/arrays`: layout word by word, literals, mutation, COW,
  slices, class elements with deinit counts, generic structs, C pointer
  arguments, generic use at -Onone. No Docker here: `tests/e2e/target-app.sh` not
  run.
- The Mac app window (total `^MISSING`): 4,866 -> 4,776.
## 2026-11-25: Dictionary and Set, part 1: storage, hash table, core API (PR: stdlib-dictionary)

- Apple's Darwin representation: `Dictionary`/`Set` are one word, a
  `_BridgeStorage` (new, with the Builtin.BridgeObject helpers, `_isUnique`,
  `swap`) of native storage or a bridged NS collection. Native storage is
  `__RawDictionaryStorage`/`_DictionaryStorage<K,V>` (and the Set pair):
  count +16, capacity +24, scale +32, reservedScale +33, extra +34, age +36,
  seed +40, keys/elements +48, values +56, then the bitmap (+64 / +56), keys,
  values, all tail-allocated. Offsets checked against the Mac app's inlined lookups
  (`movb 0x20(%r14)`, bitmap at `0x40(%r14,...)`, keys `0x30`) and from C in
  the test, which walks storage and probes exactly like inlined code.
- `_HashTable` (+`_UnsafeBitset`): open addressing, linear probing,
  backward-shift deletion (no tombstones); in tables under 64 buckets the
  bitmap bits past the end stay set, which ends inlined iteration and hole
  searches. Max load 3/4; per-storage seed from the storage address
  (scale under deterministic hashing).
- `_swiftEmptyDictionarySingleton` / `_swiftEmptySetSingleton`: immortal C
  objects in `stdlib/GlobalObjects.c` (now linked into libswiftCore) whose
  isa is the Swift class `__EmptyDictionarySingleton` / `__EmptySetSingleton`.
- `_NativeDictionary`/`_NativeSet` with every entry point the Mac app imports
  (`_insert`, `_delete`, `mutatingFind`, `ensureUnique`, `uncheckedRemove`,
  `_unsafeInsertNew`, storage `allocate`/`copy`/`resize`...). Cocoa halves
  (`__CocoaDictionary`, `__CocoaSet` with Index/Iterator) are declared with
  Apple's shapes and trap until bridging exists.
- API: subscripts (incl. `default:`), `updateValue`, `removeValue`,
  `index(forKey:)`, `remove(at:)`, `popFirst`, `keys`/`values` views,
  iteration, `init(uniqueKeysWithValues:)`, `init(_:uniquingKeysWith:)`,
  `merge`/`merging`, `mapValues`, `compactMapValues`, `filter`,
  `reserveCapacity`, `removeAll`, Equatable/Hashable; Set insert/update/
  remove/contains, `Set(seq)`, union/intersection/subtracting/
  symmetricDifference and the subset/superset/disjoint tests;
  `_DictionaryBuilder`/`_SetBuilder`. Copy-on-write throughout.
- Waiting for Array: literals, `SetAlgebra` (refines
  ExpressibleByArrayLiteral), `init(grouping:by:)`; for Error: `_MergeError`;
  for printing: `description`.
- Runtime fixes found on the way: `swift_lookUpClassMethod` (method lookup
  functions of classes in resilient modules); metadata for
  `Builtin.NativeObject/UnknownObject/BridgeObject` (`$sBoN`, `$sBON`,
  `$sBbN`); the value-witness pointer of a generic value metadata pattern is
  indirectable (`$sBbWV` from another image came through the GOT and was used
  as the table itself). `_assumeNonNegative` for the signed integers.
- `tests/swiftlib/dictionaries`: trivial, colliding and class keys/values
  with exact deinit counts, 2000-element insert/remove rounds, churn at
  constant size, COW, iteration order stability, the views, set algebra.
  No Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 4,866 -> 4,738. Left from this area:
  literals, SetAlgebra, Codable, `description`.
## 2026-11-25: Swift Concurrency, part 1: the async runtime and _Concurrency (PR: conc-runtime)

- `src/frameworks/concurrency/` (C, built with clang: functions with the
  `swiftasync` convention, async context in r14, error/self in r13 and
  guaranteed tail calls, cannot be written for gcc; the Makefile has a clang
  rule for this directory):
  - `task.c`: `swift_task_create` (async function pointer, option records
    for the initial executor, task groups and async let; priority, child,
    copy-task-locals, enqueue and discarding flags), one allocation holding
    the task, its result and its initial context; the per-task LIFO slab
    allocator (`swift_task_alloc/dealloc`, `_dealloc_through`,
    `swift_job_allocate`); futures (`swift_task_future_wait`,
    `_throwing`, direct-continuation convention); cancellation with
    handler records and child propagation; continuations
    (`swift_continuation_init/await/resume/throwingResume*`);
    `swift_task_switch`; task-local values; current task/priorities.
  - `executor.c`: the generic executor on our libdispatch's global queues,
    the main executor on the main queue (`swift_task_asyncMainDrainQueue` is
    `dispatch_main`), default actors (a FIFO in the actor's 12 private words,
    drained on the global queues in batches), custom `SerialExecutor`s through
    a Swift helper found by name, `swift_job_run`, delayed and deadline
    enqueues, clocks, `isCurrentExecutor`/`checkIsolated`/unexpected-executor
    reports (warn and continue, as macOS does in Swift 5 mode).
  - `group.c`: task groups (`swift_taskGroup_*`, `wait_next_throwing`,
    `waitAll`) and async let (`swift_asyncLet_begin/get/get_throwing/finish`).
- ABI checked against swiftc 6.3 output: Job is 64 bytes (run function at
  56), the task's resume context at 64 (compiled code reads it to store a
  continuation's result), continuation contexts `{parent, resume, flags,
  await state, error, result pointer, executor}`, `swift_continuation_await`
  takes its context in rdi (not r14), non-throwing task closures reach the
  completion with r13 zeroed by their thunk, the special waiting functions
  get (caller context, ..., resume function, 40-byte scratch context).
  `swift_async_extendedFramePointerFlags` is weak-imported and left
  unresolved so it binds to 0.
- `overlays/_Concurrency/` (our own Swift, module `_Concurrency`, which
  mangles as `Swift`): `Actor`, `Executor`, `SerialExecutor`,
  `TaskExecutor`, `UnownedSerialExecutor`, `UnownedJob`/`Job`/`ExecutorJob`,
  `JobPriority`, `GlobalActor`, `MainActor`, `Task` (init/detached, value,
  result, cancel, yield, isCancelled, checkCancellation, priorities),
  `TaskPriority`, `CancellationError`, `withTaskCancellationHandler`,
  `UnsafeCurrentTask`, `UnsafeContinuation`, `CheckedContinuation` (a cell
  in the runtime catches double resumes and leaks; the `function: String`
  initializer is still to come), `withUnsafe/CheckedContinuation`
  (+throwing). `swift_task_getCurrent` returns +0: Swift callers retain.
- Swift tests now import `_Concurrency` implicitly; `tests/swiftlib/async`
  starts a task from C and runs the main queue: futures, typed errors,
  continuations resumed from dispatch threads, 100 tasks racing on an actor,
  `@MainActor` state from detached tasks, cancellation.
- Also needed: `stdlib/Error.swift` (`Error`, `Result`, the `try!`/error-in-main
  entry points), `swift_getObjectType`, `swift_lookUpClassMethod`.
- No Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): BEFORE -> AFTER.

## 2026-11-25: key paths (PR: stdlib-keypaths)

- `AnyKeyPath` (Hashable), `PartialKeyPath`, `KeyPath`, `WritableKeyPath`,
  `ReferenceWritableKeyPath` in `stdlib/KeyPath.swift`, with `appending(path:)`
  (every overload), `rootType`/`valueType`, and the projection entry points
  the compiler calls for `root[keyPath:]`: `swift_getAtKeyPath`,
  `swift_setAt(Reference)WritableKeyPath`, `swift_getAt(Partial|Any)KeyPath`.
- Runtime (`src/frameworks/swift/keypath.c`): `swift_getKeyPath` instantiates
  the compiler's patterns into a key path object (the library class plus a
  private buffer of components): stored struct/class/tuple fields (inline,
  out of line, unresolved through metadata or a field offset global),
  computed properties and subscripts with captured arguments (layout,
  initializer and copy/destroy/equals/hash witnesses), optional
  chain/force/wrap, generic environments, external property descriptors, and
  the once-cache (immortal object). The yield-once coroutines
  `swift_readAtKeyPath` and `swift_modify*AtKeyPath` and the Swift entry
  points share one projection engine: steps up to the last one through a
  reference are only read, computed steps after it are written back in
  reverse. `swift_copyKeyPathTrivialIndices`. Getters return indirectly in
  rax, so `callconv.S` gained `sw_call_indirect`.
- `type(of:)` and `_openExistential` declared (resolved by the type checker,
  but they must exist).
- Fix: a generic subclass copied each ancestor's vtable from that ancestor's
  own metadata, losing intermediate overrides (WritableKeyPath lost
  KeyPath's override of `_rootAndValueType`); everything now comes from the
  immediate superclass.
- `tests/swiftlib/keypaths`: structs, tuples, classes and inherited fields,
  nested paths, optional chaining and force, identity, key paths as
  functions, computed properties, subscripts with trivial and class
  arguments (released with the key path), nonmutating setters, generic
  contexts, an external generic descriptor (`UnsafeMutablePointer.pointee`),
  equality/hash, kinds, appending; at -O and -Onone. No Docker here:
  `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 4,561 -> 4,548 (every libswiftCore key path
  symbol it imports).

## 2026-11-25: String, part 2: Unicode, Characters, views, Substring (PR: stdlib-string-2)

- `tools/gen-unicode.py` generates `stdlib/UnicodeData.swift` from the
  Unicode 16.0 UCD (grapheme break, extended pictographic, canonical
  decomposition/composition, combining classes, case mappings incl.
  SpecialCasing), packed into string literals that
  `stdlib/UnicodeTables.swift` decodes on first use.
- Strings now compare and hash by canonical equivalence (NFC), replacing
  part 1's byte comparison for non-ASCII strings; `lowercased`/`uppercased`
  use the full tables (ß, Greek, ligatures).
- `Character` and the character view: extended grapheme clusters (UAX #29,
  incl. emoji ZWJ sequences, regional-indicator pairs, Indic conjuncts),
  `String.Index` with Apple's bit layout (encoded offset, transcoded offset,
  cached character stride), bidirectional indexing, `RangeReplaceableCollection`
  (insert, remove, removeSubrange, append of Characters).
- Views: `utf8`, `utf16` (with surrogate positions), `unicodeScalars`
  (mutable), each a `BidirectionalCollection` sharing `String.Index`.
- `Substring` with its views, hashing equal to the String's, conversions.
- `tests/swiftlib/strings`: canonical equivalence, cluster counts, indices
  both ways, the three views, substrings, mutation, case beyond Latin-1.
  Suite 45/45 at -O and -Onone. No Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 4,548 -> 4,468.

## 2026-11-25: SDK headers for the C library, the Darwin and ObjectiveC overlays (PR: sdk-darwin-objc)

- `sdk/include`: the C library headers Swift code imports (stdio, stdlib,
  string, unistd, fcntl, sys/*, signal, pthread, netdb, netinet, termios,
  locale, math, dlfcn, spawn, poll, ...) with Apple's declarations, and a
  `module.modulemap` splitting them into Apple's modules: `Darwin` with its
  submodules, `_errno`, `_signal`, `ObjectiveC`. Variadic calls get
  fixed-argument inline helpers (`__bitten_open`, `__bitten_fcntl`, ...).
- Overlays: `Darwin` (file mode constants as `mode_t`, the variadic `open`,
  `openat`, `fcntl`, `ioctl` forms, `stdin`/`stdout`/`stderr`,
  `DarwinBoolean`); `_errno` (`errno`, `POSIXErrorCode`) and `_signal`
  (`SIG_DFL`, `SIG_IGN`, `SIG_HOLD`, `SIG_ERR`), declared
  `@_originallyDefinedIn(module: "Darwin", macOS 14.0)` as Apple does, so
  they keep Darwin's mangling; `ObjectiveC` (`ObjCBool`, `Selector`,
  `NSZone`, NSObject's Equatable/Hashable through `-isEqual:`/`-hash`).
  The Makefile builds overlays in dependency order (`OVERLAY_DEPS_NAME`).
- `RawRepresentable` in the stdlib (raw-value enums and imported C enums).
- Pitfall: `@_originallyDefinedIn(..., macOS 9999)` makes swift-frontend
  emit an `$ld$hide$os<v>$` directive for every version up to 9999 and run
  out of memory (it took the machine down); use the real version.
- Those `$ld$hide` directives hide the moved symbols from targets below
  macOS 14, so a swiftlib test can name a deployment target
  (`SWLIB_MACOS_NAME`); `tests/swiftlib/darwin` uses 14.0. The Mac app targets 14+
  and binds to `libswift_errno`/`libswift_signal` directly.
- `objc/objc.h`: `sel_registerName` and friends gained Apple's
  nullability (without it `SEL` imports as `Selector?`).
- `tests/swiftlib/darwin`: getpid/strlen, errno and POSIXErrorCode, open
  with mode, fcntl, write/fstat, signal with SIG_IGN, DarwinBoolean,
  ObjCBool, Selector equality/hash/name. Suite 46/46 at -O and -Onone. No
  Docker here: `tests/e2e/target-app.sh` not run.
- The Mac app window (total `^MISSING`): 4,468 -> 4,432.

## 2026-11-25: String, part 3: printing, interpolation, descriptions (PR: stdlib-string-3)

- `stdlib/Print.swift`: `print`/`debugPrint` (to stdout and to any
  `TextOutputStream`), `_print_unlocked`/`_debugPrint_unlocked` (Optionals
  through their debugDescription, then TextOutputStreamable, description,
  debugDescription), `String(describing:)`, `String(reflecting:)`,
  `String(_: LosslessStringConvertible)`, `_typeName`.
- `stdlib/StringInterpolation.swift`: `StringInterpolationProtocol`,
  `ExpressibleByStringInterpolation`, `DefaultStringInterpolation` (Apple's
  one-String layout; programs inline it), String and Substring literals.
- `stdlib/Descriptions.swift`: `BinaryInteger.description` and
  `String(_:radix:uppercase:)`, `FixedWidthInteger.init?(_: String)`;
  Float/Double/Float80 description, debugDescription, `write(to:)`,
  `init?(_: String)` and `init?(_: Substring)`; Bool; Optional's
  debugDescription; Array, ContiguousArray, ArraySlice, Set, Dictionary
  ("[k: v]", "[:]"); Range/ClosedRange; String, Substring, Character and
  Unicode.Scalar debug text (`escaped(asASCII:)`); StaticString; AnyHashable.
- `stdlib/StringProtocol.swift`: `StringProtocol` (the requirements used so
  far; the protocol is resilient) with String and Substring, `joined(separator:)`
  over StringProtocol sequences and over String bidirectional collections.
- `ExpressibleByDictionaryLiteral` and Dictionary's literal init;
  `_OptionalNilComparisonType` (`x == nil` for non-Equatable wrapped types
  did not compile before). BinaryInteger now refines CustomStringConvertible
  and FixedWidthInteger LosslessStringConvertible, as Apple's do.
- Runtime: `src/frameworks/swift/format.c` with Apple's entry points
  `swift_float{32,64,80}ToString` (shortest round-trip digits, Swift's
  decimal/exponential switch at 1e-4 and 2^24/2^53/2^64, "inf", "nan",
  debug NaN payloads), `swift_{u,}int64ToString`,
  `_swift_stdlib_strto{f,d,ld}_clocale`; `swift_getDynamicType` in casts.c.
- Approximation until Mirror exists: a value with no description protocol
  prints its type name (qualified for classes), not Apple's
  "Point(x: 1, y: 2)" or enum case name.
- `tests/swiftlib/printing`: integers (all widths, radix, parsing), floats
  (shortest digits, both notations, specials, parsing), Optional,
  collections, ranges, escaping, interpolation, print to a string and to
  stdout. Suite 47/47 at -O and -Onone. No Docker here: `tests/e2e/target-app.sh`
  not run.
- The Mac app window (total `^MISSING`): 4,432 -> 4,392.

## 2026-11-25: SetAlgebra and OptionSet (PR: stdlib-setalgebra)

- `stdlib/SetAlgebra.swift`: `SetAlgebra` with Apple's requirements
  (including which arguments are `__owned`: that is in the method
  descriptors programs bind to) and its default implementations;
  `OptionSet` with the defaults for `Element == Self` and for
  FixedWidthInteger raw values (what NS_OPTIONS types and Swift option sets
  use); Set conforms to SetAlgebra (the four same-type operations it lacked
  were added).
- `tests/swiftlib/optionsets`: a Swift option set (literals, insert, remove,
  update, the algebra), generic SetAlgebra code over an option set and over
  Set. Suite 48/48 at -O and -Onone. No Docker here: `tests/e2e/target-app.sh` not
  run.
- The Mac app window (total `^MISSING`): 4,392 -> 4,358.

## 2026-11-25: AppKit, first part; CoreGraphics geometry; dispatch header (PR: appkit-skeleton)

- `frameworks/AppKit`: AppKit as an Objective-C Mach-O framework like
  Foundation. Every class the Mac app links against exists in its place in the
  hierarchy (the table in `tools/gen-appkit.py` generates the skeleton and
  `sdk/include/AppKit/AppKitClasses.h`), with every exported constant at
  its documented value. Hand-written: NSResponder (responder chain),
  NSView (hierarchy, frames/bounds, display pass, coordinate conversion,
  hit testing), NSControl, NSWindow (content view, title bar geometry,
  ordering, key window, resize notifications), NSApplication (delegate
  life cycle, activation, `run` handing the main thread to the main
  dispatch queue, terminate), NSEvent, NSColor, NSFont, NSScreen
  (`BITTEN_SCREEN=WxH`), NSGraphicsContext, NSMenu/NSMenuItem.
- CoreGraphics geometry in `mrun` (`src/frameworks/coregraphics`): CGRect
  arithmetic with null/infinite rectangles, affine transforms; headers in
  `sdk/include/CoreGraphics`. Foundation's header now takes CGFloat and the
  NS geometry types from there.
- SDK: `NS_ENUM`/`NS_OPTIONS`/`NS_SWIFT_NAME` with the attributes the Swift
  importer reads; `dispatch/dispatch.h` (C interface); Clang modules for
  CoreGraphics, Foundation and AppKit, so Swift code can `import AppKit`.
- `tests/appkit/basics`: application and delegate, windows, view
  hierarchy, hit testing, conversion, display passes.
- The Mac app window (total `^MISSING`): 4,358 -> 4,099; every Objective-C AppKit
  import resolves (the rest are AppKit's Swift extensions).

## 2026-11-25: Combine, Observation, the CoreGraphics overlay; Swift frameworks (PR: combine-observation)

- Frameworks written in Swift: `frameworks/NAME/*.swift` builds into
  `NAME.framework/Versions/A/NAME` (module in `build/swift`), against the
  SDK, every overlay, Foundation and AppKit; `SWIFT_FW_DEPS_NAME` orders
  and links frameworks that import each other.
- Combine (`frameworks/Combine`): Publisher/Subscriber/Subscription,
  demand, `Sink`, `AnyCancellable`, subjects, `AnyPublisher`, `Just`,
  `Map`/`Drop`/`ReceiveOn`/`MergeMany`/`Autoconnect`, schedulers,
  `ObservableObject` with its per-object `objectWillChange` publisher, and
  `@Published` (with the enclosing-instance subscript the compiler uses
  for class properties). Synchronous delivery.
- Observation (`overlays/Observation`, libswiftObservation):
  `ObservationRegistrar` and `withObservationTracking`: reads are recorded
  per (object, key path) while tracking; the first write to any of them
  calls `onChange` once.
- CoreGraphics overlay: the importer maps the C `CGFloat` typedef to the
  Swift `CGFloat` it finds in a Swift module named CoreGraphics; this
  overlay re-exports the C module and the CoreFoundation overlay's
  `CGFloat`, so `CGSize.width` and friends are CGFloat in Swift.
- The Mac app window (total `^MISSING`): 4,099 -> 4,060 (all Combine and
  Observation imports resolve).

## 2026-11-25: Codable; map/filter/sorted; string switches (PR: stdlib-codable)

- Codable (generated by `tools/gen-codable.py`): `Encodable`, `Decodable`,
  `CodingKey`, `CodingUserInfoKey`, `Encoder`/`Decoder`, the keyed,
  unkeyed and single-value container protocols with every per-type
  overload, the type-erasing `KeyedEncodingContainer` and
  `KeyedDecodingContainer`, `EncodingError`/`DecodingError`, and the
  conformances of the primitives, Optional, Array, ContiguousArray, Set,
  Dictionary (String/Int keys keyed, others as pairs) and RawRepresentable
  (generic and the concrete raw types programs bind to).
- The array-returning sequence operations were missing (the Array work's
  second part was lost in an interrupted session): `map`, `filter`,
  `compactMap`, `flatMap`, `sorted`, `reversed`, `split`, `joined`, with
  the `rethrows` forms programs bind to.
- Metatype equality (`T.self == Int.self`), substring `contains` and
  `range(of:)`, and the string-switch intrinsics `_findStringSwitchCase`
  (+WithCache) that `switch` over strings and String-backed enums need
  (without them the compiler crashed).
- `tests/swiftlib/codable`: synthesized conformances round-tripped through
  a tree encoder/decoder written in the test.
- The Mac app window (total `^MISSING`): 4,060 -> 3,927.

## 2026-11-25: progress chart (PR: progress-chart)

- `tools/progress.py`: counts the Mac app window's imports (Contents/MacOS/App
  and Sparkle, with `llvm-nm -m -u`) per area, takes what is still missing
  from `mrun --check`, reads the layer states from `docs/ROADMAP.md`, and
  draws `progress.svg` (light and dark) with the history in `history.csv`.
  `backfill` seeds the history from the "the Mac app window" lines of this log,
  one point per merged change.
- `tools/progress-update.sh`: for cron on a machine with App.dmg. When
  `main` moves it builds a clean checkout (`nice`, `make -j2`, skipped
  when memory is short), measures, and pushes the chart to the `progress`
  branch, which the README shows. Nothing from the image is published.
- ROADMAP: layers 13, 14 and 16 are in progress (CoreGraphics geometry,
  AppKit, Combine and Observation), no longer "not started".
- The Mac app window (total `^MISSING`): 3,927 (unchanged).
## 2026-11-25: SwiftUI begins; Foundation's Swift overlay; os logging (PR: swiftui-start)

Driven by running the Mac app; it now gets through its app struct's metadata, the
delegate adaptor, its LazyState/StateObject properties, clocks and logging
and stops at Foundation's `URL` (3,724 unimplemented imports, from 3,927).

- SwiftUI (`frameworks/SwiftUI`): `View`/`Scene`/`App`, the result builders,
  `TupleView`, `_ConditionalContent`, `EmptyView`, `AnyView`, the property
  wrappers with Apple's frozen layouts where programs initialise them inline
  (`State`, `Binding`, `StateObject`, `ObservedObject`) and `LazyState`,
  `NSApplicationDelegateAdaptor`, `WindowGroup`/`Window`/`Settings`/
  `_TupleScene`, and `App.main()` driving NSApplication through a host that
  walks scene tuples via tuple metadata. Rendering comes with CoreGraphics.
- Foundation's Swift overlay, linked into Foundation.framework as on macOS
  (`frameworks/Foundation/swift`): String/Substring/Array/Dictionary/Set/
  Int/Double/Bool bridging. The stdlib gains `_ObjectiveCBridgeable` and the
  compiler's bridging entry points; Foundation's header marks NSString,
  NSArray, NSDictionary, NSSet with `swift_bridge("Swift.T")` (what Apple's
  API notes do) and uses assume-nonnull regions, so imported APIs read as
  Swift types with Apple's optionality.
- AppKit header fixes for faithful import: assume-nonnull, class properties
  (`NSApplication.shared`), `NS_OPTIONS` style masks.
- CGFloat is now a full `BinaryFloatingPoint` forwarding to Double, with the
  conversions both ways (the compiler's implicit CGFloat/Double conversion
  needs them).
- Standard library: `Duration`, `DurationProtocol`, `InstantProtocol`,
  `Unmanaged`, `CVarArg`/`CVaListPointer`, `multipliedFullWidth`.
- `_Concurrency`: `Clock`, `ContinuousClock`, `SuspendingClock`, their
  Instants, `Task.sleep(for:/until:/nanoseconds:)`.
- os: headers with the OS-object model Swift expects (os_log_t is the class
  OS_os_log, `OSLog` in Swift), `os_log_create`, `_os_log_impl` (formats
  Apple's argument buffer; errors/faults to stderr, all levels with
  `BITTEN_LOG=1`), signposts; the `os` overlay (`Logger`, `OSSignposter`,
  `OSSignpostID`, log type constants). The OS_os_log class lives in exported
  storage (`dx_os_object_class_in`) because Swift refers to it by symbol.
- Runtime/loader: `swift_dynamicCastUnknownClass(Unconditional)`;
  `___chkstk_darwin` (stack probe, assembly); unimplemented-import stubs
  now build an aligned frame (tail-called stubs crashed inside the error
  report).

## 2026-11-25: the target app, unnamed

- The project no longer names its yardstick app anywhere: it is "the target
  app" (a terminal app shipped as `App.dmg`). History was rewritten to
  match; `docs/TARGET-APP.md`, `examples/mac-terminal` and
  `tests/e2e/target-app.sh` are the renamed files.
- `examples/mac-terminal` and the e2e test take the app's command-line
  program from `APPCLI` instead of a built-in name.
- `tools/progress.py` finds the app's main executable from its
  `Info.plist` (`CFBundleExecutable`) and counts the frameworks it bundles,
  so it works for any `.app`; `progress-update.sh` takes `TARGET_APP`.

## 2026-11-25: bundles, user defaults, property lists

- Foundation: `NSPropertyListSerialization` (XML and binary `bplist00`
  reading, XML writing), `NSBundle` (main bundle from the executable's
  `.app`; `Contents/` and flat layouts, so SwiftPM resource bundles work;
  Info.plist, resources, `.strings` tables in text or plist form),
  `NSUserDefaults` (argument, app, suite, global and registration domains,
  saved under `~/Library/Preferences`; no KVO yet), standard directories
  (`NSSearchPathForDirectoriesInDomains`, `URLsForDirectory:inDomains:`,
  `URLForDirectory:...`) and URL forms of the file operations.
- Foundation Swift overlay: `URL`, `UUID`; re-exports Darwin.
- stdlib: `Unicode.UTF8/UTF16/UTF32`, `String(decoding:as:)`,
  `FixedWidthInteger.init?(_:radix:)`, `Collection.split`, generic `+`
  for range-replaceable collections.
- `@[]` and `@{}` were the `__NSCFArray`/`__NSCFDictionary` class objects:
  clang loads `___NSArray0__` as an `id` variable, so the symbol now points
  at the empty collection instead of being it.
- Loader: a symbol a system library lacks is looked up in the other loaded
  system images (apps bind `NSUserDefaults` to CoreFoundation); classes
  nobody provides get a placeholder class whose messages report "class X is
  not implemented in bitten yet" instead of crashing in a stub.
- Target app window (total `^MISSING`): 3,724 -> 3,658. It now runs past
  user defaults, bundles and UUIDs and stops at `Synchronization.Mutex`.

## 2026-11-25: progress chart, simplified (PR: progress-simple)

- The README chart is now one simple picture: the share of the target
  app's imports implemented, and one bar per area. The history is still
  recorded in `history.csv` on the `progress` branch but no longer drawn.

## 2026-11-25: progress chart as a ring (PR: progress-ring)

- The README chart is a single progress ring: the share of the target
  app's imports implemented, with the counts beside it. Light and dark.

## 2026-11-25: progress ring by area (PR: progress-ring-areas)

- The ring's filled arc is split into one coloured segment per area (its
  implemented imports as a share of all of them), with a legend of each
  area's own progress beside it. No grey: open work is a pale blue.

## 2026-11-25: Synchronization, CharacterSet, String's Foundation API

- New overlay `Synchronization`: `Mutex`, `_MutexHandle`, `_Cell` and
  `Atomic` with Apple's raw layouts (programs inline their operations, so
  only metadata comes from the library). `os/lock.h` (`os_unfair_lock`) in
  the SDK; runtime gains `swift_copyPOD` and
  `swift_runtimeSupportsNoncopyableTypes`; stdlib gains `BitwiseCopyable`.
- Foundation's Swift overlay: `CharacterSet` (sorted scalar ranges;
  predefined sets from NSCharacterSet; SetAlgebra), `Locale` (identifier,
  current from the environment), `String.Encoding`, `String(format:)`,
  `String.CompareOptions`/`ComparisonResult`, and StringProtocol's
  Foundation methods: `components(separatedBy:)`, `trimmingCharacters`,
  `replacingOccurrences`, `range(of:options:range:locale:)`, the compare
  family (numeric and case-insensitive), percent encoding, `capitalized`.
  NSObject, String and Substring are `CVarArg` (as objects for `%@`).
- stdlib: `withVaList`/`getVaList` build an x86-64 va_list.
- Headers: `NSStringCompareOptions` and `NSComparisonResult` are proper
  NS_OPTIONS/NS_ENUM types with Apple's Swift names.
- Tests: `tests/swiftlib/foundation` (swiftlib tests can now link
  frameworks via `SWLIB_LIBS_<name>`).
- Target app window (total `^MISSING`): 3,658 -> 3,613. It now stops at
  `JSONEncoder`.

## 2026-11-25: progress ring, "working on now" and an estimate (PR: progress-now)

- The area the most recent change moved is "working on now": its ring
  segment, legend row and a band under the ring get a soft glow, with the
  imports it gained in the last 24 hours.
- A rough estimate of the time left, from the pace of the last three days
  of history; it says so when there is too little history.

## 2026-11-25: progress ring, compact "now" marker (PR: progress-now-compact)

- The "working on now" band is gone: the current area gets a glowing dot
  and a small NOW tag in the legend, its last-day gain and the estimate
  are one line each under the legend, and the glow is 40% brighter.

## 2026-11-25: progress ring colours (PR: progress-colors)

- Warmer palette, the same hue for an area in light and dark; no NOW tag
  or glowing ring segment any more: the current area only has a soft glow
  behind its dot, and the line under the legend names it.

## 2026-11-25: progress ring footer (PR: progress-timestamp)

- No estimate any more; the update time is a plain timestamp in the
  bottom-left corner.

## 2026-11-25: progress ring, no "now" marker (PR: progress-no-now)

- The current-area marker and its line are gone; the card is the ring,
  the legend and a timestamp.

## 2026-11-25: progress ring, glow back (PR: progress-glow-back)

- The soft glow behind the current area's legend dot is back; only the
  "now" line of text stays removed.

## 2026-11-25: Data

- Foundation's Swift overlay: `Data`, written to Apple's declared shape
  because programs inline it: @frozen, 16 bytes, a @frozen
  `_Representation` (`empty`, `inline` of 14 bytes, `slice` with Int32
  bounds, `large` with a boxed range) over `__DataStorage`, whose fields
  inlined code reaches only through accessors. Mutation, slicing (indices
  kept), the 32-byte-block `Iterator`, base64, files (atomic writes),
  search, Codable, NSData bridging. `DataProtocol`, `MutableDataProtocol`
  and `ContiguousBytes` with Apple's requirement order, and the standard
  library's buffers and arrays conforming.
- `String`/`StringProtocol`: `data(using:)`, `init?(data:encoding:)`,
  `init?(bytes:encoding:)`, `init(contentsOf:encoding:)`, `write(to:...)`.
- Errors: `NSError: Error`, and the compiler's `_convertErrorToNSError` /
  `_convertNSErrorToError` (for `as NSError`).
- Headers: the NSData option types are NS_OPTIONS with Apple's Swift names.
- stdlib: `Unsafe(Mutable)(Raw)BufferPointer(rebasing:)`.
- Target app window (total `^MISSING`): 3,613 -> 3,522. It still stops at
  `JSONEncoder` (next).

## 2026-11-26: CryptoKit (PR: cryptokit)

- `frameworks/CryptoKit`: CryptoKit as a Swift framework. Hashing (`Digest`,
  `HashFunction`, SHA256/384/512, `Insecure.SHA1`/`MD5`) over CommonCrypto's
  digests, `SymmetricKey`, `SharedSecret`, AES-GCM (`seal`/`open`, `Nonce`,
  `SealedBox` with its combined form) over CommonCrypto's GCM, and the
  public-key types: P256, P384 and P521 (`Signing` with ECDSA,
  `KeyAgreement` with ECDH; raw, x9.63 and PEM representations, compact key
  generation) and Curve25519 (Ed25519 `Signing`, X25519 `KeyAgreement`).
  `SecureEnclave` exists with `isAvailable == false`; its initialisers take
  Security and LocalAuthentication types and are not provided.
  `tools/gen-cryptokit.py` writes the three NIST curves from one template.
- `src/frameworks/cryptokit/ec.c`: the arithmetic, written from the
  standards: Montgomery multiplication over 32-bit limbs, Jacobian
  coordinates for the NIST curves (parameters self-checked at first use:
  G on the curve, n*G = infinity), the X25519 ladder, Ed25519 in extended
  coordinates with its constants derived at first use. Not constant-time.
  Checked against RFC 7748 and RFC 8032 vectors, and ECDSA against an
  independent implementation both ways on all three curves.
- `tests/swiftlib/cryptokit`: SHA-2 and AES-GCM vectors, RFC 8032 and RFC
  7748 through the Swift API, round trips on every curve, PEM, tampering.
- Target app window (total `^MISSING`): 3,522 -> 3,378 (144 of its 146
  CryptoKit imports; the other two are the Secure Enclave initialisers).

## 2026-11-26: Date, JSON, Decimal; collection ABI; missing-descriptor reports

- Foundation's Swift overlay: `Date` (seconds since 2001; Codable as
  Apple's, NSDate bridging), `JSONEncoder`/`JSONDecoder` (own writer and
  parser; output formatting, date/data/key/float strategies, snake case,
  pretty printing, exact integers), `Decimal` (the C struct NSDecimal;
  128-bit mantissa arithmetic, parsing, description, rounding via
  `NSDecimalRound`, Codable).
- Foundation (ObjC): `NSDistributedNotificationCenter` (delivers within the
  process; nothing else listens in the container).
- stdlib ABI: `Collection.subscript(position:)` is `@_borrowed` (a `_read`
  requirement) and Bidirectional/RandomAccessCollection declare
  `index(_:offsetBy:)`, `index(_:offsetBy:limitedBy:)` and
  `distance(from:to:)` as `@_nonoverride` requirements, as Apple's do;
  programs send resilient witnesses keyed by those requirements. New:
  `Identifiable`, `CaseIterable`, `_stdlib_isOSVersionAtLeast` (#available,
  answered as macOS 15.0).
- Loader/runtime: `dx_stub_name` recognises unimplemented-import stubs;
  `swift_getWitnessTable` now reports a missing conformance or protocol
  descriptor by name instead of crashing on the stub's code bytes.
- Target app window (total `^MISSING`): 3,378 -> 3,304. It now stops at
  `NSOperationQueue`.

## 2026-11-26: operation queues; object constants; stubs that say what they are

- Foundation: `NSOperation`, `NSBlockOperation`, `NSOperationQueue` over
  dispatch (dependencies, max concurrency, priorities, suspension,
  cancellation, completion blocks, `currentQueue`/`mainQueue`, barriers).
  Without key-value observing, operations that finish asynchronously are
  noticed by polling `isFinished`. Test: `tests/foundation/operations`.
- Loader: unimplemented imports shaped like Apple's string constants
  (`NS...Key`, `...Notification`, `...Domain`, `k...Attribute`,
  `k...Notify...`) are bound to a slot holding an immortal string of their
  name, the value most such constants have, instead of to code.
- Stubs now begin with a jump over their name pointer, so a stub read as
  data decodes to its name (`dx_stub_value_name`); messaging one reports
  "object constant X is not implemented" instead of a bogus tagged pointer.
- libSystem: `__sincos_stret`, `__sincosf_stret` and the `pi` variants.
- Target app window (total `^MISSING`): 3,304 -> 3,301. It now runs into
  AppKit: `-[NSApplication effectiveAppearance]`.

## 2026-11-26: the Dispatch overlay (PR: dispatch-overlay)

- `overlays/Dispatch` (libswiftDispatch): `DispatchQueue` (`main`,
  `global(qos:)`, the labelled initializer with attributes, QoS,
  autorelease frequency and target; `async`/`asyncAfter`/`sync` with
  results and errors, barriers, `concurrentPerform`, queue-specific
  values), `DispatchGroup`, `DispatchSemaphore`, sources (`makeTimerSource`,
  read/write, file-system, signal and user-data sources, with
  `DispatchSourceProtocol`'s handlers and `DispatchSourceTimer.schedule`),
  `DispatchTime`/`DispatchWallTime`/`DispatchTimeInterval` and their
  arithmetic, `DispatchQoS`, `DispatchWorkItemFlags`, `DispatchPredicate`
  and `dispatchPrecondition`, `DispatchSpecificKey`, and `DispatchData`
  (holding its bytes directly). It calls libdispatch by symbol.
- `sdk/include/dispatch/swift.h` and a `Dispatch` Clang module: the
  dispatch objects as Objective-C classes (`OS_dispatch_queue`...), the
  source protocols, and the factory initializers Swift calls
  (`DispatchQueue(__label:attr:queue:)`, `DispatchGroup()`,
  `DispatchSemaphore(value:)`, `enter`/`leave`), bound to the C symbols by
  asm labels so they never meet `<dispatch/dispatch.h>`, which C and
  Objective-C code keeps using unchanged.
- `src/frameworks/dispatch/swift_classes.c`: exported storage for
  `_OBJC_CLASS_$_OS_dispatch_{object,queue,group,semaphore,source,data}`.
  `dispatch_object_class()` builds those classes in it (a four-line hook)
  through the new `dx_os_object_class_in_super` in the Objective-C runtime,
  so dispatch objects and Swift code share one class each.
- `tests/swiftlib/dispatch`: queues, groups, semaphores and timeouts,
  timers, user-data sources, times, specific values, data.
- Target app window (total `^MISSING`): 3,301 -> 3,215 (all 84 Dispatch
  overlay imports and the two dispatch classes it binds from libSystem).

## 2026-11-26: Network.framework (PR: network)

- `frameworks/Network`: `NWConnection` and `NWListener` over BSD sockets
  (TCP, UDP and Unix-domain; getaddrinfo, both address families, the
  state machine with `preparing`/`ready`/`failed`/`cancelled`, `send` with
  final-message half-close, `receive` with minimum and maximum lengths,
  establishment and data-transfer reports), `NWEndpoint` with `Host` and
  `Port`, `IPv4Address`/`IPv6Address`, `NWInterface`, `NWError`,
  `NWPath` and `NWPathMonitor` (interfaces by index), `NWParameters` with
  its protocol stack, and the TCP, UDP, IP and TLS protocol classes. Each
  connection does its blocking work on two private serial queues and
  reports on the queue it was started on. There is no TLS: a connection
  or listener that asks for it fails with `NWError.tls`.
- `sdk/include/Security/SecProtocolObject.h` and a `Security` Clang module:
  the TLS protocol object types (`sec_protocol_options_t`,
  `sec_protocol_metadata_t`) Network's API names.
- Makefile: `SWIFT_FW_MACOS_NAME` gives a Swift framework a later
  deployment target, as `SWLIB_MACOS_NAME` does for tests. Network uses
  14.0, because `NWError.posix` carries `POSIXErrorCode`, which lives in
  the _errno overlay from macOS 14 and is hidden from older targets.
- `tests/swiftlib/network`: addresses and endpoints, a loopback listener
  and client exchanging data with a half-close, refused, DNS and TLS
  failures, the path monitor.
- Target app window (total `^MISSING`): 3,215 -> 2,999 (all 216 Network
  imports).

## 2026-11-26: Carbon keyboard input sources and events; Launch Services bits (PR: carbon)

- `src/frameworks/carbon/carbon.c`: Text Input Sources with one source,
  the US keyboard layout, as a CF dictionary of its properties
  (`TISCopyCurrentKeyboardLayoutInputSource` and friends,
  `TISGetInputSourceProperty`, `TISCreateInputSourceList`), the `kTIS...`
  keys and types, `LMGetKbdType`, and `UCKeyTranslate` over the layout data
  it hands out (a table of bitten's own: the ANSI key codes with Shift,
  Caps Lock and Control, return/tab/escape/arrows and function keys; not
  Apple's 'uchr' format). Carbon event handlers and hot keys are accepted
  and kept but never called, as no window server delivers events;
  `GetEventParameter` reports no parameter. `LSRegisterURL` succeeds and
  the `kLSQuarantine...` keys exist.
- `tests/c/carbon`: the input source and its properties, key translation
  with modifiers, handlers and hot keys.
- Target app window (total `^MISSING`): 2,999 -> 2,976 (all 18 Carbon and
  5 CoreServices imports). On main the run stops before it gets here, at
  `Unicode.Scalar.Properties` (standard library, in progress elsewhere).

## 2026-11-26: Unicode properties, ManagedBuffer, hash/map tables, appearance

- stdlib: `Unicode.Scalar.Properties` (general category, alphabetic, case,
  white space, emoji, math, numeric type and value), `Unicode.GeneralCategory`,
  `Unicode.NumericType`, and Character's `isLetter`, `isNumber`,
  `isWhitespace`, `isUppercase`, `wholeNumberValue`, `hexDigitValue` and
  friends, from three new tables `tools/gen-unicode.py` derives from the UCD
  (General_Category; a byte of binary properties; numeric type and value).
  `ManagedBuffer` (Apple's fixed layout), `Unicode.Scalar(Int)`, public
  `_precondition`/`_preconditionFailure`/`_debugPrecondition`,
  `withoutActuallyEscaping`.
- Foundation: `NSHashTable`, `NSMapTable`, `NSPointerFunctions` (strong or
  weak members, equality or identity).
- AppKit: `NSAppearance` (light; `BITTEN_APPEARANCE=dark` for dark), and
  `appearance`/`effectiveAppearance` on NSApplication, NSWindow and NSView.
- Runtime: a symbolic type reference to a stubbed descriptor now names the
  missing descriptor instead of returning nil to the program.
- Target app window (total `^MISSING`): 2,976 -> 2,935. It runs past Carbon
  and Unicode to Foundation's `NSObject.KeyValueObservingPublisher`.

## 2026-11-26: run loops, timers, Foundation's Combine publishers

- Foundation: `NSRunLoop` (the main loop waits on and drains the main
  dispatch queue through `_dispatch_get_main_queue_port_4CF` /
  `_dispatch_main_queue_callback_4CF`; other threads get a queue each) and
  `NSTimer` (dispatch timer sources). `-[NSNotification initWithName:...]`.
- Foundation's Swift overlay now imports Combine (built below Foundation):
  `NotificationCenter.Publisher`, `NSObject.KeyValueObservingPublisher`
  (initial value only; no KVO yet), `Timer.publish`/`TimerPublisher`,
  `RunLoop: Scheduler`, and the `Notification` value type.
- Headers match Apple's Swift view: NS_TYPED_EXTENSIBLE_ENUM and friends
  (`NSNotification.Name`, `RunLoop.Mode` are newtype structs); NSData,
  NSDate and NSNotification bridge to Data, Date and Notification; Swift
  names without the NS prefix (`RunLoop`, `Timer`, `Bundle`, `UserDefaults`,
  `FileManager`, `OperationQueue`, ...); `NSObject.h` is nonnull by default.
- stdlib: `_SwiftNewtypeWrapper` (hashing, AnyHashable and bridging for
  those newtypes; without it their witness tables had holes).
  Foundation: `AnyHashable: _ObjectiveCBridgeable` (needed to lower
  `[AnyHashable: Any]` signatures; the compiler crashed without it).
- Combine: `Scheduler` convenience overloads; `autoconnect()` keeps its
  connection alive through the downstream subscription.
- ObjC runtime: a class that declares no protocols conforms to one whose
  required methods it implements (runtime-made classes such as
  `__NSCFString` now pass `as NSCopying`).
- Target app window (total `^MISSING`): 2,935 -> 2,906. It now stops at the
  standard library's sort helper `_minimumMergeRunLength`.

## 2026-11-26: dispatch classes built at start-up (PR: dispatch-eager)

- The six dispatch classes Swift code names by symbol
  (`swift_classes.c`) were built lazily, with the first object of their
  kind; a program that messaged `OS_dispatch_source` (or read its metadata)
  before creating a source read zeroed storage and crashed. They are now
  built in a constructor (priority 110), after the Objective-C runtime and
  dispatch's root classes, before any image loads.
- `tests/swiftlib/dispatch` asks for the class names before any source or
  data object exists.

## 2026-11-26: CoreGraphics, the C core (PR: coregraphics)

- A software rasterizer and the CG object types, in mrun
  (`src/frameworks/coregraphics`): color spaces (device and named RGB and
  gray), colors and gradients; paths (every construction call, arcs,
  rounded rects, bounding boxes, hit testing, apply, stroked copies);
  data providers and images (any 8-bit RGB, gray or alpha-only layout in
  either byte order, masks, sub-images); bitmap contexts over the same
  layouts; the graphics state stack, CTM, colors, line style and dashes;
  fill, even-odd fill, stroke (caps, joins, miter limit), clear, clipping
  to paths, rects and image masks; images (bilinear or nearest, tiled);
  linear and radial gradients; transparency layers. Text state is kept
  for CoreText. Window lists are empty and CGEvents hold values (no window
  server).
- The rasterizer: polygons scanned row by row at four sample heights with
  exact horizontal coverage, the nonzero or even-odd rule, a coverage clip
  mask, premultiplied blending (normal, copy, clear; other blend modes and
  shadows are not drawn yet). Strokes are outlined in user space (so a
  scaled CTM scales the pen) and filled.
- CG types are CF objects (new CF type ids, bridged as `__NSCFCG...`).
- `sdk/include/CoreGraphics`: CGBase, CGColorSpace (with CGColor and
  CGGradient), CGPath, CGImage, CGContext, CGWindow, for Objective-C and
  Swift.
- `tests/c/cg`: pixels after fills, antialiased edges, blending, clips,
  strokes, dashes, even-odd, ellipses, the CTM, gradients, images and
  their round trip, transparency layers, BGRA and gray contexts, paths.
- Target app window (total `^MISSING`): 2,906 -> 2,814 (92 of 113
  CoreGraphics imports; the rest are Swift overlay methods).

## 2026-11-26: Mirror, lazy sequences, random numbers, errors, KVO

- stdlib: `Mirror` (stored properties of structs, classes and tuples
  through new runtime reflection entry points in reflection.c;
  CustomReflectable; collections describe themselves), `AnyCollection`,
  `AnyIndex`, `AnyIterator`, `KeyValuePairs`; lazy sequences
  (`LazySequence`, `LazyMapSequence`, `LazyFilterSequence`),
  `FlattenSequence` (`joined()`), `ReversedCollection` (`reversed()`), all
  with Apple's frozen layouts; `RandomNumberGenerator`,
  `SystemRandomNumberGenerator`, `random(in:)`, `shuffle`,
  `randomElement`; the collection cast intrinsics (`_arrayForceCast`,
  `_dictionaryUpCast`, ...; the compiler crashed without them);
  `ManagedBufferPointer`; `_HasContiguousBytes`; `Error` with Apple's four
  requirements (`_domain`, `_getEmbeddedNSError`); `utf8CString`,
  `String.Index(utf16Offset:in:)`, `Hasher.combine(bytes:)`; sort's
  `_minimumMergeRunLength`; printing shows structs as `Point(x: 1, y: 2)`
  and metatypes as the type they name.
- Runtime: casts to and from `AnyHashable` and from Objective-C objects to
  bridged Swift values; `any Error` conforms to Error (self-conformance);
  NSError's Error conformance for Objective-C errors;
  `_swiftImmortalRefCount`, `_swift_stdlib_bridgeErrorToNSError`,
  `_swift_stdlib_operatingSystemVersion`.
- Foundation: `LocalizedError`, `CustomNSError`, `RecoverableError`,
  `CocoaError`, `POSIXError`, `URLError` and `Error.localizedDescription`
  (Foundation is now built for macOS 14, as POSIXErrorCode needs); key-value
  coding and observing (manual will/didChange, KVC setters, NSUserDefaults
  announces its keys); NSComparisonMethods; lossy `dataUsingEncoding:`.
- Tests: `tests/swiftlib/reflection`, KVO in `tests/foundation/operations`.
- Target app window (total `^MISSING`): 2,814 -> 2692. It now stops at
  SystemConfiguration's `SCDynamicStoreCopyComputerName`.

## 2026-11-26: SystemConfiguration names (PR: sysconfig)

- `src/frameworks/systemconfiguration`: `SCDynamicStoreCopyComputerName`
  (the host's name), `SCDynamicStoreCopyLocalHostName` (up to the first
  dot) and `SCDynamicStoreCopyConsoleUser` (the user the program runs as).
  The target app's run stopped at the first of these; it now goes on to
  `URLResourceValues` (Foundation).
- `tests/c/sysconfig`.
- Target app window (total `^MISSING`): 2,692 -> 2,690.

## 2026-11-26: the display: windows in a browser (PR: display)

- `src/frameworks/display`: a window server in mrun with no window system
  underneath. AppKit presents each window's bitmap
  (`bitten_display_present(id, pixels, width, height, row_bytes,
  bitmap_info, x, y, title)`, any 8-bit RGB layout a bitmap context uses)
  and closes it (`bitten_display_close`); a small HTTP server serves a
  page that draws the windows on canvases over a WebSocket (handshake
  with CommonCrypto's SHA-1) and sends input back, which AppKit takes with
  `bitten_display_next_event` (mouse down/up/moved/dragged, scroll, key
  down/up with Mac virtual key codes, characters and
  NSEventModifierFlags, close and resize requests) or waits for on
  `bitten_display_event_fd`. Port `BITTEN_DISPLAY_PORT` (7681; 0 picks
  one), loopback only unless `BITTEN_DISPLAY_PUBLIC`.
  `bitten_display_listen(port)` starts it explicitly.
- `page.html` is the page; `tools/gen-display-page.py` turns it into
  `page.h`.
- DECISIONS: windows are shown in a browser.
- `tests/c/display`: a window drawn with CoreGraphics and presented, the
  page fetched, the WebSocket handshake (RFC 6455's sample key), the
  frame's header and pixels, an input event with non-ASCII characters
  coming back, and the close message.

## 2026-11-26: URLComponents, resource values, NSError round trips

- Foundation: `URLComponents` (own RFC 3986 parser; decoded and
  percent-encoded parts, query items, assembly), `URLQueryItem`,
  `URLResourceValues` with `URL.resourceValues(forKeys:)` /
  `setResourceValues` (stat(2): kinds, sizes, dates, permissions, packages,
  volume capacity), and the `URLResourceKey` constants.
- Runtime: an NSError cast to a Swift error type that bridges from it
  (`error as? CocoaError`, `catch CocoaError.fileReadNoSuchFile`) goes
  through `_ObjectiveCBridgeableError.init?(_bridgedNSError:)`; the compiler
  stores a thrown CocoaError as its NSError, so this is how it comes back.
- Target app window (total `^MISSING`): 2,690 -> 2,632. It now stops at
  `AsyncStream` in `_Concurrency`.

## 2026-11-26: async sequences, streams, task groups

- `_Concurrency`: `AsyncSequence` and `AsyncIteratorProtocol` with Apple's
  requirements (typed-throws `next(isolation:)`, `Failure`), `contains`,
  `first(where:)`, `reduce`, `allSatisfy`, `dropFirst`
  (`AsyncDropFirstSequence`); `AsyncStream` and `AsyncThrowingStream`
  (buffering policies, termination handlers, cancellation, `makeStream`,
  `unfolding:`); `TaskGroup`, `ThrowingTaskGroup`, `DiscardingTaskGroup`
  (frozen over the runtime's group) and `withTaskGroup`,
  `withThrowingTaskGroup`, `withDiscardingTaskGroup`; `Clock.continuous` /
  `.suspending`; `CheckedContinuation(continuation:function:)`.
- Runtime: a child added with "add pending unconditionally" now counts as
  pending (task groups saw no children before).
- Foundation: `NSHost` (`Host`).
- Tests: streams and groups in `tests/swiftlib/async`.
- Target app window (total `^MISSING`): 2,632 -> 2,537. It now stops at
  UserNotifications' `UNNotificationCategory`.

## 2026-11-26: UserNotifications (PR: usernotifications)

- `frameworks/UserNotifications` (Objective-C over Foundation, built like
  AppKit) and `sdk/include/UserNotifications`: the notification center
  (`currentNotificationCenter`, authorization, settings, categories,
  adding, listing and removing pending and delivered notifications, badge
  count, the delegate), content and mutable content, sounds, attachments,
  requests, time-interval, calendar and push triggers, actions,
  categories, settings, responses. There is no notification server:
  authorization is granted, a delivered notification is written to
  standard error and kept, time-interval triggers fire, the delegate hears
  of each delivery on the main queue.
- `tests/usernotifications` (new test directory, run by `make check`).
- The target app's run stopped at `+[UNNotificationCategory self]`; it now
  goes on to `+[NSWorkspace sharedWorkspace]` (AppKit).
- Target app window (total `^MISSING`): 2,536 -> 2,526.

## 2026-11-26: windows on the display, events in

- AppKit draws: `NSGraphicsContext` over a CGContext (current per thread,
  flipped or not), `NSColor` `set`/`setFill`/`setStroke`/`CGColor`,
  `NSRectFill`, `NSFrameRect`, `NSEraseRect`, and `NSBezierPath` over
  CGPath (rects, ovals, rounded rects, arcs, curves, fill, stroke, clip).
- A window draws its view tree into a bitmap CGContext (frames, bounds,
  clipping, flipped views inside unflipped ones and the reverse) and hands
  it to the display (`bitten_display_present`, from #79), which shows it in
  the browser; `setNeedsDisplay:` redraws on the next turn of the main
  queue; ordering out and closing remove it.
- Events: the display's events become NSEvents (mouse, drag, scroll, keys,
  click counts, modifier flags) delivered as AppKit does: the window
  hit-tests a mouse-down, keeps the view for the drags and mouse-up, makes
  it first responder; keys go to the first responder; close and resize
  requests act like the title bar's controls (`performClose:`,
  `windowShouldClose:`).
- Test: `tests/appkit/drawing` (pixels of a drawn window; event routing).
- Target app window (total `^MISSING`): 2,526 (unchanged; this is behaviour,
  not imports). It stops at `+[NSWorkspace sharedWorkspace]`.

## 2026-11-26: NSWorkspace

- AppKit: `NSWorkspace` (its own notification centre; opening URLs and
  files is reported on stderr and handed to `$BITTEN_OPEN` when set; the
  app itself as the frontmost and only running application; packages;
  recycling into ~/.Trash; accessibility display settings) and
  `NSRunningApplication` (`currentApplication` from the main bundle).
- Target app window (total `^MISSING`): 2,526 (unchanged). It now gets to
  SwiftUI (`KeyEquivalent`): 1,668 of its remaining imports are SwiftUI.

## 2026-11-26: SwiftUI view graph and layout

- SwiftUI now has Apple's protocol shapes for `View` (`_makeView`,
  `_makeViewList`, `_viewListCount` before `body`) and `ViewModifier`, with
  the default implementations programs reference by symbol. `_GraphValue`,
  `_ViewInputs`, `_ViewOutputs` and the rest carry our engine: each view
  becomes a render node (size for a proposal, place, draw into a CGContext,
  hit testing), and state lives in storage keyed by structural position.
- Layout (`Layout.swift`): alignments (`AlignmentID`, `Alignment`,
  Horizontal/VerticalAlignment), edges and insets, `ModifiedContent`,
  `_VariadicView.Tree` with Apple's frozen `_VStackLayout`, `_HStackLayout`
  and `_ZStackLayout`, `VStack`/`HStack`/`ZStack`, `Spacer`, padding
  (`_PaddingLayout`) and frames (`_FrameLayout`, `_FlexFrameLayout`).
- `Environment` (frozen, as Apple's), `EnvironmentValues`,
  `ProposedViewSize`, `Animatable` and its data.
- `@State`, `@StateObject`, `@ObservedObject` and lazy state find their
  storage when the view joins the graph; observed objects and
  `@Observable` reads rebuild the host.
- `NSHostingView` builds, lays out and draws the tree, and routes clicks to
  tappable nodes; `NSHostingController` loads one.
- AppKit: `NSViewController` (view loading, appearance callbacks, child
  controllers), `NSWindowController`, `NSWindow.contentViewController`;
  responder event methods get their Swift names (`mouseDown(with:)`).
- Foundation: `-indexOfObjectIdenticalTo:`, `-removeObjectIdenticalTo:`.
- SwiftUI builds for macOS 14 (CGFloat lives in the CoreFoundation overlay
  there).
- Target app window (total `^MISSING`): 2,526 -> 2,395.

## 2026-11-26: CoreText and CFAttributedString (PR: coretext)

- `src/frameworks/coretext`: a TrueType reader (head, hhea, maxp, hmtx,
  cmap 4 and 12, loca, glyf with composite glyphs, OS/2, post, name;
  collections; not CFF), the installed fonts (`BITTEN_FONT_PATH`, or
  /usr/share/fonts, /usr/local/share/fonts, ~/.fonts, plus files
  registered with CTFontManager) with Apple's names mapped to open
  families (the system font, Helvetica, SF -> Noto Sans or DejaVu Sans;
  Menlo, Monaco, SF Mono -> DejaVu Sans Mono; Times, New York -> DejaVu
  Serif; weights and slants from the name), CTFont (metrics, traits,
  names, glyphs, advances, bounding rects, outlines as CGPaths,
  CTFontDrawGlyphs, symbolic-trait and attribute copies, fonts for
  strings, cascade lists, tables), CTFontDescriptor, CTFontCollection,
  CTFontManager, CTLine and CTRun (runs by font and color with fallback
  faces for missing characters, typographic and glyph bounds, hit
  testing, drawing through the context's text matrix and position), and
  the attribute keys. NSFont and NSColor values work too (by -fontName,
  -pointSize and -CGColor). No shaping beyond one glyph per character:
  no ligatures, kerning tables or bidirectional text yet.
- `src/frameworks/corefoundation/attributed.c`: CFAttributedString and
  its mutable form.
- `sdk/include/CoreText` and a `CoreText` Clang module; CFAttributedString
  in the CoreFoundation header.
- Dockerfile: fonts-dejavu-core (test image), fonts-dejavu-core and
  fonts-noto-core (runtime image).
- `tests/c/coretext`: metrics, traits, glyphs, advances, outlines, lines,
  runs, positions, hit testing, fallback, a glyph drawn and checked
  pixel by pixel, attributed-string ranges and editing.
- Target app window (total `^MISSING`): 2,395 -> 2,318 (all 74 CoreText
  imports and 3 CFAttributedString ones).

## 2026-11-26: SwiftUI shapes, colours, text, images, buttons

- Shapes (`Shapes.swift`): `Path` (Apple's frozen storage; over CGPath),
  `Shape` and `ShapeStyle` with Apple's requirement lists, `_ShapeView`,
  `Rectangle`, `RoundedRectangle`, `UnevenRoundedRectangle`, `Circle`,
  `Ellipse`, `Capsule`, `AnyShape`, fills and strokes; the foreground,
  background, tint, hierarchical, opacity and type-erased styles; `Angle`,
  `UnitPoint`, `FillStyle`, `StrokeStyle`.
- Views (`Views.swift`): `Color` (frozen; RGB, HSB, NSColor, named and
  dynamic colours, `Resolved`, mixing), `Gradient`, `Font` (text styles at
  macOS sizes, weights, designs), `Text` (Apple's frozen storage and
  modifiers, localized keys with interpolation, concatenation), measured
  and drawn with CoreText, word-wrapped; `Image` (CGImage drawing; symbol
  placeholders), `KeyEquivalent`, `EventModifiers`, `KeyboardShortcut`,
  `Button` with the button styles.
- Environment modifiers with Apple's frozen types
  (`_EnvironmentKeyWritingModifier`, `_ForegroundStyleModifier`,
  `_BackgroundModifier`, `_OverlayModifier`, ...): `environment`, `font`,
  `foregroundStyle`, `tint`, `background`, `overlay`, `disabled`, ...
- `NSHostingView` centres the root view at the size it asks for.
- Runtime: opaque result types (`some View`) resolve from names that give
  only the outer generic arguments (the descriptor's signature has a level
  of its own for the opaque types).
- stdlib: `stride(from:to:by:)`, `stride(from:through:by:)`.
- `_Concurrency`: `MainActor.assumeIsolated`. AppKit: `NSColor.cgColor`
  and `colorWithCGColor:` in the header.
- Build: Swift objects are touched after compiling (swiftc leaves an
  unchanged object as it was, which made make rebuild everything each run).
- Test: `tests/swiftlib/swiftui` (stacks, spacers, padding, frames, shapes,
  backgrounds and text drawn into a bitmap; @State through a click).
- Target app window (total `^MISSING`): 2,318 -> 1,950.

## 2026-11-26: QuartzCore (PR: quartzcore)

- `QuartzCore.framework` (Objective-C over Foundation, CoreGraphics and
  CoreText): `CALayer` with geometry (frame, bounds, position, anchor point,
  transforms), the sublayer tree, coordinate conversion and hit testing,
  layout and display passes that ask the delegate. `-renderInContext:`
  draws a tree: background with corner radius, image contents with
  gravity, the layer's own drawing, sublayers by `zPosition` under
  `masksToBounds`, border, opacity as a transparency layer.
- `CAShapeLayer` (fill rule, stroke, caps, joins, dashes), `CAGradientLayer`
  (axial and radial), `CATextLayer` (one line through CoreText),
  `CAMetalLayer` (no device, no drawables: there is no GPU).
- Animations: `CABasicAnimation`, `CAKeyframeAnimation`,
  `CASpringAnimation` (perceptual duration, bounce, settling time),
  `CATransition`, `CAAnimationGroup`, `CAMediaTimingFunction`. Nothing is
  interpolated: an added animation reports its start and, after its
  duration, a finished stop to its delegate.
- `CATransaction` nests per thread; the outermost commit runs the
  completion block on the main queue. `CADisplayLink` ticks at 60 Hz (or
  its preferred rate) on the run loop it is added to; AppKit can hand one
  out with `+_bn_displayLinkWithTarget:selector:`.
- `CATransform3D` functions, `CAFrameRateRange`, `CACurrentMediaTime`, the
  `kCA*` constants with Apple's values; `NSValue` holds a transform.
- `libswiftQuartzCore`: `CAFrameRateRange(minimum:maximum:preferred:)` and
  its optional `preferred`, `CATransform3D` bridging to `NSValue`. Built
  after Foundation's Swift module, so not in `overlays/`.
- Test: `tests/quartzcore/layers`.
- Target app window (total `^MISSING`): 1,950 -> 1,899.

## 2026-11-26: Metal (PR: metal)

- `Metal.framework` (Objective-C over Foundation). There is no GPU:
  `MTLCreateSystemDefaultDevice` returns nil and `MTLCopyAllDevices` an
  empty array, so programs take their software path.
- The descriptors hold their values and copy deeply:
  `MTLTextureDescriptor` (with `texture2DDescriptorWithPixelFormat:...`,
  which counts mipmap levels), `MTLRenderPassDescriptor` (colour, depth
  and stencil attachments), `MTLRenderPipelineDescriptor` (colour
  attachments with blending, `-reset`), `MTLFunctionConstantValues`.
- Test: `tests/metal/descriptors`.
- Target app window (total `^MISSING`): 1,899 -> 1,894.

## 2026-11-26: CoreGraphics' Swift API (PR: cg-overlay)

- The CoreGraphics overlay grows Apple's Swift API: `CGPathFillRule`;
  `Equatable` for `CGPoint`, `CGSize`, `CGRect`, `CGAffineTransform`;
  `init?(dictionaryRepresentation:)` and `dictionaryRepresentation` for
  points, sizes and rectangles; `CGMutablePath`'s `move(to:)`, `addLine`,
  `addCurve`, `addQuadCurve`, `addRect`, `addRoundedRect`, `addEllipse`,
  both `addArc`s and `addPath` (each with `transform:`); `CGPath.union`
  (both outlines in one path: no path boolean operations yet);
  `CGContext`'s `fillPath(using:)`, `clip(using:)`, `draw(_:in:byTiling:)`,
  `setLineDash(phase:lengths:)` and `textPosition`.
- The overlay builds for macOS 14 (`OVERLAY_MACOS_<name>` in the
  Makefile): it uses `CGFloat`, which older targets see in CoreGraphics.
- `CoreGraphics.framework` now exists as an image: empty, re-exporting
  the overlay, because current macOS keeps the Swift API in the framework
  and programs bind it there. The C API stays in the loader's registry.
- C: `CGRect/CGPoint/CGSize` `CreateDictionaryRepresentation` and
  `MakeWithDictionaryRepresentation`.
- Test: `tests/swiftlib/coregraphics`.
- Target app window (total `^MISSING`): 1,894 -> 1,873.

## 2026-11-26: UniformTypeIdentifiers (PR: uttype)

- `libswiftUniformTypeIdentifiers`: `UTType` over a table of about ninety
  system types (identifier, supertypes, filename extensions, MIME types):
  `conforms(to:)`, `isSubtype`/`isSupertype`, `supertypes`, `tags`,
  lookup by identifier, extension or MIME type, dynamic types for unknown
  tags (conforming to the type asked for), `exportedAs`/`importedAs`
  declarations, `Codable`, the static types (`.png`, `.folder`,
  `.applicationBundle`, `.osaScript`...). `URLResourceValues.contentType`
  and `URL.appendingPathComponent(_:conformingTo:)`.
- Build: Swift libraries that need Foundation's Swift API (QuartzCore's
  overlay, this one) share one rule, `LATE_SWIFT`, built after Foundation.
- Not yet: `NSItemProvider.loadFileRepresentation(for:...)` (Foundation has
  no `NSItemProvider`).
- Test: `tests/swiftlib/uttype`.
- Target app window (total `^MISSING`): 1,873 -> 1,852.
## 2026-11-26: SwiftUI protocols; Foundation literals, IndexSet, KVO, run loop observers; AppKit windows

- SwiftUI (`Protocols.swift`), with Apple's requirement lists and default
  implementations: `PreferenceKey` (preferences flow up the node tree;
  `preference`, `onPreferenceChange`), `Layout` (custom layouts, `AnyLayout`,
  the stack layouts as layouts), `NSViewRepresentable` and
  `NSViewControllerRepresentable` (the AppKit view kept across rebuilds and
  placed as a subview of the hosting view), `Commands` (`CommandGroup`,
  `CommandMenu`, placements; menus built from the content's buttons),
  `ToolbarContent` (`ToolbarItem`, `ToolbarItemGroup`, the builder), the
  label, labeled-content and progress styles, `FocusedValueKey`; `Divider`.
- Foundation: literals for `NSString`, `NSNumber`, `NSArray`, `NSSet`,
  `NSDictionary`; `NSFastEnumerationIterator` (NSArray, NSSet and
  NSDictionary as sequences); `NSNumber(value:)`; `IndexSet`; Swift KVO
  (`observe(_:options:changeHandler:)`, `NSKeyValueObservation`); delayed
  and main-thread performs, `cancelPreviousPerformRequests`;
  NSGeometry (zero constants, rectangle and range arithmetic, string forms,
  NSValue geometry); URL reachability checks; more NSError keys.
- CoreFoundation: run loops over the main queue (`CFRunLoopGetMain`,
  observers that see each turn; NSApplication now runs the main run loop),
  bundle keys, and the constant literal objects newer clang emits
  (`NSConstantArray`, `NSConstantDictionary`, `NSConstant*Number`), resolved
  to CF objects on first use like constant strings.
- AppKit: the rest of NSWindow's state (tabbing, titlebar, level,
  collection behaviour, size limits, frame autosave, sheets, child windows,
  zoom and miniaturize, screen conversions), `charactersByApplyingModifiers:`
  on the US layout.
- stdlib: `AnyKeyPath._kvcKeyPathString`; `AutoreleasingUnsafeMutablePointer`
  subscript and conversions.
- The target app now starts through Sparkle's updater setup and reaches
  SwiftUI's scenes (`Scene.commands`).
- Target app window (total `^MISSING`): 1,873 -> 1,650.

## 2026-11-26: IOKit; Security's code signing, authorization, transforms (PR: iokit-security)

- IOKit (`src/frameworks/iokit`): a registry of one service,
  `IOPlatformExpertDevice`, whose `IOPlatformUUID` comes from
  /etc/machine-id; matching by class or name, iterators, `FromPath`,
  properties. Power sources from /sys/class/power_supply (each battery
  with capacity and charging state; AC or battery power), power
  assertions that are counted and prevent nothing.
- Security (`security/codesign.c`): static code objects (unsigned: empty
  signing information, no designated requirement), authorizations whose
  rights are all denied, transform groups that build but fail closed on
  execute (`errSecUnimplemented`, as `SecItemImport` does), access control
  objects, the transform, digest, code-info and accessibility constants.
- CoreFoundation: room for 40 CF types (three new Security ones).
- Test: `tests/c/iokit_security`.
- Target app window (total `^MISSING`): 1,629 -> 1,595.

## 2026-11-26: ImageIO (PNG), Accelerate, ServiceManagement (PR: smallfw)

- PNG decoding (`coregraphics/png.c`): every colour type and bit depth,
  palettes, tRNS, the five filters, Adam7; to premultiplied RGBA.
- ImageIO (`coregraphics/imagesource.c`): `CGImageSource` from data, a
  data provider or a URL; type by signature (PNG, JPEG, GIF, TIFF, BMP,
  ICO, ICNS, WebP, HEIC), count, status, images, thumbnails (the full
  image), pixel-size properties. Only PNG decodes. Also
  `CGImageCreateWithPNGDataProvider`.
- Accelerate (`src/frameworks/accelerate`): vDSP's FFT setup and real
  FFT (`vDSP_fft_zrip`, Apple's packing and 2x / 2N scaling),
  `ctoz`/`ztoc`, `vsmul`, `vadd`, `vmul`, `zvabs`, `zvmags`, `maxv`,
  `meanv`, `rmsqv`; vImage's RGB888 to RGBA8888 and (un)premultiply.
- ServiceManagement: there is no launchd; `SMJobSubmit`, `SMJobRemove`,
  `SMJobBless` and `SMLoginItemSetEnabled` fail with errors saying so.
- Test: `tests/c/imageio_accelerate`.
- Target app window (total `^MISSING`): 1,595 -> 1,582.

## 2026-11-26: LocalizedStringResource and String.LocalizationValue (PR: localized)

- Foundation (`swift/LocalizedStringResource.swift`, agreed with the
  Foundation side): `String.LocalizationValue` with its interpolation
  (strings, `_FormatSpecifiable` numbers with or without a specifier,
  placeholders, objects); keys are the literal with format specifiers,
  as Apple builds them, so they match a program's .strings tables.
  `LocalizedStringResource` (key, default, table, locale, bundle as
  main, a class's or a URL's), `CustomLocalizedStringResourceConvertible`,
  `String(localized:)` in its three forms. Resolving looks the key up in
  the table and puts the arguments into the localized format, positional
  ones ("%2$lld") included.
- `_FormatSpecifiable` and its conformances move from SwiftUI to
  Foundation, where Apple keeps them (the app binds them there).
- Not yet: `AttributedString(localized:)` and the `AttributedString`
  interpolation (Foundation has no AttributedString).
- Test: `tests/swiftlib/localized`.
- Target app window (total `^MISSING`): 1,582 -> 1,557.

## 2026-11-26: AppIntents (PR: appintents-fw)

- `AppIntents.framework` (Swift, macOS 14, over Foundation and
  UniformTypeIdentifiers) with Apple's shapes, so the program's intents,
  entities, queries and shortcuts bind: `AppIntent` (title, description,
  `openAppWhenRun`, `isDiscoverable`, `authenticationPolicy`, parameter
  summary, `perform()`), `AppEntity`/`AppValue`, `EntityQuery`,
  `EnumerableEntityQuery`, `EntityStringQuery`, `DynamicOptionsProvider`
  with the defaults Apple supplies; `@Parameter` (`IntentParameter`, with
  Bool, String, file and entity initialisers) and `@Property`
  (`EntityProperty`) holding values; display and type representations,
  descriptions, dialogs; results (`.result()`, `.result(value:)`);
  parameter summaries with key paths and `When` conditions; app shortcuts,
  phrases and their builders; String, Bool, Int, Double, Date, URL,
  Optional, Array and `IntentFile` as intent values.
- Nothing runs intents: there is no Shortcuts or intent service here.
- Build: a Swift framework can link the late Swift libraries
  (`SWIFT_FW_EXTRA_<name>`).
- Test: `tests/swiftlib/appintents` (an entity and its queries, an intent
  with defaults and a summary, performed; shortcuts).
- Target app window (total `^MISSING`): 1,557 -> 1,384.

## 2026-11-26: SwiftUI scenes, modifiers, environment; runtime fixes that get the target app into its views

- SwiftUI scenes: `commands`, `defaultSize`, `windowResizability`,
  `windowStyle` and the other scene modifiers, applied when the host opens
  windows; `openWindow`, `dismissWindow`, `openSettings`; window groups for
  presented values; the main menu built from the app's commands (standard
  menus with the command groups placed in them, `CommandMenu`s before
  Window).
- SwiftUI modifiers with Apple's frozen modifier types (`Effects.swift`):
  offset, opacity, scale, rotation, shadow, blur, clip, fixed size, aspect
  ratio, position, alignment guides, hit testing, appear/disappear (tracked
  per rebuild), tasks, traits (layout priority, z index, tags), `id`,
  `onChange`, animation and transaction (changes land at once), transitions,
  insettable shapes, trim and stroke shapes.
- Environment: `@Observable` objects (`.environment(object)`,
  `@Environment(Model.self)`), and the values programs read (control size,
  locale, layout direction, display scale, dismiss, openURL, undo manager,
  ...). `LazyState` and `LocalizedStringKey` keep Apple's frozen layouts
  (programs write `LazyState`'s storage and receive the key in registers);
  `TupleToolbarContent`/`TupleCommandContent` under Apple's names.
- AppKit: menus with key equivalents (`performKeyEquivalent:`, command
  shortcuts through the main menu), `sendAction:to:from:` along the
  responder chain, the rest of NSApplication (hide/unhide, modal sessions,
  presentation options, about panel to stderr), Swift names for the window
  and application enums (`NSWindow.StyleMask`, ...), `MIN`/`MAX`.
- Foundation: `NSUndoManager` (groups, undo/redo, target and block
  registration) and `UndoManager.registerUndo(withTarget:handler:)`;
  modal and event-tracking run loop modes; Foundation re-exports Dispatch.
- Runtime: the `A_` substitution (number 26) in mangled names; witness
  tables always hold every requirement of the protocol (the app's patterns
  can be empty: the table was a zero-byte allocation); a demangle dump of
  failing names (`BITTEN_DEMANGLE_DUMP`).
- `_Concurrency`: clock instants are resilient, as Apple's (programs pass
  them indirectly; a frozen one overflowed `Duration` arithmetic).
- The target app now starts, builds its scenes and gets into its views
  (`FocusState`).
- Target app window (total `^MISSING`): 1,384 -> 1,068.

## 2026-11-26: CoreImage, AVFAudio, ScreenCaptureKit, CoreAudio, Accessibility, SecureEnclave (PR: media-fw)

- `CoreImage.framework`: CIImage (CGImage pixels at an extent, or an
  infinite solid colour; crop, transform, filters, compositing), CIColor,
  CIContext (`createCGImage:fromRect:`, drawing into a CGContext), and
  CIFilter with CIColorMonochrome, CIColorInvert, CISepiaTone,
  CIColorControls, CISourceOverCompositing, CIConstantColorGenerator (other
  names give nil). CPU only.
- `AVFAudio.framework`: formats (standard deinterleaved float32 and the
  common ones), PCM buffers with their buffer lists, nodes, and an engine
  that, without an audio device, pulls its source nodes every 10 ms in
  real time and drops the samples.
- `ScreenCaptureKit.framework`: no shareable windows, displays or
  applications; screenshots fail with SCStreamErrorUserDeclined.
- `libswiftCoreAudio` with the CoreAudio types: `UnsafeMutableAudioBufferListPointer`.
- `Accessibility.framework`: notifications whose `post()` reaches no
  assistive technology.
- CryptoKit: SecureEnclave's initialisers, which throw (no enclave); the
  stub moves to its own file. SDK: `SecAccessControlRef`, `LAContext`.
- Build: `OBJC_FWS`, one rule for small Objective-C frameworks.
- Tests: `tests/media/media`, `tests/swiftlib/smallswift`.
- Target app window (total `^MISSING`): 1,068 -> 1,040.

## 2026-11-26: WebKit (PR: webkit)

- `WebKit.framework` without a browser engine, for Sparkle's release
  notes: `WKWebView` and the legacy `WebView` (AppKit views) take HTML and
  show its text (scripts, styles and the head dropped; blocks on their own
  lines; list items bulleted; entities decoded), drawn with CoreText, then
  tell their navigation or frame-load delegates the load finished. File
  URLs load; other URLs fail (NSURLErrorUnsupportedURL). User scripts and
  content rule lists (compiled from their JSON) are kept and do nothing;
  `evaluateJavaScript` fails. Configurations, preferences,
  `WebPreferences`, `WKContentRuleListStore`.
- Build: an `OBJC_FWS` framework can link more (`OBJC_FW_EXTRA_<name>`).
- Test: `tests/media/webkit`.
- Target app window (total `^MISSING`): 1,040 -> 1,033.

## 2026-11-26: libSystem odds, CoreFoundation over Foundation, Symbols, QuickLookUI (PR: odds)

- libSystem (`src/libsystem/extras.c`): `getifaddrs`/`freeifaddrs` in
  Darwin's layout (BSD sockaddrs, IFF_ bits, AF_LINK entries with the
  hardware address), `waitid` with Darwin's siginfo, `renamex_np` and
  `renameatx_np` (swap, exclusive), `mkpath_np`, `memset_s`, `errx`,
  `verrx`, `warnx`, `qos_class_main`, `notify_register_dispatch` (nothing
  is posted here), `__fpclassifyd`/`f` with Darwin's classes, `__exp10`.
- CoreFoundation (`corefoundation/bundle.c`): bundle info dictionaries
  (through NSPropertyListSerialization), executable architectures from
  Mach-O headers (thin and fat), `CFPreferences` app values (NSUserDefaults,
  suites for other ids), `CFCharacterSetCreateWithCharactersInRange`,
  IANA charset names and NSStringEncoding conversions.
- `Symbols.framework`: SymbolEffect and its kinds, variable colour and
  replace effects with their options, SymbolEffectOptions.
- `QuickLookUI.framework`: QLPreviewPanel, an empty NSPanel titled with
  the current item (there are no QuickLook generators).
- Tests: `tests/c/odds`, `tests/media/cfbridge`, `tests/swiftlib/smallswift`.
- Target app window (total `^MISSING`): 1,033 -> 1,005.
## 2026-11-26: SwiftUI containers and controls

- `Controls.swift`: `ForEach`, `Group` and `Section` (frozen, as Apple's),
  `List`, `ScrollView` (wheel scrolling, offsets kept across rebuilds),
  `ScrollViewReader`, `LazyVStack`/`LazyHStack`, `LazyVGrid` with
  `GridItem`s, `Grid`/`GridRow` (frozen trees) and the grid cell modifiers,
  `Label` and label styles, `LabeledContent`, `GroupBox`, `Form`,
  `ControlGroup`, `ContentUnavailableView`, `Toggle` (checkbox/switch),
  `Slider` (click and drag), `Stepper`, `Picker` (menu and segmented, by
  tag), `Menu`, `TextField` (keyboard input to the focused field, submit),
  `FocusState` and `focused`, `ProgressView`, `NavigationSplitView`,
  `GeometryReader`/`GeometryProxy`, `onGeometryChange`, `TimelineView`
  (periodic rebuilds), `Bindable`, `AppStorage` (user defaults),
  `Namespace`, `EquatableView`, `onReceive` (`SubscriptionView`).
- NSHostingView passes drags, the scroll wheel and keys to the tree.
- The app delegate of `NSApplicationDelegateAdaptor` is made at launch,
  not while the App value is initialized.
- ABI fixes found in the target app's code: `KeyEquivalent` is resilient
  (passed indirectly).
- Foundation: `UserDefaults.set(_:forKey:)`/`url(forKey:)` names; stdlib
  `abs`; NSResponder's `acceptsFirstResponder` is a property.
- Runtime: tuple elements are completed before their layout is taken.
- Target app window (total `^MISSING`): 1,033 -> 779.

## 2026-11-26: Regex: _StringProcessing and RegexBuilder (PR: regex)

- `libswift_StringProcessing`: Swift's `Regex` over a parsed tree and a
  backtracking matcher on Characters. Literals (the compiler's
  `Regex(_regexString:version:)`, delimiters stripped), `Regex(String)`
  (AnyRegexOutput) and `Regex(_:as:)`; escapes, `.`, classes with ranges,
  negation and POSIX names, `\d \w \s \h \v \b \B` and capitals, anchors,
  capturing, non-capturing and named groups, `(?i)`, alternation, greedy,
  lazy and possessive quantifiers. Matches build the compiler's Output
  (Substring, or the tuple of the match and its captures, optional ones
  nil when they did not take part); `@dynamicMemberLookup` for names.
  `firstMatch`, `wholeMatch`, `prefixMatch`, `ignoresCase`; collections'
  `contains`, `matches(of:)`, `ranges(of:)`, `split`, `replacing`;
  `CharacterClass`; `_RegexFactory` for RegexBuilder's inlined code.
- `libswiftRegexBuilder`: the builder, `Capture`, `One`, `OneOrMore`,
  `ZeroOrMore`, `Optionally`, `Repeat`, `makeFactory()`, and
  `split(separator: String)`.
- Test: `tests/swiftlib/regex`.
- Target app window (total `^MISSING`): 751 -> 727.

## 2026-11-26: Swift Charts (PR: charts)

- `Charts.framework` over SwiftUI: chart content (LineMark, PointMark,
  BarMark, AreaMark, RuleMark, ForEach, AnyChartContent, the builder with
  its parameter-pack BuilderTuple, conditionals) collects marks; `Chart`
  scales them linearly (numbers; categories in order; y from zero when
  the data allow) and draws them with SwiftUI shapes, one line per
  series, series coloured by `foregroundStyle(by:)` in Apple's order.
  `Plottable` for Double, Float, Int, String, Date; `PlottableValue`;
  `AnnotationPosition`; `chartXAxis`/`chartYAxis` (no axis lines are
  drawn) and axis labels beside the plot.
- SwiftUI gets `ForEach.init(_chartData:id:content:)` (in
  `frameworks/SwiftUI/ChartsSupport.swift`, announced): Charts builds
  ForEach with chart content, which the View inits do not allow.
- Not yet: the runtime does not instantiate generic types with parameter
  packs, so content with several marks in one builder (BuilderTuple) stops
  there; single-mark and ForEach charts draw.
- Test: `tests/swiftlib/charts` (a line chart and a styled series drawn
  into a bitmap, an axis label).
- Target app window (total `^MISSING`): 727 -> 703.

## 2026-11-26: C++ operator new and delete; CGFloat as a C vararg (PR: cxx-new)

- C++ runtime (`src/frameworks/cxx/new.c`): libc++abi's operator new and
  delete in their Darwin names, plain, array, sized, nothrow and aligned,
  over malloc; a failed allocation aborts (no C++ exceptions here).
- CoreFoundation overlay: `CGFloat: CVarArg` (passed as a Double), in a
  file of its own, under CoreGraphics' mangling like CGFloat's other
  conformances.
- Tests: `tests/c/odds` (operator new/delete), `tests/swiftlib/localized`
  (`String(format:)` with a CGFloat).
- Target app window (total `^MISSING`): 703 -> 700.

## 2026-11-26: SwiftUI presentations, gestures, toolbars; NSImage; ABI fixes from the target app

- `Presentation.swift`: alerts and confirmation dialogs (any button closes
  them), sheets and popovers (`dismiss` closes them), inspectors, file
  importers (`$BITTEN_PICK` stands in for the panel), tap/drag gestures
  (`onTapGesture`, `gesture`, `DragGesture.onChanged/onEnded`), key
  handlers (`onKeyPress`, `onExitCommand`, `onMoveCommand`), toolbars
  drawn above the content, `safeAreaInset`, accessibility modifiers
  (accepted, unused), and the hint modifiers (scrolling, list style,
  symbols, pointer, help) that keep the content as it is.
- AppKit: `NSImage` (from data, files and bundles through ImageIO; drawing
  handlers; lockFocus; SF Symbol placeholders), `NSImageRep`,
  `NSBitmapImageRep`, `NSImageSymbolConfiguration`.
- ABI, from the app's code: `Binding` is frozen (passed in registers),
  `Bindable` resilient; the App value's dynamic properties are installed
  once and kept; `swift_readAtKeyPath` is called without the value type,
  which now comes from the key path.
- Target app window (total `^MISSING`): 700 -> 454.

## 2026-11-26: JPEG (PR: jpeg)

- Baseline and extended sequential JPEG (`coregraphics/jpeg.c`): Huffman
  DCT, 8-bit grey or YCbCr with any chroma subsampling, restart
  intervals, Adobe RGB; to opaque RGBA. Image sources decode it after
  PNG; `CGImageCreateWithJPEGDataProvider`. Progressive, arithmetic and
  lossless files are recognised as JPEG but not decoded.
- Test: `tests/c/jpeg` (samples made with PIL: 4:4:4, 4:2:0, grey at
  odd sizes, a progressive file).
- Target app window (total `^MISSING`): 454 -> 454 (images the program
  loads at run time; no import changes).

## 2026-11-26: Parameter packs in the runtime (PR: packs)

- Swift runtime (`swift/packs.c`, taken over from the runtime side for
  this): generic contexts with packs (their pack shape header and
  descriptors; pack lengths at the start of the key arguments), metadata
  and witness-table packs moved to the heap and uniqued (tagged in the low
  bit, the length before the elements) before they key the metadata cache,
  `swift_allocateMetadataPack` and `swift_allocateWitnessTablePack`.
  `swift_getGenericMetadata` no longer stops on packs.
- Conformances: conditional requirements over packs (`where repeat each T:
  P`) are checked element by element and give a witness-table pack;
  conformance descriptors' conditional pack shape descriptors (flags bits
  24-31) are skipped, so their witness tables are found.
- Demangling: `QP` packs in mangled names (`Group<Pack{Int, String}>`),
  printing them; parameter lookup past the pack lengths.
- Charts: builders with several marks (BuilderTuple) now draw.
- Tests: `tests/swiftlib/packs`, `tests/swiftlib/charts` (three marks in
  one builder).
- Target app window (total `^MISSING`): 454 -> 454 (run-time support; the
  app now gets past the renderer error to NSPasteboard).

## 2026-11-26: FormatStyle and TimeZone (PR: formatstyle)

- Foundation (`swift/FormatStyle.swift`, taken over from the Foundation
  side): `FormatStyle`, `ParseStrategy`, `ParseableFormatStyle`; number
  styles (`IntegerFormatStyle`, `FloatingPointFormatStyle` and their
  `Percent`) with `NumberFormatStyleConfiguration`'s precision
  (fraction length, significant digits, integer length) and grouping, the
  locale's decimal and grouping separators (a table of common locales),
  parsing (`Double(_:format:lenient:)`), and as a regex component giving
  the value (`.localizedDouble(locale:)`); `ListFormatStyle` ("a, b, and
  c", or, narrow); `Date.FormatStyle`'s date and time styles in the local
  zone (en_US patterns); `Date.ISO8601FormatStyle` with every separator
  choice, fractional seconds and zones, formatting and parsing;
  `formatted()` on integers, floating point, dates and sequences.
- `swift/TimeZone.swift` (minimal, agreed): fixed-offset and named zones,
  the latter's transitions read from /usr/share/zoneinfo (TZif); current
  from TZ or /etc/localtime; offsets, DST, abbreviations.
- `_StringProcessing`: `Regex(_bittenPattern:transform:)`, a regex whose
  Output is made from the match.
- Not yet: NSListFormatter, NSISO8601DateFormatter, TimeZone bridging
  (Foundation's Objective-C side).
- Test: `tests/swiftlib/formatstyle`.
- Target app window (total `^MISSING`): 454 -> 394.
## Pasteboard, item providers, Canvas, and ABI fixes from the target app's code

- AppKit: NSPasteboard and NSPasteboardItem (typed pasteboard-type
  constants; the general pasteboard's text syncs with `$BITTEN_CLIPBOARD`).
  Foundation: NSItemProvider.
- SwiftUI: GraphicsContext and Canvas (fill, stroke, clip, text, layers,
  transforms, gradients, shadows), LinearGradient, Material, ScaledMetric,
  ImageRenderer, `Transaction.animation`, PreferredColorSchemeKey, more
  confirmation dialogs, spring and timing-curve animations.
- ABI, from the app's disassembly: `Animation` and `AnyTransition` are one
  reference wide (boxes); `GraphicsContext` is frozen around one storage
  reference, with resilient `Shading`/`Filter` and a frozen Int32 BlendMode;
  `BlendMode` and `RoundedCornerStyle` are resilient enums;
  `_IdentifiedViewTree` is an enum; LocalizedStringKey stays frozen.
- Mangling: Slider `label:` inits, NavigationSplitView and FocusState
  inits with method-level where clauses, unconstrained LabeledContent,
  distinct ButtonStyleConfiguration.Label and CurrentValueLabel.
- Runtime: accessor-function references inside an opaque type's underlying
  type get their generic arguments laid out from the flat list (they were
  called with NULL). `_availability_version_check` answers for macOS 15
  instead of "everything is available", which sent the app down
  `#available` branches into NULL weak imports.
- Target app window (total `^MISSING`): 394 -> 313.

## 2026-11-26: SIMD; Collection.popFirst (PR: simd)

- Standard library (`tools/gen-simd.py`, taken over from the stdlib side):
  `SIMDStorage`, `SIMDScalar`, `SIMD`, `SIMD2`...`SIMD64` and `SIMDMask`
  with Apple's frozen layouts: each scalar's `SIMDnStorage` is a
  `Builtin.Vec<n>x<T>` with Apple's alignment (the vector's size, at most
  16), SIMD3 stores in SIMD4's storage. So SIMD2<Float> is 8 bytes,
  aligned 8, and passes in registers as Apple's does. Element access,
  x/y/z/w, halves, arithmetic for floating point and integers, masks from
  `.==` `.<`..., `any`/`all`, sums, minimum and maximum, Codable,
  Hashable, descriptions.
- `Collection.popFirst()` where the collection is its own slice: the
  Codable code the compiler derives for payload-less enums calls it.
- Test: `tests/swiftlib/simd`.
- Target app window (total `^MISSING`): 313 -> 310.

## 2026-11-26: PhotosUI (PR: photosui)

- `PhotosUI.framework`, Objective-C and Swift in one framework like
  Foundation: `PHPickerViewController` (an AppKit view controller) with
  its Swift initialiser and delegate, `PHPickerConfiguration` (filter,
  selection limit, representation mode, selection), `PHPickerFilter`,
  `PHPickerResult` over NSItemProvider, `PHPickerViewControllerDelegate`.
  There is no photo library here: a picker that appears finishes once
  with no results, as when the user cancels.
- Test: `tests/swiftlib/photosui`.
- Target app window (total `^MISSING`): 310 -> 293.

## Colour spaces, dynamic colours, layers, animation contexts, NSView state, NSProgress

- AppKit: NSColorSpace (sRGB, extended sRGB, Display P3 with real
  P3/sRGB conversion, gray spaces) and NSColor's colour-space methods;
  dynamic colours (`colorWithName:dynamicProvider:`, resolved against the
  current drawing appearance on each read) and the system colours built
  on them; NSView backing layers (CALayer looked up at run time, so AppKit
  does not link QuartzCore) and layer policies; NSVisualEffectView;
  NSAnimationContext groups (changes apply at once, completions run on the
  next main-loop turn) and animator proxies; NSView alpha, tooltips,
  tracking areas, safe area, layout requests, rect and backing
  conversion; NSShadow; NSTrackingArea.
- Foundation: NSProgress (unit counts, children reporting to parents,
  cancel/pause/resume handlers); NSItemProvider loaders return one.
- SwiftUI: `Text(LocalizedStringResource)`, `Text(_:format:)` on the new
  FormatStyle, NSHostingSizingOptions and the hosting `sizingOptions`,
  `safeAreaRegions`, `sizeThatFits(in:)`; MeshGradient (SIMD2 now exists).
- Target app window (total `^MISSING`): 310 -> 274.

## 2026-11-26: AttributedString (PR: attributed)

- Foundation (`swift/AttributedString.swift`, taken over from the
  Foundation side): `AttributedString` as a String with runs of attributes
  (adjacent equal runs merge); `AttributedStringKey`, `AttributeScope`,
  `AttributeScopes` with `FoundationAttributes` (link, inline presentation
  intent, language, alternate description); attributes by key, by dynamic
  member and by scope (`s.swiftUI.foregroundColor` once SwiftUI declares
  its scope), over the whole string or a range (`AttributedSubstring`);
  `AttributeContainer`, `ScopedAttributeContainer`; concatenation,
  replacing, inserting, `range(of:)`; `Index` and String index conversion;
  the character view; localized initialisers and the attributed-string
  interpolation of `String.LocalizationValue`.
- Not yet: NSAttributedString and its bridging (Foundation's Objective-C
  side), the runs view beyond `_bnRuns`.
- Test: `tests/swiftlib/attributed`.
- Target app window (total `^MISSING`): 274 -> 230.

## 2026-11-26: UTType for item providers (PR: uttype-load)

- `NSItemProvider.loadFileRepresentation(for:openInPlace:completionHandler:)`
  and `registeredContentTypes`, on Foundation's NSItemProvider and
  NSProgress.
- Test: `tests/swiftlib/uttype` (a file loaded by type).
- Target app window (total `^MISSING`): 230 -> 229.

## Scroll views, text fields, string drawing, attributed strings, accessibility

- Foundation: NSAttributedString and NSMutableAttributedString,
  toll-free bridged to CFAttributedString (the CF type's class now
  subclasses NSMutableAttributedString): attributes and effective/longest
  ranges, substrings, enumeration, editing, equality.
  `-rangeOfString:options:range:`.
- AppKit: NSScrollView, NSClipView and NSScroller (the clip view's bounds
  origin is the scroll position; wheel scrolling, constraining, scroller
  knob values, live-scroll and bounds notifications, `scrollRectToVisible:`);
  string drawing through CoreText (`drawAtPoint:withAttributes:`,
  `sizeWithAttributes:`, attributed `size`/`drawInRect:`, wrapping);
  NSTextField labels and fields (fonts, colours, alignment, wrapping,
  line limits, placeholders, intrinsic size); NSControl text state; content
  hugging and compression priorities; the NSAccessibility properties on
  responders, menus and menu items.
- Test: tests/foundation/attributed.m (attributed strings, NSProgress).
- Target app window (total `^MISSING`): 229 -> 225.

## 2026-11-26: NSTimeZone, NSISO8601DateFormatter, NSListFormatter (PR: nsformatters)

- Foundation (`NSFormatters.m`, handed over): NSTimeZone (fixed offsets,
  TZif zones with their transitions, system/default/local zones,
  abbreviations, DST), NSFormatter, NSISO8601DateFormatter (every format
  option, formatting and parsing), NSListFormatter ("a, b, and c", with an
  item formatter); `TimeZone` bridges to NSTimeZone.
- Test: `tests/media/formatters`, `tests/swiftlib/formatstyle` (bridging).
- Target app window (total `^MISSING`): 225 -> 222.

## 2026-11-26: AttributedString and NSAttributedString (PR: attr-bridge)

- `NSAttributedString(_: AttributedString)` and
  `AttributedString(_: NSAttributedString)`: text and runs both ways (run
  lengths converted between characters and UTF-16), attribute values as
  their objects.
- Foundation's own keys: `NSPresentationIntentAttributeName`,
  `NSInlinePresentationIntentAttributeName`, the alternate description and
  language identifier keys.
- Test: `tests/swiftlib/attributed` (a round trip).
- Target app window (total `^MISSING`): 222 -> 221.

## 2026-11-26: Display: windows kept on the page (PR: display-fit)

- An AppKit program's window, drawn by NSView/CoreGraphics/CoreText,
  reaches the browser end to end (checked with a window and text,
  screenshot through headless Chromium).
- The page keeps a window inside the viewport where it is placed: AppKit
  places windows on a 900-point-high screen, so on a shorter page they
  landed below the fold.
- Build: display.o depends on page.h (edits to page.html did not reach
  mrun).
- Target app window (total `^MISSING`): 221 -> 221.

## Controls and value classes, constrained existentials, subview ordering

- Runtime: extended existentials (`any P<T>`, `any Sequence<Int>`): the
  `Xj` mangling with unique and non-unique shape references, and
  `swift_getExtendedExistentialTypeMetadata` (+ `_unique`) and
  `swift_getExtendedExistentialTypeShape`. Values are laid out like plain
  existentials of the shape's kind, with only the non-generalization key
  arguments stored after the value. Test: tests/swiftlib/xexistential.
- AppKit: NSImageView, NSButton (push, check, radio, image buttons, states,
  key equivalents, drawing, intrinsic size), NSProgressIndicator (bar and
  spinner), NSSegmentedControl, NSCursor, NSParagraphStyle and
  NSMutableParagraphStyle, NSGradient, NSSound (silent), haptic feedback,
  NSAccessibilityCustomAction, NSGestureRecognizer with click and press
  recognizers; symbol configuration constructors; NSView
  `addSubview:positioned:relativeTo:`, `replaceSubview:with:`,
  `setSubviews:`, `sortSubviewsUsingFunction:context:`,
  `ancestorSharedWithView:`.
- Target app window (total `^MISSING`): 221 -> 221 (run-time gaps only;
  the app now stops at Auto Layout, `-[NSView widthAnchor]`).

## Toolbars, popovers, alerts, the status bar

- AppKit: NSToolbar built from its delegate (default identifiers, items
  made by the delegate, standard space items, insert/remove with the
  will-add/did-remove notifications, validation, centering), NSToolbarItem,
  NSToolbarItemGroup, NSMenuToolbarItem; NSTitlebarAccessoryViewController;
  NSPopover as a borderless child window beside its anchor (show/close,
  delegate, notifications); NSAlert laid out in a panel (message,
  informative text, accessory, suppression button, buttons right to left
  with return/escape) run modally or as a sheet; NSStatusBar, NSStatusItem,
  NSStatusBarButton. NSLayoutAttribute, toolbar identifiers and
  notifications.
- Test: tests/appkit/controls.m (buttons, segments, text fields, scroll
  views, toolbars, alerts, popovers, status items, colour spaces, dynamic
  colours, string sizing).
- Target app window (total `^MISSING`): 221 -> 221 (run-time classes only).
## Auto Layout

- AppKit: NSLayoutConstraint (item/attribute constructor, activate and
  deactivate, constant, priority, identifier, items, attributes and
  anchors), NSLayoutAnchor with its X-axis, Y-axis and dimension kinds
  (every equal, at-least and at-most form, multipliers, system spacing,
  offset anchors), NSLayoutGuide and `addLayoutGuide:`, NSView's anchors,
  `constraints`, add and remove, safe-area and margins guides, baseline
  offsets and `updateConstraints`. NSStackView: horizontal and vertical,
  spacing and custom spacing, edge insets, alignments, fill, fill-equally
  and gravity distributions, hidden views detached.
- A Cassowary solver in C (AppKitSolver.m, after Kiwi's algorithm) solves
  each view tree in `layoutSubtreeIfNeeded`, which a window now runs
  before it draws. Views that translate their autoresizing mask keep their
  frames as their masks say; the rest get hugging and compression
  resistance from their intrinsic sizes and have their frames set. A
  required constraint that cannot be met is dropped. Test: tests/appkit/layout.
- Target app window (total `^MISSING`): 221 -> 219. The app now runs past
  Auto Layout, to `-[NSTextField setAllowsWritingTools:]`.

## Split views

- AppKit: NSSplitView. Panes sit side by side or stacked, in a flipped
  view, with thick, thin or pane-splitter dividers. It supports
  `arrangesAllSubviews` and arranged subviews, holding priorities (the
  pane that holds least takes a resize), `adjustSubviews`, and
  `setPosition:ofDividerAtIndex:` with the minimum and maximum possible
  positions. All the delegate's methods are used: min and max coordinates,
  split position, `canCollapseSubview:`, double-click collapse, resizing
  subviews, adjust size, hiding dividers, effective rects, and will and did
  resize. Dividers can be dragged with the mouse, collapsing a pane that
  may collapse when dragged past half its minimum. Autosave uses AppKit's
  "NSSplitView Subview Frames" defaults key.
- NSSplitViewItem: default, sidebar, content-list and inspector behaviors,
  collapsing (no animation), `canCollapse`, minimum and maximum
  thickness, preferred thickness fraction and holding priority.
  NSSplitViewController is its split view's delegate, applies the items'
  limits, hides dividers next to collapsed edge items, and supports
  `toggleSidebar:` and `toggleInspector:`.
- The Auto Layout pass solves again when a split view moves its panes, so
  constraints inside panes follow. Test: tests/appkit/split.
- Target app window (total `^MISSING`): 219 -> 219 (NSSplitViewController
  and NSSplitViewItem were stubs).
## The text system, fonts as CTFonts, AppKit's Swift part, two lifetime fixes

- AppKit: key interpretation (`interpretKeyEvents:` into insertText: and
  the standard command selectors, with shift/option/command/control
  bindings); NSTextInputContext (handleEvent: drives an NSTextInputClient
  view's insertText:replacementRange: and doCommandBySelector:; views
  conforming to the protocol get one from `inputContext`); NSText and
  NSTextView (editing, caret and selection, line movement, deletion,
  copy/cut/paste, marked text, resizing to its text, delegate hooks);
  NSTextContainer, NSLayoutManager, NSTextAttachment, NSTextRange; Writing
  Tools settings; NSControl cell classes.
- Fonts: NSFont and NSFontDescriptor are toll-free bridged to CTFont and
  CTFontDescriptor as on macOS (CoreText's classes are re-parented under
  them at load through a new `class_setSuperclass`); the UI font family,
  metrics, traits, descriptors; NSFontManager.
- AppKit's Swift part (frameworks/AppKit/swift, built into the framework
  like Foundation's): CGRect fill/clip, NSGradient(colorsAndLocations:),
  NSSound.beep, NSMenuItem.sectionHeader, the resize-direction cursors;
  NSRectClip, NSBeep. NSCursorFrameResizePosition is an option set.
- Runtime: weak references to objects with their own reference counts
  (toll-free CF objects) retained through ARC's side table on load, so
  the balancing release freed them, and were never cleared; they now
  retain through objc_retain and CFRelease clears them before the object
  dies. `swift_deallocPartialClassInstance` releases Objective-C-rooted
  objects (the placeholder Swift allocates before calling a factory method
  imported as an initializer) the Objective-C way instead of tearing them
  down as native Swift objects.
- Foundation: composed character sequences, line and paragraph ranges;
  CFGetRetainCount declared.
- Tests: tests/appkit/text.m, tests/foundation/weakcf.m.
- Target app window (total `^MISSING`): 219 -> 202.

## Drag and drop

- AppKit: NSDraggingSession, NSDraggingItem, NSDraggingImageComponent,
  the NSDraggingSource, NSDraggingDestination and NSDraggingInfo
  protocols, `-[NSView beginDraggingSessionWithItems:event:source:]`, and
  `-[NSWindow registerForDraggedTypes:]`. A session writes its items to
  the drag pasteboard. Until the mouse goes up, the window hands its mouse
  events to the session. The session finds the innermost view under the
  pointer registered for one of the pasteboard's types (or a registered
  window, or that window's delegate), in any of the app's windows. It then
  runs entered, updated and exited, and on a drop runs prepare, perform
  and conclude with the operation the source's mask allows, then the
  source's ended and the destination's `draggingEnded:`. Destinations can
  enumerate the dragged items by class. NSString and NSURL conform to
  NSPasteboardWriting and NSPasteboardReading. Test: tests/appkit/dragging.
- Target app window (total `^MISSING`): 202 -> 202 (NSDraggingItem was a
  stub).

## SwiftUI's inlined types, tables, keyframes; flipped view geometry

- SwiftUI: the types Apple's inlinable code builds in apps, laid out as
  that code expects (_HoverRegionModifier, _InsetViewModifier,
  _MaskAlignmentEffect, _MatchedGeometryEffect, _PreferenceTransformModifier,
  HierarchicalShapeStyleModifier, _IndefiniteSymbolEffectModifier,
  StrokeShapeView, StrokeBorderShapeView, LimitedAvailabilityToolbarContent
  as one reference, GridLayout); Table, TableColumn, TableColumnBuilder,
  TupleTableColumnContent, TableForEachContent and the row/column content
  protocols; Keyframes and KeyframeTrackContent with their builders
  (buildExpression/buildPartialBlock/buildFinalResult); SwiftUI's
  attribute scope; ContentUnavailableView.search; `EnvironmentKey._valuesEqual`;
  Double and CGFloat Animatable; MutableCollection.move(fromOffsets:toOffset:);
  `Log.runtimeIssuesLog`; shader arguments and libraries; pointer styles;
  scroll positions; Anchor sources for CGRect and CGPoint; and more.
- Mangling: members of View whose closures are `@Sendable` are
  `nonisolated` (View is `@preconcurrency`, which drops `@Sendable` from
  its members' mangled names otherwise); keyframeAnimator's generic order;
  OpenURLAction's handler is not `@Sendable`. SwiftUI links Symbols.
- Foundation: SortComparator, SortOrder, KeyPathComparator, and
  sorting with comparators.
- AppKit: point and rect conversion and hit testing follow flipped views
  (y runs from the other edge of a frame when a view's flippedness differs
  from its superview's), as drawing already did. Test: tests/appkit/geometry.
- Target app window (total `^MISSING`): 202 -> 113.
## Open and save panels

- AppKit: NSPanel (floating, becomes-key-only-if-needed, works-when-modal),
  NSSavePanel and NSOpenPanel, as real panels that browse the file system.
  - **Listing:** a directory list (folders first, hidden files only on
    request, packages as files unless `treatsFilePackagesAsDirectories`),
    back and Up buttons, the path, the message, a name field when saving,
    the accessory view, New Folder, Cancel and the prompt button.
  - **Choosing:** entries the panel can't choose are dimmed: by
    `allowedContentTypes` (UTType objects or identifiers, matched by
    extension), `allowedFileTypes`, `canChooseFiles` and
    `canChooseDirectories`, or the delegate's `shouldEnableURL`.
    Command-click and shift-click select several when allowed. Clicking an
    existing file while saving takes its name.
  - **Navigating:** double-click goes into a folder or chooses a file.
    Arrows, Return and Escape work from the keyboard. With nothing
    selected and directories allowed, the folder shown is chosen.
  - **Saving:** the allowed type's extension is added to a typed name.
  - **Delegate:** validate, did-change-directory, user-entered-filename
    and selection-did-change.
  - **Running:** `runModal`, `beginSheetModalForWindow:completionHandler:`
    and `beginWithCompletionHandler:`. Test: tests/appkit/panels.
- Fix: `-[BNDynamicColor CGColor]` returned the CGColor of a colour ARC had
  already freed, which crashed text drawn in, for example,
  `disabledControlTextColor`. The resolved colour is now kept until the
  next call.
- Target app window (total `^MISSING`): 113 -> 113 (NSPanel, NSSavePanel
  and NSOpenPanel were stubs).

## The first window: environment in representables, event monitors, notification sequences

- SwiftUI: NSViewRepresentable and NSViewControllerRepresentable values get
  their dynamic properties (`@Environment`, `@State`...) installed before
  makeNSView/updateNSView, so `@Environment(Model.self)` in one works; a
  hierarchical style (`.secondary`) whose foreground is itself
  hierarchical levels the primary colour instead of recursing.
- AppKit: NSEvent local and global monitors (local ones see events before
  NSApplication sends them and may replace or swallow them) and the full
  NSEventMask set; NSDockTile; services provider; the application icon from
  the bundle; `orderedWindows`; `isFullKeyboardAccessEnabled`.
- Foundation: `NotificationCenter.notifications(named:object:)`, an
  AsyncSequence of notifications.
- The target application now opens its first window on the display
  server, then stops at NSAppleEventManager.
- Target app window (total `^MISSING`): 113 -> 108.

## Calendar, property-list coders, ranges, bridging, smaller Foundation classes

- Foundation (Swift): Calendar (Gregorian and ISO 8601 civil-date
  arithmetic in a time zone: components, dates from components, adding
  with month-end clamping, differences, start of day, ranges, intervals,
  comparisons at a granularity, next matching date), DateComponents,
  DateInterval; PropertyListEncoder/Decoder over PropertyListSerialization;
  NSRange's Hashable conformance and conversions to and from integer and
  String-index ranges; AffineTransform; bridging of CGFloat, Float,
  CGPoint, CGSize, CGRect and Locale; `NSNotFound`;
  FileManager.replaceItemAt; `String.data(using:)` declared on String (as
  the app links it) and the `.custom` decoding strategies and Data's
  custom deallocator without `@Sendable`, as in Apple's mangling.
- Foundation (Objective-C): NSLocale, NSCache (count and cost limits,
  oldest first eviction, delegate), NSAssertionHandler, the value
  transformer names, NSUserActivity, NSAffineTransform, NSDecimalNumber
  (double precision), NSFullUserName, NSHomeDirectoryForUser, socket and
  device file types. Property list formats have their Swift names.
- Test: tests/swiftlib/calendar (calendar arithmetic, plist round trips,
  UTF-16 ranges).
- Target app window (total `^MISSING`): 108 -> 62.
## Apple events and Cocoa scripting

- Foundation: NSAppleEventDescriptor.
  - **Values:** text (UTF-16), integers, doubles, booleans, type and enum
    codes, dates (seconds since 1904) and file URLs, with coercions
    between them.
  - **Containers:** one-based lists, keyword records, and Apple events
    with parameters and attributes (class, ID, return and transaction
    IDs, target).
  - **Sending:** `sendEventWithOptions:timeout:error:` to this process.
- NSAppleEventManager: `setEventHandler:andSelector:forEventClass:andEventID:`
  (wildcards included), removing handlers, the current event and reply,
  and suspension.
- Cocoa scripting:
  - **Classes:** NSScriptCommand (arguments, direct parameter, receivers,
    evaluation, `executeCommand` calling the receivers' handler method or
    `performDefaultImplementation`, script errors, suspension),
    NSScriptCommandDescription, NSClassDescription and
    NSScriptClassDescription.
  - **Standard commands:** count, exists, get, set, quit, close, delete,
    make, move and duplicate.
  - **Object specifiers:** property, index, name and unique-ID, converted
    to and from 'obj ' descriptors and evaluated by key-value coding.
  - **sdef dispatch:** an event with no handler goes to the command its
    sdef (`OSAScriptingDefinition`) declares. The sdef is read on first
    use, the command class is created and given its parameters by code,
    and its result or error becomes the reply.
  - **Tested** against the target app's own sdef (count, its own
    commands, and an unknown event, which gets -1708).
- There is no transport between processes: only events sent within the
  process arrive. Test: tests/foundation/appleevents.
- Target app window (total `^MISSING`): 62 -> 55. The app now gets past
  `+[NSAppleEventManager sharedAppleEventManager]`, to
  `-[NSWindow occlusionState]`.

## Core Apple events, menus, asset-catalog images, runtime aliases

- AppKit: the core Apple-event handlers installed as the application
  finishes launching (open, reopen, open documents, get URL, quit, show
  preferences, forwarded to the delegate); NSWindow.occlusionState;
  NSMenu delegates (asked to fill and update a menu before it is shown),
  fonts, widths, sizes, pop-up and context menus, item views, represented
  objects, subtitles and parent items; `NSImage(named:)` answers with an
  empty icon-sized image for names in the bundle's compiled asset catalog
  (Assets.car is not decoded yet).
- Runtime and overlays: the `__objc_autoreleasePoolPush/Pop` and
  `__swiftImmortalRefCount` spellings; `swift_stdlib_random`; `_ArrayProtocol`;
  `Selector(_:)`; AsyncThrowingStream's initializers and makeStream and
  AsyncStream's `yield()` with method-level where clauses (as mangled);
  os's `checkForErrorAndConsumeState` returning a value.
- Mangling: `Never: SortComparator` lives in Foundation (not a retroactive
  conformance in SwiftUI); the symbol-effect kind protocols do not refine
  SymbolEffect, so `T: ContentTransitionSymbolEffect, T: SymbolEffect`
  keeps both requirements.
- The target application now runs until NSXPCConnection.
- Target app window (total `^MISSING`): 62 -> 41.

## Keyed archiving, streams, Objective-C protocols in mangled names

- Foundation: NSCoder, NSCoding/NSSecureCoding, NSKeyedArchiver and
  NSKeyedUnarchiver in the NSKeyedArchiver format ($objects/$top with UIDs;
  collections, dates, URLs, data, custom NSCoding classes, shared and
  cyclic references, delegates, secure class checks), NSStream,
  NSInputStream and NSOutputStream over memory, buffers and files.
  Test: tests/foundation/archive.m.
- Runtime: an Objective-C protocol in a mangled name (symbolic reference
  0x0c) points at the image's protocol record, not at a reference slot;
  it was dereferenced, giving existentials like `any NSObjectProtocol` a
  garbage protocol. It now resolves to the runtime's protocol of that
  name.
- Target app window (total `^MISSING`): 41 -> 38.

## NSInvocation

- Foundation: NSMethodSignature (Objective-C type encodings split into
  arguments and return, each classified the System V x86-64 way: integer,
  SSE, mixed eightbytes for structs up to 16 bytes, memory above) and
  NSInvocation (arguments stored by value, retained on request, invoked
  through `dx_objc_invoke`, with `objc_msgSend_stret` for memory-class
  returns); `-methodSignatureForSelector:` from method type encodings.
- Runtime: `dx_objc_invoke` (src/frameworks/objc/invoke.S), a generic
  System V call loading six integer and eight vector registers and any
  stack words.
- Test: tests/foundation/invocation.m (integers, doubles and floats,
  NSRect in memory, a 32-byte struct return, stack-spilled arguments,
  object and point arguments).
- Target app window (total `^MISSING`): 38 -> 37.
## Processes, pipes, file handles, XPC

- Foundation: NSTask (Process).
  - **Launching:** posix_spawn, which runs Mach-O programs under mrun and
    Linux ones directly. Supports the executable URL or launch path,
    arguments, environment and working directory.
  - **Streams:** standard input, output and error from pipes or file
    handles; the parent closes its copies of the child's pipe ends.
  - **Ending:** termination status and reason (exit or uncaught signal),
    the termination handler, NSTaskDidTerminateNotification,
    `waitUntilExit`, and interrupt, terminate, suspend and resume.
- NSPipe. NSFileHandle:
  - **Opening:** descriptors, paths and URLs, plus standard input, output
    and error and the null device.
  - **I/O:** reads, writes, seeks, truncation, sync and close, in both
    the old and the throwing forms, plus the Swift `read(upToCount:)`,
    `readToEnd()`, `write(contentsOf:)`, `offset()` and `seekToEnd()`.
  - **Background:** readability and writeability handlers on dispatch
    sources, and the read-in-background notifications.
  - `DISPATCH_SOURCE_TYPE_WRITE` is now declared in the SDK.
- NSXPCConnection, NSXPCListener, NSXPCInterface and
  NSXPCListenerEndpoint.
  - **Named services:** a connection to a service never connects (there
    are none here). Messages through its proxies reach their error
    handlers (NSXPCConnectionInvalid), and the connection is invalidated.
  - **Anonymous listeners:** a connection to one in this process asks the
    delegate to accept, then each side's proxies send straight to the
    other side's exported object.
  - **Proxies** conform to the remote protocol, so Swift casts work, and
    forward through `forwardingTargetForSelector:`.
  Test: tests/foundation/process.
- Fix: `CFBundleCopyExecutableArchitecturesForURL` reads only a file's
  header, so executables over 64 MB (the target app's 92 MB server
  helper) are no longer reported as unreadable.
- Target app window (total `^MISSING`): 37 -> 30. The app now gets past
  `+[NSXPCConnection alloc]` and its helper check.

## Isolated deinit, Objective-C protocols in mangled names

- Concurrency: `swift_task_deinitOnExecutor`, used by isolated deinits
  (`@MainActor` classes on current OS versions). The deinit runs now when
  already on the actor's executor, and is enqueued there otherwise. The
  target app imports it weakly, so it was bound to NULL and its
  Workspace.Model deinit jumped to address 0.
- Swift runtime: symbolic references to Objective-C protocols (kind 0x0c)
  can point at a relative pointer to the image's `__objc_protorefs` slot
  instead of at the protocol_t. Both forms are now followed. Type names
  fall back to the protocol_t's own name when the runtime has not
  registered the protocol.
- A heap object whose metadata has no destroyer is reported and leaked
  instead of called through a null pointer.
- Target app window: it now runs past its first window and the model
  teardown, to `+[NSMutableURLRequest requestWithURL:]` (networking, next).

## Unbound weak imports, os_release, file comparison

- Loader: `--check` now also lists system weak imports left unbound
  (`WEAK` lines, not counted as missing). Nearly all are macOS 26 APIs
  behind availability checks; a weakly imported `swift_task_deinitOnExecutor`
  was the app's jump to address 0, and this makes the next one visible.
- libSystem: `os_retain`, `os_release` (OS objects are Objective-C objects
  here) and `voucher_adopt`.
- Foundation: `-[NSFileManager contentsEqualAtPath:andPath:]` (bytes,
  link destinations, directories recursively); test
  tests/foundation/filecompare.m.
- The target application now stays up and draws its own SwiftUI window
  (its server start fails next: it runs `/bin/launchctl`).
- Target app window (total `^MISSING`): 30 -> 30.

## Networking: URLSession, URLRequest, WebSockets

- Foundation: NSURLRequest and NSMutableURLRequest (headers matched
  without regard to case, `addValue` folding), NSURLResponse,
  NSHTTPURLResponse (MIME type, charset, length, suggested filename,
  `localizedStringForStatusCode:`), NSCachedURLResponse, NSURLCache
  (in memory), NSHTTPCookie (Set-Cookie parsing, `Expires` and `Max-Age`,
  matching by domain, path and `secure`), NSHTTPCookieStorage,
  NSURLCredential, NSURLProtectionSpace, and NSURLSessionConfiguration
  (default, ephemeral, background).
- NSURLSession with data, upload, download and WebSocket tasks, by
  completion handler or by delegate (response disposition, data, redirects,
  sent body data, download progress and location, metrics, completion,
  invalidation). Everything the app sees runs on the delegate queue, in
  order.
  - **Transfers:** HTTP, HTTPS, file: and FTP go through the host's
    libcurl, loaded at run time (src/frameworks/urlsession/http.c). That
    gives HTTP/2, TLS through OpenSSL, proxies from the environment, and
    compressed bodies decoded.
  - **Redirects:** followed here, one hop at a time: 303, and 301/302
    after POST, become GET. The delegate may change or refuse each one,
    and there are at most 16 hops.
  - **Requests:** cookies are sent and stored; there is a default user
    agent; `data:` URLs are decoded here.
  - **Errors** are NSURLErrorDomain codes, with the failing URL.
  - **Metrics:** per transaction, with timings, addresses, ports, the
    protocol name, and the negotiated TLS version and cipher suite.
  - **WebSockets:** libcurl connects (and does TLS for wss); the opening
    handshake (with Sec-WebSocket-Accept checked) and RFC 6455 framing are
    here. That covers subprotocols, fragmented messages, pings and pongs,
    close codes and reasons, the maximum message size, and a reader that
    queues messages for `receive`.
- Swift:
  - **URLRequest:** a copy-on-write value bridged to NSURLRequest.
  - **WebSockets:** `URLSessionWebSocketTask.Message` with
    `send(_:completionHandler:)` and `receive(completionHandler:)`, plus
    async versions.
  - **Metrics:** `URLSessionTaskTransactionMetrics.negotiatedTLSProtocolVersion`
    (Security's `tls_protocol_version_t`, new in the SDK), cipher suite
    and ports.
  - **Async:** URLSession's `data`, `upload` and `download` methods, with
    task cancellation.
- Tests:
  - tests/foundation/urlsession runs against a local Python server
    (tests/foundation/urlserver.py) for HTTP and WebSockets.
  - tests/swiftlib/urlrequest covers the Swift side.
- Target app window (total `^MISSING`): 30 -> 11. The app now gets past
  `+[NSMutableURLRequest requestWithURL:]` and stays up (no crash in 40
  seconds).

## Drawing order: layers, representables, hierarchical styles

- AppKit: layer-backed views draw their backing layer: its background
  (rounded by `cornerRadius`, which also clips the content when
  `masksToBounds`), its border, its opacity (as a group) and sublayers the
  program added. The window background is filled through its `CGColor`
  (dynamic and catalog colours have no RGB components). `BITTEN_VIEW_TREE=1`
  prints each window's view hierarchy as it draws.
- SwiftUI: representables' AppKit views draw inline with the SwiftUI
  content, in SwiftUI's order: a background's view below the content, an
  overlay's above, content above the views before it. They were all drawn
  after the hosting view's own content, so the target app's window
  backdrop and surface cards covered its text. Their subview order follows
  the same order.
- SwiftUI: `.secondary` and the other levels apply once to the primary
  colour under a hierarchical foreground instead of compounding (0.5 x 0.5
  drew secondary text at a quarter); wrapped text lines up by
  `multilineTextAlignment`; `.opacity` multiplies into the enclosing alpha
  (`CGContextGetAlpha`, CoreGraphics SPI); `overlay(_:alignment:)` with a
  view.
- Tests: tests/appkit/layers.m; tests/swiftlib/swiftui.swift (`order`:
  representable z-order, centred text through a cross-module key path).
- Target app window (total `^MISSING`): 11 -> 11. Its window now shows its
  surface card with crisp text above it.

## System symbols drawn from their names

- AppKit: frameworks/AppKit/AppKitSymbols.m draws system symbol images
  (`NSImage(systemSymbolName:)`, SwiftUI's `Image(systemName:)`) from their
  names, since Apple's artwork is not ours to ship: a base glyph (arrow,
  chevron, xmark, plus, checkmark, ellipsis, magnifyingglass, gearshape,
  trash, doc, folder, terminal, sidebar, exclamationmark, questionmark,
  info, clock, globe, lock, bolt, person, and others) with its direction,
  inside a circle or square when the name says so, the glyph knocked out
  of the fill for `.fill`. Unknown names draw a small outlined square.
  Both NSImage and SwiftUI images use it (`bn_draw_symbol`), in the
  image's colour.
- Test: tests/appkit/symbols.m (every listed name draws, filled variants
  are knocked out; `SYMBOLS_PPM=path` writes the grid).
- Target app window (total `^MISSING`): 11 -> 11. Its status title shows
  its warning triangle instead of a grey block.
## launchctl without launchd

- There is no launchd. Running `/bin/launchctl` or `/usr/bin/launchctl`
  (through exec, posix_spawn or a PATH search, or after stat or access)
  runs mrun's own launchctl (src/loader/launchctl.c); the path maps to
  mrun when the host has no such file. Supported subcommands:
  - **Jobs:** bootstrap, bootout, kickstart [-k] [-p], print and list,
    plus the legacy load, unload, start, stop and remove.
  - **Accepted, no effect:** enable, disable, setenv and config.
  - **Information:** version, managerpid, manageruid and managername.
- Jobs live in a table under `$HOME/Library/bitten/launchd`, holding a
  copy of each job's plist (launchd keeps its own; callers delete theirs)
  and the job's pid.
  - **Starting:** bootstrapping starts the program if RunAtLoad or
    KeepAlive is set, detached in its own session. It gets the plist's
    arguments, environment, working directory and standard paths; Mach-O
    programs run under mrun.
  - **Stopping:** bootout sends TERM, then KILL if needed.
  - **Exit codes** follow launchctl's: 3 when there is nothing to boot
    out, 5 when bootstrapping a job that is already running, 113 when a
    service is unknown.
- Plists are XML (a small reader here); binary plists are refused.
  Test: tests/foundation/launchctl.
- Target app: its server helper now boots out, bootstraps and kickstarts
  its server as a LaunchAgent. The server stays up and answers
  `rex server status`.

## Custom button styles

- SwiftUI: a program's own `ButtonStyle` now builds the button (it was
  ignored and the label drawn plain): its `makeBody` wraps the label and
  the button keeps handling taps. A program's own `PrimitiveButtonStyle`
  makes the whole button, with `Button(configuration)` (added) for the
  usual body. The configuration's label is built where the style places
  it, so the style's foreground and font reach it. Built-in styles set
  further in clear a program's style.
- Test: tests/swiftlib/swiftui.swift (`styles`).
- Target app window (total `^MISSING`): 11 -> 11. Its "Start Again" and
  "Open Diagnostics" buttons draw in its own capsule styles.

## Views lay out when their size changes

- AppKit: a view now gets `layout` when its size or its subviews changed
  since it last laid out, the first time included, as well as when
  `needsLayout` is set. AppKit marks views as needing layout when their
  frames change; here nothing did. So views that place their subviews in
  their own `layout` (most of the target app's chrome: the tab bar and its
  surface stacks, the sidebar footer, the toolbar capsules) left them at
  0x0. The app sets only six constraints; the rest of its chrome is laid
  out by code.
- `BITTEN_LAYOUT_DEBUG=1` prints each constraint pass's counts and the
  constraints it skips or drops as unsatisfiable.
- Test: tests/appkit/layout (a view laid out by code, at first display
  and after a resize).

## Data's iterator, resilient superclasses, cells, frame setters

- Foundation: `Data.Iterator` is no longer `@frozen` (Apple's is not).
  Frozen, `_copyContents(initializing:)` returned its `(Iterator, Int)`
  whole through the indirect result, while programs take the iterator
  indirectly and the count in a register; the target app compared a
  pointer with the byte count and trapped about 20 seconds in.
- Swift runtime: classes whose superclass is in another resilient module
  (`BackingStorage` in the target app) get their metadata from the
  descriptor's pattern: `swift_relocateClassMetadata` allocates it at the
  size the superclass's bounds give, and the completion function fills it
  in as for any class.
- AppKit: NSCell, NSActionCell, NSButtonCell and NSTextFieldCell keep the
  state programs set through them (values, font, alignment, wrapping,
  state, target and action) and draw it; `NSControl.cell` is made from the
  class's `+cellClass` (a program's subclass included). Test
  tests/appkit/cells.m.
- AppKit: NSView `setFrameOrigin:`, `setFrameSize:`, `setBoundsOrigin:`,
  `setBoundsSize:`; `setFrame:` goes through the first two, as AppKit's
  does, so subclasses' overrides run.
- Target app window (total `^MISSING`): 11 -> 11. It runs past the trap,
  `BackingStorage`, `-[NSTextFieldCell initTextCell:]` and
  `-[NSView setFrameSize:]`.
## LZFSE and LZVN

- libcompression: COMPRESSION_LZFSE (0x801) and COMPRESSION_LZVN (0x900)
  in `compression_decode_buffer` and `compression_encode_buffer`
  (src/frameworks/compression/lzfse.c).
  - **Blocks:** the container's stored (`bvx-`), LZFSE (`bvx1`, and
    `bvx2` with its packed header and frequency tables), LZVN (`bvxn`) and
    end (`bvx$`) blocks, plus bare LZVN streams.
  - **LZFSE:** FSE decoding of the four interleaved literal streams and
    the L/M/D value streams, read backwards, with distances repeated and
    matches reaching into earlier blocks.
  - **LZVN:** its whole opcode set.
  - **Short buffers:** a buffer too small gets the beginning, as with the
    other algorithms.
  - **Encoding** writes stored blocks, which any LZFSE or LZVN decoder
    reads.
- Checked against every LZFSE and LZVN stream in the target app's three
  Assets.car catalogs: 980 streams, 666 MB, each block decoding to exactly
  its declared size. Among them is an SVG that decodes to valid XML, which
  is now a test vector. Test: tests/c/zlib.

## Font descriptors from files carry their names and traits

- CoreText: the descriptors `CTFontManagerCreateFontDescriptorsFromURL`
  returns now carry the style name, display name and traits as well as
  the PostScript name, family and URL, as CoreText's do.
- Checked against the target app's bundled Symbols Nerd Font: it
  registers, and it is found by PostScript name (`SymbolsNF`), by family,
  by descriptor, through matching, and through a collection.
- The app's "Could not find the bundled Symbols Nerd Font for titles"
  remains. It comes from the Ghostty renderer's resource preparation,
  which needs a Metal device (`MTLCreateSystemDefaultDevice` returns nil
  here), not from font lookup.

## Conformances in mangled names, the missing-selector sweep, NSCache keys

- Swift runtime: mangled names may carry protocol conformances
  (`HC`/`HP`/`Hr`/`HD`/`HI`/`HA`/`HO`, retroactive `g`), as the target
  app's opaque `onChange` results do. They are parsed and dropped (types
  resolve their conformances by lookup). A demangling failure names the
  operator it stopped at.
- AppKit (AppKitCompat.m): the AppKit selectors the target app references
  that nothing implemented. View alignment rects, `autoresizesSubviews`,
  key-view and live-resize hooks, `menuForEvent:`; responder forwarding
  for `mouseEntered:`/`mouseExited:`/`otherMouse*`/`cursorUpdate:` and
  `undoManager` (a window keeps its own); window saved-frame strings,
  `windowNumberAtPoint:belowWindowWithWindowNumber:`, `inLiveResize`,
  `isOnActiveSpace`; NSEvent `pressure`, `phase`, `momentumPhase`,
  `pressedMouseButtons`, `doubleClickInterval`; view controllers presented
  as sheets; `+[NSWindow standardWindowButton:forStyleMask:]`;
  `displayLinkWithTarget:selector:` on views, windows and screens
  (QuartzCore's CADisplayLink); NSImage drawing with `respectFlipped:`,
  `-[NSBundle imageForResource:]`, NSGradient from C locations, string
  drawing variants; NSBezierPath winding rules and
  `appendBezierPathWithArcFromPoint:toPoint:radius:`. Selectors listed by
  running the app's selector references against every method our
  classes have.
- QuartzCore: `-[CALayer convertTime:fromLayer:]`/`toLayer:` through the
  layers' begin times, speeds and offsets.
- Foundation: NSCache retains its keys instead of copying them (the app
  keys one with a plain Swift class); NSError recovery suggestion and
  options; NSFileManager `setAttributes:ofItemAtPath:error:` and
  `displayNameAtPath:`; `+[NSString pathWithComponents:]`. Test
  tests/foundation/cachekeys.m.
- SwiftUI: a hosting view's tree is not rebuilt or re-placed while it is
  being placed (AppKit views laid out during placement asked for it
  again), and GeometryReader keeps its old content alive while placing
  the new.
- Target app window (total `^MISSING`): 11 -> 11.

## SwiftUI: no rebuild under a tree being placed

- SwiftUI: an invalidation that arrives while a hosting view's tree is
  being placed (program code run during placement sets state or the root
  view) is deferred until placement ends, instead of dropping the tree
  under the nodes still running. `BITTEN_SWIFTUI_DEBUG` output goes to
  stderr unbuffered (it often comes just before a crash) and names each
  modifier's body type and each GeometryReader's content.
- Investigation notes for the next crash: under valgrind the target app
  shows an over-released bridged object (64 bytes, allocated by the app
  in a concurrency job, freed by one app release and retained again by
  another). The CoreUI deepmap2 bitmaps (compression 11, which hold
  almost all of the catalog's images) decode with LZFSE to about 7 bytes
  per ARGB pixel: an alpha plane first, then predicted residual planes,
  still to be worked out.
- Target app window (total `^MISSING`): 11 -> 11.

## Return conventions of frozen SwiftUI types, thread-safe Observation

- SwiftUI: `GeometryReader`, `ScrollViewReader`, `ScrollPhase` and
  `GestureMask` are `@frozen`, as in Apple's SwiftUI. Programs take a
  frozen value's result in registers (a GeometryReader in rax:rdx) and
  pass a frozen enum's self by value; ours returned them through an
  indirect result, so the target app stored two unrelated registers as its
  GeometryReader and later called a heap address. Found by auditing each
  imported SwiftUI function's call site in the app (indirect-result
  pointer set up before the call, or the result read from rax/rdx after)
  against our implementation's prologue.
- Observation: the registrar's tables are shared by every thread (the
  app mutates observable models from background tasks while views track
  them on the main thread); they are now used under a lock, tracking is
  per thread, and change callbacks run outside the lock.
- Runtime: when the Objective-C side slides a Swift class's ivars past
  its compiled start (our NSView is larger than the one programs were
  built against), the Swift metadata's instance size follows, and Swift
  subclasses lay out their fields from the larger of the two.
- Test: tests/swiftlib/handoff.swift (decoded values handed from
  background tasks to the main actor by every route, key paths over
  them, Observation from many threads; clean under valgrind).
- Target app window (total `^MISSING`): 11 -> 11. It now runs past the
  GeometryReader crash; the next one is a TupleView inside a mask
  modifier whose value the app lays out differently from our metadata.

## _MaskAlignmentEffect field order: the app runs

- SwiftUI: `_MaskAlignmentEffect` stores its alignment first and its mask
  second, as Apple's does. Programs build it inline (`mask(alignment:_:)`
  is inlinable): the target app wrote the alignment at offset 0 and built
  the mask at the second field's offset, which in our order overlapped
  both. Found by reading the app's body code for the modifier.
- The target application now stays up: its server runs, its window shows
  the onboarding page ("Get Started", Continue / Skip) with its tab bar
  and toolbar.
- Target app window (total `^MISSING`): 11 -> 11.

## Flipped layer geometry, compositing operations

- AppKit: a flipped view's backing layer has flipped geometry (as in
  AppKit), so text layers and contents in its sublayers draw upright; the
  target app's pane title was upside down.
- CoreGraphics: blend modes beyond normal, clear and copy: the
  Porter-Duff ones (source in/out/atop, destination over/in/out/atop,
  xor, plus lighter) and multiply, screen, darken, lighten. AppKit maps
  every NSCompositingOperation onto them for `NSRectFillUsingOperation`
  and NSImage drawing, so template tinting (draw the image, fill
  source-atop) colours the glyph instead of its whole square.
- Test: tests/appkit/compositing.m.
- Target app window (total `^MISSING`): 11 -> 11.

## A software Metal device

- Metal: `MTLCreateSystemDefaultDevice` returns a device now
  (frameworks/Metal/MetalDevice.m).
  - **Resources:** buffers (including no-copy), textures in R8, RG8,
    RGBA8, BGRA8 (and their sRGB forms), RGBA16F and RGBA32F, with
    replace/get bytes and views; samplers.
  - **Libraries** from files, URLs, data or a bundle's default.metallib.
  - **Pipelines,** with blending and write masks.
  - **Commands:** queues and command buffers (presenting, scheduled and
    completed handlers, waits), render encoders (buffers, bytes, textures,
    samplers, viewport, scissor, blend colour, plain, instanced and
    indexed draws of triangles and strips) and blit encoders.
  - **Drawables** come from CAMetalLayer's `nextDrawable`. Presenting one
    makes its pixels the layer's contents.
- Shaders are the program's own. A metallib holds one AIR module per
  function, and AIR is LLVM bitcode, so tools/metal-compile.py compiles it
  to x86-64 with clang.
  - **Intrinsics:** the AIR intrinsics a module calls are defined in LLVM
    IR (math, conversions); texture reads and sampling are in C
    (tools/metal-runtime.c), with AIR's constexpr sampler encoding read
    for filters and pixel or normalised coordinates.
  - **Calling them:** each function gets a plain C wrapper,
    `bn_call_<name>(args, out)`, taking 16-byte argument and result
    slots.
  - **Manifest:** a manifest records each argument (vertex or instance
    id, buffer, texture or sampler index, position, fragment input by
    name) and each output.
  - **Caching:** mrun compiles and caches the result under
    `~/Library/Caches/bitten/metal/<hash>`, then `dlopen`s it
    (src/frameworks/metal/metal.c). That needs python3 and a clang that
    reads current AIR (`BITTEN_CLANG`, else the Swift toolchain's or the
    system's).
- The rasteriser shades each vertex and instance, rasterises triangles at
  pixel centres with perspective-correct interpolation of vertex outputs
  into the fragment inputs of the same name (integer outputs flat), runs
  the fragment shader per pixel, and blends.
- The target app's renderer library compiles whole: all 12 of its
  functions (cell backgrounds, text with its glyph atlases, images, rects,
  row strips, overlays and transitions).
- Test: tests/metal/render, with hand-written AIR (tests/metal/shaders)
  packed by tools/metal-pack.py. It covers a cleared target, instanced
  triangles with interpolated colours, a texture read, alpha blending,
  blits and completion.
- Target app: its renderer still stops before asking for a device, with
  `Renderer.Error` 1, which is probably `fontUnavailable`; its font
  checks are next.

## More frozen SwiftUI types, hit testing in SwiftUI order, async let

- SwiftUI: `ContentMode`, `TextAlignment`, `Visibility`,
  `Image.Orientation` and `ScrollIndicatorVisibility` are `@frozen`, as in
  Apple's SwiftUI: programs pass them by value (the target app passed
  `aspectRatio`'s content mode in edi; ours read it through a pointer and
  crashed some runs). Found by checking which enums the app uses without
  importing their enum-case descriptors (resilient enums need them), then
  confirming at a call site.
- SwiftUI: hosting views hit-test in SwiftUI's order: a representable's
  AppKit view takes a click only where nothing SwiftUI draws above it
  does (the app's onboarding page has a key-handling view as a
  background); where SwiftUI has nothing, AppKit views the program added
  itself are tested. Controls and gestures inside a tap-gesture container
  take clicks first. The target app's Continue button now fires.
  `BITTEN_EVENT_DEBUG=1` logs what a click hits.
- _Concurrency: the `async let` entry points the compiler looks up
  (`_asyncLetStart`, `_asyncLet_get`, `_asyncLet_get_throwing`,
  `_asyncLet_finish`); compiling `async let` against our module crashed
  the compiler.
- Tests: tests/swiftlib/swiftui.swift (`hits`), handoff.swift (async let,
  actors, cancellation handlers, throwing streams and groups),
  multipayload.swift (generic multi-payload enums built by compiled code,
  taken apart through runtime layouts). All clean under valgrind.
- Target app window (total `^MISSING`): 11 -> 11.

## Gestures take clicks where their content draws

- SwiftUI: a gesture (onTapGesture and the like) takes a click only where
  its content draws something or has a content shape, as in SwiftUI, and
  controls inside it go first; `contentShape` makes a node of its own for
  this. Text, images, dividers, canvases, opaque shapes and AppKit views
  count as content; `allowsHitTesting(false)` content does not.
- The target app's onboarding now advances: Continue (a button whose
  style taps through a gesture) moves to the appearance page (colour
  scheme, toolbar layout).
- Target app window (total `^MISSING`): 11 -> 11.

## Compiled asset catalogs: images from Assets.car

- AppKit (AppKitAssets.m): `NSImage(named:)` reads the bundle's
  Assets.car. The BOM store's FACETKEYS give each name's attributes,
  KEYFORMAT the attributes of rendition keys, RENDITIONS the CSI
  renditions; the best rendition (light appearance, sRGB, highest scale)
  is drawn. Links (layout 1003) crop their rectangle out of the packed
  atlas their KLNI record names (rectangles measured from the atlas's
  bottom). Bitmaps are LZFSE/LZVN pixels or deepmap2 (compression 11):
  per band, an alpha plane, a predictor per row (none, left/up selector,
  left, up, mean), and 16-bit sign-magnitude YCoCg residuals, high bytes
  then low; also the raw, lossless and palette methods and KCBC bands.
  The format is as described by the public carfile-go reader (no Apple
  code), and was checked against the target app's catalog. Vector
  renditions (PDF, SVG) still get an empty stand-in.
- SwiftUI: `Image("name")` and `Image(nsImage:)` draw the AppKit image
  (templates in the foreground colour); `Image(nsImage:)` was a
  placeholder.
- Test: tests/appkit/deepmap2.m (a hand-made blob).
- Target app window (total `^MISSING`): 11 -> 11. Its onboarding shows
  its artwork and previews.

## Apple font names; font matching that can say no; validated 0x0c references

- CoreText (font.c): a font asked for by an Apple name (.AppleSystemUIFont,
  .SFNS, SF Mono, Menlo, Monaco, Helvetica, Courier, Times, Lucida Grande,
  Geneva, Andale Mono, ...) reports that font's family, PostScript and full
  names (`Menlo`, `Menlo-Regular`) rather than the stand-in's, so programs
  that compare names see what a Mac shows. Book/Roman styles report Regular.
  `BITTEN_CT_DEBUG=1` traces lookups.
- `CTFontDescriptorCreateMatchingFontDescriptors` returns NULL for a family
  or name that is neither installed nor an Apple font, as on a Mac. It used
  to match everything, so programs that probe for an optional bundled font
  believed they had it. Matches carry the reported name and family.
- Swift runtime (demangle.c): symbolic reference kind 0x0c is either a
  protocol descriptor or a relative pointer to an `__objc_protorefs` slot;
  the target is now checked to be mapped (mincore) and to name an
  identifier before either reading is taken.
- Test: tests/c/coretext.c checks the reported names and matching.
- Target app (total `^MISSING`): 11 -> 11. Its renderer now creates the
  Metal device, compiles its 12-function library and builds all 5
  pipelines.

## SwiftUI: frozen MatchedGeometryProperties and Anchor.Source (heap corruption)

- The intermittent crash (about 1 run in 4: bad key paths in
  `Environment._install`, or glibc "unaligned tcache chunk") was heap
  corruption. `MatchedGeometryProperties` and `Anchor<Value>.Source` are
  `@frozen` in Apple's SDK, and ours were not. Their static getters
  (`.frame`, `.position`, `.bounds`) therefore returned through an indirect
  buffer at whatever address was in rax, while the app reads the value from
  eax/rax. One call site has a hash value in rax, so 4 bytes landed at a
  random heap address. Both are now frozen.
- The valgrind use-after-free reports chased earlier were an artifact.
  Valgrind puts the heap below 4 GiB, and x86-64 macOS Swift treats
  pointers below that as extra inhabitants (so an Optional holding one
  reads as nil and is copied without a retain). Run valgrind with
  `--aspace-minaddr=0x200000000 --main-stacksize=268435456`.
- Check for this class of bug: an SDK struct or enum that the app imports
  functions for but whose metadata accessor (`Ma`/`Mn`) it never imports is
  frozen in Apple's SDK.
- Target app (total `^MISSING`): 11 -> 11. 0 crashes in 8 runs (was about 1 in 4).

## SwiftUI: scroll content at its ideal size; node tree dump

- Stacks placed at exactly their ideal length (as scroll views place their
  content) now give every child its ideal size. Before, a section with a
  `maxWidth: .infinity` header inside a horizontal ScrollView swallowed the
  extra width. The content overflowed and was centred, so the target app's
  theme carousel showed only empty space.
- Flexible stack children now get their shares one at a time, largest first
  and spacers last, each from what the others left. A child that cannot
  shrink to its share no longer pushes the stack past its bounds.
- `BITTEN_SWIFTUI_TREE=1` prints every laid-out SwiftUI node: its class,
  the chain of view types that built it, and its frame.
- Test: tests/swiftlib/swiftui.swift `scrollstack`.
- Target app (total `^MISSING`): 11 -> 11. The appearance page now shows the
  "Default theme" and "Built-in themes" cards.

## Casts to CoreFoundation types; crash reports

- Swift runtime (casts.c): a cast to a CoreFoundation type (a foreign
  class: CTFontDescriptor, CGColor, ...) from any object succeeds, as in
  Apple's runtime, where the compiler warns that such casts always do.
  `as? [CTFontDescriptor]` on a CFArray used to fail element by element,
  so the target app believed its bundled Symbols Nerd Font was missing
  ("Could not find the bundled Symbols Nerd Font for titles" is gone).
- Crash reports (signal.c): a fault the program does not handle (SIGSEGV,
  SIGBUS, SIGILL, SIGFPE, SIGTRAP) writes the signal, faulting address,
  registers and a frame-pointer backtrace, each address placed in its
  Mach-O image and nearest symbol (or in bitten itself via dladdr), to
  ~/Library/Logs/DiagnosticReports/<program>-<pid>.crash, then dies as
  before. Nothing goes to stderr, as on a Mac; BITTEN_CRASH_REPORT=stderr
  prints there instead, =0 turns it off. The main thread gets an alternate
  signal stack so stack overflows report too.
- CoreText: BITTEN_CT_DEBUG also traces fonts read from files.
- Test: tests/swiftlib/coretext (descriptors from a font file, cast to
  [CTFontDescriptor], their attributes and type).
- Target app (total `^MISSING`): 11 -> 11. The intermittent crash is now
  readable: swift_getAtKeyPath on a corrupt key path under SwiftUI's
  Environment._install during view graph building.

## SwiftUI: aspectRatio with one proposed dimension

- `.aspectRatio(_:contentMode:)` offered only a width (or only a height)
  now takes it and derives the other dimension from the ratio, as SwiftUI
  does. It used to fill the missing dimension with the child's ideal size (a
  shape's 10 points), so the target app's color-scheme previews were 10-point
  dots.
- Test: tests/swiftlib/swiftui.swift `aspect`.
- Target app (total `^MISSING`): 11 -> 11. Color-scheme cards show their
  previews. With #157 and the other session's crash reports: no crashes in
  5 runs of 30 s.

## AppKit: autoresizing masks; views draw outside their bounds

- `setFrameSize:` now calls `resizeSubviewsWithOldSize:`, and each subview's
  `resizeWithOldSuperviewSize:` applies its autoresizing mask. The size
  change is shared among the flexible margins and length in proportion to
  their lengths (equally when all are zero). Views laid out by constraints
  are skipped, and `autoresizesSubviews = NO` turns it off. Masks used to
  be stored and ignored, so the target app's preview overlays, created at
  zero size and sized by their masks, stayed 0x0. NSSplitView no longer
  resizes its panes a second time from its own `setFrame:`.
- Views clip their drawing only when `clipsToBounds` is set, their layer
  masks to bounds, or they are clip views. The default is NO for programs
  built with the macOS 14 SDK or later, as on a Mac.
- SwiftUI lays out AppKit views it places while drawing (after the
  window's layout pass), as AppKit would before drawing them at that size.
- `BITTEN_VIEW_TREE` also prints Auto Layout use, constraint counts and
  layer geometry.
- Test: tests/appkit/autoresize.m.
- Target app (total `^MISSING`): 11 -> 11. The appearance page's color-scheme
  and toolbar-layout previews show their miniature windows.
## Formatters and regular expressions

- Foundation (NSDateFormatter.m): NSDateFormatter with Unicode TR35
  patterns (eras, years, quarters, months, weeks, days, weekdays, periods,
  hours, minutes, seconds, fractions, zones as z/Z/O/X/x/V) both ways;
  parsing needs the whole string, narrows adjacent numeric fields to their
  width, reads zones as Z, offsets, GMT forms or abbreviations, and pivots
  two-digit years on twoDigitStartDate. The en_US date and time styles
  (with U+202F before AM/PM, as current macOS), relative "Today"/"Yesterday",
  dateFormatFromTemplate:, symbol arrays. NSByteCountFormatter (file and
  memory styles, adaptive digits, unit sets, "Zero KB", actual byte counts),
  NSDateComponentsFormatter (positional, abbreviated, short, full,
  spelled-out and brief; zero dropping and padding; maximum unit count;
  "About"/"remaining" phrases), NSRelativeDateTimeFormatter (numeric and
  named, four unit styles).
- Foundation (NSRegularExpression.m): NSRegularExpression on a backtracking
  engine over UTF-16 written here for ICU's syntax: sets with ranges,
  nesting and [:posix:] classes, \d \w \s \h \R \p{..}, anchors and word
  boundaries, captures named and numbered, back references, look-ahead and
  look-behind, atomic groups, lazy and possessive quantifiers, inline flags,
  \Q..\E, and the pattern options; a per-position step budget stops
  catastrophic backtracking. Enumeration, matches, first match,
  replacement templates ($n, ${name}, escapes), escaping.
  NSTextCheckingResult; NSDataDetector finds links (URLs, www. hosts,
  e-mail addresses as mailto:) and phone numbers.
- SDK: these classes and their option types under Apple's Swift names
  (DateFormatter.Style, NSRegularExpression.Options, ...); Formatter,
  ISO8601DateFormatter and ListFormatter named too. NSLocale and NSTimeZone
  bridge to Locale and TimeZone.
- Tests: tests/foundation/regex.m, tests/foundation/formatters.m,
  tests/swiftlib/formatters.
- Target app (total `^MISSING`): 11 -> 2 (NSXMLParser, NSXMLDocument).

## AppKit: .icns images and the application icon; SwiftUI button styles get their environment

- `NSImage initWithData:` reads icon files (.icns). Each PNG entry becomes a
  bitmap representation sized in points (ic11-ic14 and ic10 are @2x),
  largest first. The image takes the largest point size.
- `NSApp.applicationIconImage` returns the bundle's icon. A leftover
  property stub (always nil) had replaced the real getter, and the target
  app force-unwraps the icon on its last onboarding page, so it trapped.
- SwiftUI installs a button style's dynamic properties (`@Environment`,
  `@State`) before calling its `makeBody`, as it does for views. The app's
  styles read `controlSize`, `isEnabled` and theme values; Apple's inlined
  `Environment.wrappedValue` logged a runtime-issue fault for every read
  of an uninstalled one (about 2400 per run).
- Test: tests/appkit/icns.m.
- Target app (total `^MISSING`): 2 -> 2. All four onboarding pages render
  and Continue goes through to "You're all set".

## Foundation: NSThread lifecycle; _Concurrency: custom executors reachable

- NSThread now has a full lifecycle: `init`, `initWithBlock:`,
  `initWithTarget:selector:object:`, `start`, an overridable `main`,
  `cancel`, `isExecuting`, `isFinished`, `qualityOfService`,
  `threadPriority`, `stackSize`, `+exit` and `+isMultiThreaded`, plus the
  will-exit and will-become-multithreaded notifications. It used to offer
  only detached blocks. The target app subclasses NSThread for a worker
  and sets its QoS.
- `_swift_task_enqueueOnExecutor` and the `checkIsolated` /
  `isSameExclusiveExecutionContext` helpers are exported from
  `_Concurrency` (they were local symbols). The runtime looks them up by
  name to reach executors written in Swift. Actors with custom executors
  stopped with "not found" the first time a job was enqueued.
- Tests: tests/foundation/threads.m, tests/swiftlib/executors.swift.
- Target app (total `^MISSING`): 2 -> 2. "Start Using" now opens the main
  workspace window with a shell pane, whose process exits at once (next).

## libsystem: macOS login(1) for starting shells

- Exec'ing `/usr/bin/login` with macOS's non-interactive form,
  `login [-pq] [-h host] [-l] [-f] user [prog [args]]`, now does what
  macOS's login does: become the user (if needed and allowed), set HOME,
  USER, LOGNAME and SHELL (keeping the rest of the environment with -p),
  and exec the program or the user's shell. Unless -l is given it is a
  login session: argv[0] is "-name" and it starts in the home directory.
  Linux's login cannot run a program, so it exited with status 1.
  Interactive use still goes to the real login.
- Found with strace on the target app's server, which starts each terminal
  pane's shell through `login -flp`. The panes showed "Exited".
- Test: tests/c/login.c.
- Target app (total `^MISSING`): 2 -> 2. The workspace's shell pane now
  runs bash.

## XML: NSXMLParser, NSXMLDocument and XPath; NSError bridges to Error

- Foundation (NSXML.m): one XML 1.0 reader (the declaration and its
  encoding, UTF-8/UTF-16 BOMs and Latin-1, comments, processing
  instructions, CDATA, DOCTYPE with internal entity declarations, character
  and entity references, namespaces, line-end and attribute-value
  normalization) feeding NSXMLParser and the node tree. NSXMLParser calls
  its delegate as documented (namespace processing on or off, prefix
  mappings, CDATA, comments, abort) and reports well-formedness errors in
  NSXMLParserErrorDomain with libxml2's codes and the line and column.
  NSXMLNode, NSXMLElement, NSXMLDocument and NSXMLDTD: building, walking,
  attributes and namespaces, prefix resolution, string values, XMLString
  and XMLData (escaping, compact or expanded empty elements, pretty
  printing), XPath paths for nodes, whitespace-only text dropped unless
  NSXMLNodePreserveWhitespace. nodesForXPath: evaluates XPath 1.0 location
  paths with the main axes, node tests, predicates, comparisons, and/or/not
  and the common functions; prefixes resolve as declared in the document.
- SDK: XMLParser, XMLParserDelegate, XMLNode (Kind, Options), XMLElement,
  XMLDocument under Apple's Swift names. NSError now bridges to Error in
  Swift (as Apple's API notes make it), so delegate methods written with
  `Error` parameters match their protocols. CGRect's geometry functions
  are CGRect members in Swift (minX, maxY, width, insetBy, intersects,
  applying, ...), as in Apple's SDK.
- Tests: tests/foundation/xml.m, tests/swiftlib/xml, more of
  tests/swiftlib/coregraphics.
- Target app (total `^MISSING`): 2 -> 0. Every import resolves.

## AppKit: key events carry Mac characters for special keys

- Keys that type no text of their own now carry the characters a Mac
  reports. Return is "\r", Tab "\t", Delete 0x7F, Escape 0x1B, and keypad
  Enter 0x03. The arrows, Home/End, Page Up/Down, forward delete and
  F1-F12 use the function-key range (NSUpArrowFunctionKey...). With Control
  held, a letter (or @[\]^_) gives its control character in `characters`,
  while `charactersIgnoringModifiers` keeps the key's own. Before, Return
  arrived with no characters, so terminal views never sent a newline.
- `BITTEN_EVENT_DEBUG` logs each key down and the responder it goes to.
  `BITTEN_VIEW_TREE` marks flipped views.
- Checked in the target app: typing `touch <file>` and Return into its
  terminal pane creates the file (keys reach the shell through the
  terminal view, its server and the pty).
- Target app (total `^MISSING`): 2 -> 2.

## Windows stay upright: NSGraphicsContext saves the current context; drawing cannot leak states

- AppKit: +[NSGraphicsContext saveGraphicsState] and +restoreGraphicsState
  save and restore which context is current (per thread), as documented.
  Drawing that saved, switched to a bitmap context and restored used to
  restore the bitmap's state and leave one saved on the window's context;
  with the target app's terminal pane live, that left a flipped view's
  transform behind and the whole window came out upside down.
- AppKit and QuartzCore: a view's drawRect: and a layer's drawing are
  followed by dropping back to the graphics-state depth they started at
  (bitten_cg_gstate_depth / bitten_cg_restore_to_depth in CoreGraphics),
  so drawing that saves more than it restores cannot shift the views drawn
  after it; BITTEN_DEBUG names such views. A window whose context still
  starts a frame transformed gets a fresh one.
- Test: tests/appkit/drawing.m (a view leaving states saved inside a
  flipped view; offscreen drawing between save and restore).
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: modifier keys are flags-changed events; window alpha; SwiftUI watches builder reads

- Modifier keys pressed alone (key codes 54-63) arrive as
  NSEventTypeFlagsChanged, as on a Mac. Before, they were key-downs with
  no characters, which terminal views handle as typing.
- A window whose `alphaValue` is 0 is not shown, and is shown again when
  its alpha rises (panels kept ordered in but faded out).
- SwiftUI also watches @Observable reads made while building outside any
  view body (container builder closures, styles), and while laying out.
  A change to one of those rebuilds the host, as for body reads.
- Debugging: `BITTEN_EVENT_DEBUG` logs where Command keys go (a local
  monitor, the main menu, the window), windows ordered front and alpha
  changes. `BITTEN_SWIFTUI_TREE` logs observed changes.
- Found while trying the target app's shortcuts. ⌘↩ adds a pane. ⇧⌘P is
  taken by the app's local monitor, and its CommandPalettePanel, a
  separate window ordered in at launch, is stacked under the main window
  by the display (next: window styles and levels on the display).
- Target app (total `^MISSING`): 0 -> 0.

## The display page: borderless and transparent windows, window levels, order-front

- Display (display.c, page.html): bitten_display_set_style(window, flags,
  level) gives a window its look and stacking: flags 1 borderless (no
  title bar or frame), 2 transparent (the page shows through where alpha
  is below 1); level is the NSWindow level and orders windows before focus
  does (pop-ups and floating panels above normal windows). It may come
  before the window's first frame; a window is not shown until it has one.
  bitten_display_order_front(window) raises a window within its level
  without focusing it. Window messages carry flags, level and front order
  after the size (the title now starts at byte 35). Borderless windows do
  not take focus or the page title on arrival.
- Test: tests/c/display.c.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: FocusState.Binding and Section layouts; AppKit: the rest of NSTextView's text API

- `FocusState.Binding` holds the whole focus state, as in Apple's SDK.
  For a Bool state that is three scalars the app passes in registers.
  Ours was a single box pointer, so `.focused($flag)` read the flag as a
  pointer and crashed.
- `Section` has Apple's fourth stored property, `isExpanded:
  Binding<Bool>?`. The app's inlined initializers build (header, content,
  footer, isExpanded) and bit-cast it to the Section type, after checking
  the sizes match, and trapped. Added the collapsible-section initializers
  (`Section(isExpanded:content:header:)` and the titled forms). A collapsed
  section shows only its header.
- NSTextView now has alignment, base writing direction and default
  paragraph style (applied to the text and the typing attributes), plus
  `setAlignment:range:` / `setBaseWritingDirection:range:` (whole
  paragraphs) and the align actions. Also: marked/selected/link text
  attributes, the ruler and inspector-bar flags, the automatic-substitution
  getters (the setters now remember), inline prediction,
  `replaceCharactersInRange:withString:`, `setFont:range:`,
  `setTextColor:range:`, `delete:`, `undo:`/`redo:`, `attributedString`,
  `performValidatedReplacementInRange:withAttributedString:`.
- Found by opening the target app's Settings window (⌘,), which now opens
  without stopping.
- Test: tests/appkit/text.m (NSTextView settings).
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: window styles and stacking on the display

- Windows tell the display how to show them, through the other session's
  `bitten_display_set_style` (#173), sent before a present when it changes:
  - borderless when the style mask has no title bar,
  - transparent when not opaque or the background colour has alpha,
  - stacked by `level` (floating panels above normal windows).
- Ordering a window front (`orderFront:`, `makeKeyAndOrderFront:`,
  `orderFrontRegardless`) raises it on the display with
  `bitten_display_order_front`.
- The target app's ⇧⌘P command palette (a borderless floating panel) now
  appears above the workspace with its commands and shortcuts. Its
  Settings window (⌘,) opens in front of the workspace.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: safeAreaInset returns Apple's ModifiedContent

- `safeAreaInset(edge:alignment:spacing:content:)` is `@inlinable` in
  Apple's SDK, so programs see through its opaque result to
  `ModifiedContent<Self, _InsetViewModifier<V>>` and lay that type out
  themselves. Ours returned a different view type under the same opaque
  signature, so the app read garbage as the inset modifier (its settings
  sidebar's search field landed beside the list, half-width). It now
  returns exactly that ModifiedContent. Added the leading/trailing
  (`HorizontalEdge`) overload.
- To check: an app's type names (`BITTEN_SWIFTUI_DEBUG` modifier bodies)
  that contain our internal types, like `_InsetViewModifier`, come from
  functions that are inlinable in Apple's SDK. Ours must build the same
  types.
- `BITTEN_SWIFTUI_BODY=Name` prints the body type of views whose type name
  starts with Name.
- Test: tests/swiftlib/swiftui.swift `inset`.
- Target app (total `^MISSING`): 0 -> 0. Its Settings sidebar shows the
  search field above full-width sections.

## stdlib: `optional ?? optional`

- Added the `??<T>(T?, @autoclosure () -> T?) -> T?` overload. Without it,
  `a ?? b` on two Optionals picked the plain overload with T = U?. A nil
  left side became `.some(nil)` and was returned, so `b` was never
  consulted. Our frameworks are built against this stdlib and use the
  pattern. SwiftUI's overlays never passed hit tests to their content
  (`layer.hit ?? content.hit`), so buttons under any `.overlay` ignored
  clicks; the target app's settings sidebar was one. The app's own code
  inlines Apple's `??` and was not affected.
- `BITTEN_HIT_DEBUG` logs SwiftUI hosting views' hit tests.
- Test: tests/swiftlib/basics.swift `coalesce`.
- Target app (total `^MISSING`): 0 -> 0. Its settings sidebar items now
  respond to clicks.

## AppKit: segmented-control distribution; valgrind-friendly stack probes; object tracing

- NSSegmentedControl gains `segmentDistribution`, used when laying out and
  hit-testing segments. Fit uses content widths. Fill shares the extra width
  among segments without a set width. Fill-equally gives every segment the
  same width; fill-proportionally scales content widths. Also: per-segment
  menu indicators, alignment and image scaling, and spring loading. The
  target app's settings window sets the distribution.
- `___chkstk_darwin` lowers %rsp to each page before touching it. Probing
  below the stack pointer made valgrind kill the app with a "stack
  overflow" a few hundred KB into the main stack. The app now runs under
  valgrind (`--aspace-minaddr=0x200000000`) to its windows.
- Debugging: `BITTEN_TRACE_OBJ=Name` logs the allocation, destruction and
  freeing of Swift objects whose class name contains Name.
  `BITTEN_TRACE_BOX=Name` does the same for boxes of matching value types.
  Both print raw return addresses, newest first.
- Open: closing or rebuilding the app's Interface settings page crashes
  while list-row trait values (`listRowInsets` / `listRowBackground`) are
  destroyed. A box or AnyView storage they hold has already been freed
  (use after free). Isolated tests of the same patterns are clean.
- Target app (total `^MISSING`): 0 -> 0. Its Settings window opens, the
  sidebar responds, and the Interface page renders.

## SwiftUI: labelsHidden and grouped forms

- `labelsHidden()` now hides the labels of Toggle, Picker, Stepper and
  LabeledContent (it was a no-op). The target app's settings rows show
  their own text and hide the controls' labels, so each toggle repeated it.
- `formStyle(.grouped)` lays menu pickers out as label, space, control, as
  macOS settings rows do. They used to sit centred.
- Test: tests/swiftlib/swiftui.swift `labels`.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: VerticalEdge.Set is frozen (the settings use-after-free)

- Fixed the crash when the target app's settings pages are torn down.
  `VerticalEdge.Set` is `@frozen` in Apple's SDK, and ours was not, so our
  `VerticalEdge.Set.all` getter returned through an indirect buffer at
  whatever rax held. The app reads the result from eax. Its call comes
  right after `AnyView.init`, so rax was the new AnyView's storage object,
  and the getter wrote 3 into the low byte of that object's metadata
  pointer (from `listRowSeparator(_:edges: .all)`). The object crashed
  later when freed. This is the same class of bug as #157.
- Found with a hardware watchpoint. `BITTEN_WATCH_OBJ=Name` arms a
  `perf_event_open` write breakpoint (sigtrap) on the metadata word of each
  new object whose class name contains Name (the four newest). A write
  stops the writer with SIGTRAP and a crash report naming it.
- `BITTEN_HEAP_QUARANTINE=1|2|3` keeps freed memory poisoned (0xdd) instead
  of reusing it: 1 for Swift objects, 2 also raw `swift_slowDealloc`
  buffers, 3 also ObjC objects. Retains and releases of quarantined Swift
  objects are reported with backtraces.
- Dynamic-property installation refuses fields that would lie outside the
  value.
- Nested types are now in the frozen check: a nested type the app uses
  without importing its metadata accessor is frozen in Apple's SDK.
  `VerticalEdge.Set` was the only one left.
- Target app (total `^MISSING`): 0 -> 0. Settings pages (Interface, Themes,
  Terminal) open and switch without crashing.

## FocusState's real layout; availability checks see exactly macOS 15.0.0

- `FocusState<Value>` is {value, location, resetValue}, and
  `FocusState.Binding` wraps a SwiftUI `Binding<Value>` (transaction,
  location, value), as in Apple's SDK. Programs copy focus states, read the
  binding's words and release its references themselves. #174 had made the
  binding wrap the whole state, so the app released a Bool as a reference
  when opening the Shortcuts settings page. The focus box is now an
  `AnyLocation`.
- `__isOSVersionAtLeast`, `__isPlatformVersionAtLeast` and
  `_availability_version_check` compare the full version against 15.0.0.
  They compared only the major number, so `#available(macOS 15.4, *)`
  succeeded and programs called their weak imports of API added after
  15.0. The target app hit a null opaque-type descriptor
  (`_TagTraitWritingModifier`, `ForEach.create` and others).
- Test: tests/c/osversion.c.
- Target app (total `^MISSING`): 0 -> 0. Every settings page opens
  without crashing.

## Documentation: from import coverage to a visible terminal

- Refreshed the target-app and framework status. The server and window
  bind all required imports. The software Metal device produces terminal
  frames; drawing those frames into the AppKit window is a separate step.
- Documented how to choose the browser or X11 display, and separated the
  Docker shader-compiler gap and first-launch failures from missing imports.

## SwiftUI: Form scrolls and fills, rows from the top

- `Form` is a vertical scroll view filling its space, with its rows from
  the top and as wide as the form, as on macOS. It was a padded stack, so a
  short settings page (the target app's Developer page) sat vertically
  centred.
- Debugging: `BITTEN_SWIFTUI_TREE` shows text nodes' strings and logs host
  invalidations. `BITTEN_DISPLAY_DEBUG` logs each window display with its
  title.
- Target app (total `^MISSING`): 0 -> 0.

## Swift: dynamic casts between tuple types

- `swift_dynamicCast` now casts a tuple to another tuple type, as Apple's
  runtime does (`tryCastToTuple`). The element counts must match, and so
  must every label that both sides have, so `(Int, String)` casts to
  `(x: Int, y: String)` and back, `(x:, y:)` does not cast to `(a:, b:)`,
  and a partly labeled tuple matches on the labels it has. Each element is
  cast into the target's offset with the general cast, so `(Any, Any)` casts
  to `(Int, String)`. When an element fails, the elements already cast are
  destroyed.
- Fixes the target app's crash on "Skip for now" in onboarding: it casts
  an unlabeled `(TabID, BlockID)` to `(tabID:, blockID:)`.
- Test: tests/swiftlib/tuplecasts.swift (labels, element-wise casts,
  failure cleanup).
- Target app (total `^MISSING`): 0 -> 0. "Skip for now" goes to the
  workspace.

## AppKit: layer contents in windows; a Metal present redraws the window

- Layer-backed views now draw their backing layer's `contents` image,
  after the background and before `drawRect:`, placed by
  `contentsGravity` and `contentsScale` and upright in flipped views.
  Until now only sublayers that were not views drew their contents, so a
  view whose layer was a CAMetalLayer showed nothing. CALayer's own
  rendering and AppKit share one helper, `-_bn_drawContents:inRect:flipped:`.
- Presenting a CAMetalLayer drawable marks the nearest view up the layer
  tree as needing display, so the window redraws at the rate the program
  presents. Before, it only set the layer's own needs-display flag, which
  nothing read.
- Test: tests/appkit/contents.m (stretched, flipped and bottom-left
  scale-2 contents; a CAMetalLayer-backed view that presents a cleared
  drawable and shows up with no display call from the test).
- Open: `contentsRect` and IOSurface contents are not drawn. A custom
  `makeBackingLayer` layer gets no bounds from its view, so
  `nextDrawable` needs `drawableSize` set (the target app sets it).
- Target app (total `^MISSING`): 0 -> 0. Its terminal surface now shows
  the frames its Metal renderer presents: the prompt, typed commands and
  their output, and the cursor.

## Foundation: NSData no-copy initialisers and rangeOfData (the update-check crash)

- Fixed the target app dying about 10 s after its first launch. Its
  update check calls `+[NSData dataWithBytesNoCopy:length:freeWhenDone:]`,
  which NSData did not have, and right after that
  `-[NSData rangeOfData:options:range:]`, which it did not have either.
- `dataWithBytesNoCopy:length:`, `…freeWhenDone:`, and
  `initWithBytesNoCopy:length:`, `…freeWhenDone:` and `…deallocator:`. NSData
  borrows the caller's buffer and gives it back exactly once when the data
  is destroyed: `free()` for freeWhenDone, the deallocator block, or nothing.
  NSMutableData copies the bytes, so it can grow, and gives the buffer back
  straight away.
- CoreFoundation gains `CFDataCreateWithBytesNoCopy` (kCFAllocatorNull
  borrows, any other deallocator frees) and the private
  `bitten_cf_data_create_no_copy`, which takes a release callback for the
  block case. `kCFAllocatorMalloc` and `kCFAllocatorNull` are in the SDK
  header now.
- `rangeOfData:options:range:` handles backwards and anchored searches.
- Tests: tests/foundation/nocopy.m, tests/foundation/datasearch.m.
- Target app (total `^MISSING`): 0 -> 0.

## Docker: the Metal shader compiler in the test stage and the runtime image

- `docker build --target test .` failed `tests/metal/render` ("tools/metal-compile.py
  not found"). `find_tool()` looks for the compiler next to mrun
  (`<mrun dir>/../tools` or `<mrun dir>/tools`) or in
  `/usr/local/lib/bitten/tools`. In the image mrun is `/out/mrun` and the
  sources are in `/src`, so none of those existed.
- `make` now stages `tools/metal-compile.py` and `tools/metal-runtime.c` in
  `$(BUILD)/tools`, next to mrun as `root/` already is. Any build tree
  compiles Metal libraries, including one away from the sources.
- The runtime image copies `/out/tools` to `/usr/local/lib/bitten/tools` and
  installs Debian's clang, libc6-dev and binutils. clang reads Apple's AIR
  and links the shaders' shared object. Without them an app's renderer
  could not compile its shaders in the shipped container. The apt layer
  grows to about 524 MB (the image is 835 MB on disk).
- The "not found" error names where it looked and `BITTEN_METAL_COMPILER`.
- Tests: `tests/metal/staged.sh` (in `make check`) runs the render test
  with a copy of mrun and `$(BUILD)/tools` in a directory with no source
  tree beside it, on a cold shader cache. `tests/e2e/docker-metal.sh
  [image]` runs the same render test in the runtime image as its user.
- Target app (total `^MISSING`): 0 -> 0. In `docker run` its renderer
  compiles its `default.metallib` and builds its 5 pipelines.

## Foundation: the rest of what the update framework calls

- The target app survives its first launch on a fresh HOME. Its update
  framework went on from the no-copy NSData call (#188) to
  `-[NSString enumerateLinesUsingBlock:]` and died there. This time every
  selector the framework references was checked against the classes bitten
  registers, and the Foundation ones were filled in together.
- NSString: `enumerateSubstringsInRange:options:usingBlock:` (lines,
  paragraphs, composed characters, words, sentences; reverse;
  substring-not-required), `enumerateLinesUsingBlock:`,
  `stringByAddingPercentEncodingWithAllowedCharacters:`,
  `stringByRemovingPercentEncoding`, and reading and writing through URLs.
- NSCharacterSet: the six `URL…AllowedCharacterSet` sets.
- NSURL: `URLWithString:relativeToURL:` (RFC 3986 resolution, returned as
  an absolute URL), `URLByAppendingPathComponent:isDirectory:`,
  `URLByAppendingPathExtension:`, `URLByDeletingPathExtension`,
  `URLByStandardizingPath`, `URLByResolvingSymlinksInPath`,
  `fileSystemRepresentation`, `getFileSystemRepresentation:maxLength:`,
  `initFileURLWithFileSystemRepresentation:isDirectory:relativeToURL:`, and
  `getResourceValue:forKey:error:` / `resourceValuesForKeys:error:` (names,
  kinds, sizes, dates, access and package flags, from lstat/stat).
- NSFileManager: `enumeratorAtPath:` and
  `enumeratorAtURL:includingPropertiesForKeys:options:errorHandler:`, with a
  lazy NSDirectoryEnumerator (`skipDescendants`, `level`, file attributes).
- NSData: `dataWithContentsOfFile:options:error:`, the `…ContentsOfURL:`
  forms, `writeToURL:atomically:`, `writeToFile:options:error:` and
  `writeToURL:options:error:`.
- Smaller ones: `arrayByAddingObjectsFromArray:`,
  `dictionaryWithObjects:forKeys:`, NSNumber `shortValue` and
  `unsignedShortValue`, NSBundle `preferredLocalizationsFromArray:` and
  `URLForAuxiliaryExecutable:`, NSProcessInfo `isMacCatalystApp` and
  `isiOSAppOnMac`.
- AppKit settings the update alert sets: NSWindow
  `autorecalculatesKeyViewLoop` and `allowsToolTipsWhenApplicationIsInactive`,
  NSWindowController `shouldCascadeWindows`, NSTextView
  `usesAdaptiveColorMappingForDarkAppearance`.
- Test: tests/foundation/sparkle.m.

## AppKit: the session picker popup stays open; full-size content windows

- `NSApp.currentEvent` is the event being dispatched; it was always nil.
  The target app's click-outside monitor reads it when it shows its session
  picker, to skip the mouse-up of the click that opened it. Without it, that
  mouse-up dismissed the popup at once.
- Windows with `NSWindowStyleMaskFullSizeContentView` tell the display
  (style flag 4) to lay the title bar over the content's top instead of
  above it, and flag 8 hides the title text (`titleVisibility`). The display
  had pushed such content 28 points below where AppKit placed it, so clicks
  and screen-coordinate checks were off by the title bar's height. The target
  app's tabs now sit beside the window buttons, as on macOS.
- `NSGraphicsContext` keeps its drawing state (compositing operation as
  the CG blend mode, image interpolation, antialiasing, pattern phase,
  rendering intent). A closed window's display style is sent again when it
  comes back.
- Debugging: `BITTEN_EVENT_DEBUG` logs display mouse events with window and
  screen points, plus the callers that make a window key or change its alpha.
  `BITTEN_DISPLAY_DEBUG` counts each presented frame's non-transparent
  pixels. `BITTEN_NOTIFICATION_DEBUG` logs every posted notification.

- Target app (total `^MISSING`): 0 -> 0.

## Target app: the CLI helper's exit status 1, and a test for reading its output

- On a fresh HOME the target app logs "Rex CLI helper exited unexpectedly
  ... status=1". That is its first `server status --json` probe. The CLI
  answers "rex server is not running" with exit 1, which is correct when no
  server runs yet. The app then runs `server start`, and the server comes up
  through bitten's launchctl (bootout, bootstrap, kickstart, print). This
  happens on the host and in the container, where the socket is
  `~/Library/Application Support/rex/server.sock`. bitten does not cause the
  exit status.
- The app stopped right after this because of unimplemented methods it
  calls on the helper's output and endpoint. The NSData no-copy entry, the
  update-framework selectors entry and the tuple cast entry above added
  them, and that is what moves it past "Creating Session…".
- Test: tests/foundation/helperoutput.m covers that path without the app.
  It splits piped-output bytes into lines with `rangeOfData:options:range:`
  (forward, backwards, anchored, out of range) and with
  `enumerateLinesUsingBlock:` (\n, \r\n, stop, empty). It also resolves
  an endpoint with `URLWithString:relativeToURL:`, including every RFC 3986
  section 5.4 normal example.
- Target app (total `^MISSING`): 0 -> 0. Ran `docker run ... bitten run`
  (browser display) on main: onboarding appears, "Skip for now" opens a zsh
  terminal, and `echo hi` typed in the window prints `hi` in the window.

## Foundation/AppKit: struct values through key-value coding; layer geometry

- `setValue:forKey:` and `valueForKey:` now handle struct and other
  non-object values (CGRect, NSRange, short) through an invocation, boxed
  in `NSValue`. Before, a struct setter received the NSValue pointer as its
  bytes, and AppKit sets backing layers' bounds that way, so every layer had
  garbage bounds. Added `NSGetSizeAndAlignment` and `-[NSValue
  getValue:size:]`; NSValue sizes any struct encoding.
- A view's backing layer follows the view's bounds and frame (its position
  is now set too). The target app reads `layer.frame` to place its tab-bar
  selection surfaces. With garbage frames, a grey bar sat at the window's
  top-left; now the tab group's capsule and the selected tab's pill show as
  on macOS.
- `NSView.alphaValue` fades a view and its subviews when drawn, together
  with its layer's opacity.
- CALayer key paths into its structs, as Core Animation has them:
  `transform.scale` / `.rotation` / `.translation` (with `.x .y .z`), and
  geometry fields such as `position.x` and `bounds.size.width`.
- `-[NSWindow endEditingFor:]` (the activity popup called it on close).
- Debugging: `BITTEN_FRAME_DEBUG=ClassName` logs frame-origin and alpha
  changes of matching views, with callers.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: x86-64 text alignment values; text fields bezeled, not bordered

- `NSTextAlignment` uses the x86-64 macOS values (Right 1, Center 2). The
  iOS order (Center 1, Right 2) applies only on arm64. Centred labels in the
  target app, such as the activity popup's "No processes are reporting
  activity", were drawn right-aligned.
- A text field made in code is bezeled and not bordered, and setting either
  property clears the other, as in AppKit. The app's filter field turns off
  only the bezel and background, so it kept a border and its text was
  clipped by the border insets.
- `BITTEN_VIEW_TREE` shows text fields' strings, bezel, border, background
  and font.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: tracking areas deliver mouse entered, exited and moved

- As the mouse moves or drags over a window, tracking areas it enters or
  leaves tell their owners (`mouseEntered:` / `mouseExited:`, `cursorUpdate:`
  on entry), and areas with `NSTrackingMouseMoved` get `mouseMoved:`.
  `NSTrackingInVisibleRect` areas follow the view. Events carry their
  `trackingArea` and `userData`.
- Views get `updateTrackingAreas` when they join a window or change size,
  where most programs set up their areas.
- A plain mouse move goes to the first responder only when the window
  accepts mouse-moved events, as in AppKit. It used to go to the view under
  the mouse, on top of the tracking areas.
- In the target app, hover now works for pane headers, chrome buttons and
  tooltips, and the pane header's split button splits the pane into a
  second shell.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: onHover and onContinuousHover

- Hover regions report the pointer entering, moving in and leaving them.
  Covered: `onHover` (built by Apple's inlined code as
  `_HoverRegionModifier`) and `onContinuousHover` (with points local to the
  region). The hosting view keeps a tracking area over itself and matches
  regions by their place in the tree, which survives rebuilds. Both used to
  be no-ops.
- Debugging: `BITTEN_SWIFTUI_TREE` shows frame modifiers' min/ideal/max.
  The Terminal settings page's "Font style" column is squeezed because the
  other columns use the target app's fixed widths (a 45-point field, a
  19-point icon, a stepper), and the Settings window opens at its 720-point
  minimum.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: key-window changes, keys to the key window, Escape up the chain

- Key status changes as in AppKit. The window losing it gets
  `resignKeyWindow`, its delegate's `windowDidResignKey:` and
  `NSWindowDidResignKeyNotification`. The new key window gets the matching
  "become" messages. A key window that is ordered out or closed passes key
  status to the frontmost titled window. Before, other windows were just
  marked not key, with no notification, and making the key window key again
  re-posted. The target app's session picker now closes when another of its
  panels (the remote-host prompt) takes key status.
- Key events go to the key window, whichever window the display last
  focused. Typing into the app's popups (the session picker's filter, the
  activity filter) used to go to the main window.
- NSTextView no longer swallows `cancelOperation:`. Escape travels up the
  responder chain (after the delegate's `textView:doCommandBySelector:`),
  so the app's search fields clear on the first Escape and close their
  popup on the second.
- Debugging: `BITTEN_EVENT_DEBUG` logs key commands and the responders that
  handle them.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: switch knobs and checkmarks; centred unavailable-content text

- Toggles draw their marks as macOS does. A switch is a track with a white
  knob at the end it is set to (it had no knob, so on and off differed only
  in colour). A checkbox that is on shows a white check.
- `ContentUnavailableView` centres its title and description lines. A
  wrapped description, such as the target app's "No Remote Hosts" text, had
  its second line at the left.
- Target app (total `^MISSING`): 0 -> 0.

## CoreGraphics: fast paths for 8-bit colour; layer contents and actions in debug output

- The idle target app spent about 77% of a core on its main thread. Each
  terminal present (the cursor blink, about 1.7 a second) redraws the whole
  window in software, and every pixel went through double-precision
  `cg_read_pixel` / `cg_blend_pixel` / `cg_write_pixel`. Three exact fast
  paths for 4-byte colour surfaces bring that to about 64%:
  - source-over blends straight on the bytes;
  - opaque solid fills store fully covered pixels directly;
  - images made from 8-bit colour data reorder bytes (premultiplying straight
    alpha with the same rounding, ⌊(2ca + 255) / 510⌋) without floats.
- Still to do: redraw only what changed (the terminal view's rect on a
  present), and bound the rasterizer's scan by the clip. Most of the
  remaining time is translucent fills, clip intersection and transparency
  layers over the whole window.
- Debugging:
  - `BITTEN_VIEW_TREE` shows layer contents sizes and gravity.
  - `BITTEN_EVENT_DEBUG` logs `sendAction:to:from:` targets.
  - `BITTEN_VIEW_TREE` showed that an inactive terminal pane's dimmed
    background stops above the bottom padding. That is inside the
    renderer's frame (the contents image is full size), and was handed to
    the Metal/terminal owner.
- Target app (total `^MISSING`): 0 -> 0.

## Partial window redraws; CoreGraphics clip boxes; stable sorting

- A view whose layer shows a presented image (the terminal's Metal frames)
  compares each new image with the last. Only the pixels that changed are
  invalidated (none for an identical frame), and the window repaints just
  that rect over its previous frame. Every other invalidation still
  repaints everything. A cursor blink now repaints an 11×18 rect instead
  of the window. The idle target app went from about 64% of a core to 23%.
- CoreGraphics clip masks carry the box where they can be non-zero. Fills,
  images and gradients scan only rows and columns inside it, clip paths are
  rasterized within the current clip, intersections visit only the new
  mask's box, and transparency layers composite only the clip's box.
  Results are unchanged; work outside the clip is skipped.
- Foundation:
  - Array sorts are stable, as Apple's are; they used plain `qsort`.
  - Added `sortedArrayWithOptions:usingComparator:` and
    `sortWithOptions:usingComparator:`, with `NSSortOptions`.
  - Added NSDictionary's `keysSortedByValueUsingSelector:`,
    `keysSortedByValueUsingComparator:` and
    `keysSortedByValueWithOptions:usingComparator:`.
- Debugging:
  - `BITTEN_DRAW_PROFILE` prints the time each view class takes to paint.
  - `BITTEN_DISPLAY_DEBUG` logs partial frames.
  - `BITTEN_VIEW_TREE=2` adds layer background, corner, border, shadow and
    filters.
- What remains in the idle app is sending the whole frame to the display,
  and the terminal renderer redrawing its whole drawable.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: pop-up and context menus on screen

- Menus show in a window of their own at the pop-up menu level. Before,
  they had no window: a pop-up only told the delegate it opened and closed.
  - Each row shows its title, image, checkmark or mixed state, and key
    equivalent (⌃⌥⇧⌘ glyphs), or a submenu arrow. Separators are drawn and
    disabled items are greyed.
  - The row under the pointer highlights through a tracking area. Hovering
    a submenu row opens the submenu beside it.
  - The arrow keys move through enabled rows, Return or a click picks an
    item and sends its action, and Escape or a click outside closes the
    menu.
  - Items are enabled as AppKit's automatic validation decides: a target
    for the action, and `validateMenuItem:`.
- `popUpMenuPositioningItem:atLocation:inView:` and `popUpContextMenu:`
  show the menu and return at once (AppKit tracks it in a nested loop
  there). The chosen action and `menuDidClose:` come when the menu is used.
- NSView's `rightMouseDown:` shows `menuForEvent:` as AppKit does. The
  target app's terminal context menu (Copy, Paste, Split, Float, Zoom,
  Close Pane, Reset Terminal) opens and its items work.
- `NSMenuItem.menu` and `NSMenu.supermenu` are kept; they were always nil.
  Separators are the items made by `+separatorItem`; any untitled item
  without an action used to count as one.
- SDK: function-key characters (`NSUpArrowFunctionKey`…) and
  `menuForEvent:`.
- Target app (total `^MISSING`): 0 -> 0.

## Display: partial frames; Metal pass traces; the dimmed-pane strip explained

- `bitten_display_present_rect` presents only a changed rect of a window's
  bitmap. Only that part is converted, and viewers that missed only partial
  updates get a new message 3 (a frame's header, the rect, its pixels).
  - Each window keeps up to 16 changed rects since its last full frame, so
    a viewer gets their union.
  - A first frame, a new size, style changes and order-front still send
    the whole frame, as does a viewer that is further behind.
  - The page draws message 3 over the canvas.
- AppKit presents partial frames this way. The idle target app (cursor
  blink) went from about 23% of a core to 8%.
- `BITTEN_METAL_DEBUG` traces render passes (target, load action, clear
  colour), viewports, scissors and draws.
- The strip at the bottom of a dimmed terminal pane is the target app's
  doing.
  - Each pass clears to white, and `cell_bg_fragment` extends cell
    backgrounds into the padding only on the sides the app's uniforms ask
    for. Its padding-extend byte (0x30 or 0x31) never sets "down".
  - The bottom padding keeps the clear colour, as it would on macOS.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: menu items' action selector; fatal errors can trap

- SwiftUI's main-menu items targeted `#selector(_MenuActionTarget.perform(_:))`.
  NSObject's `-performSelector:` also imports to Swift as `perform(_:)`, and
  the selector was that one, so performing an item sent the menu item as
  a selector. The method is now `performMenuAction:`.
  - The target app performs its Settings item itself (`item.menu`,
    `update`, `performActionForItem(at:)`). Since `NSMenuItem.menu` stopped
    being nil (#201), ⌘, crashed with an unrecognized garbage selector.
    Settings opens again.
- `dx_fatal` traps when `BITTEN_CRASH_REPORT` is set, so a fatal error (an
  unrecognized selector) gets a crash report with a backtrace.
- Debugging:
  - `BITTEN_WINDOW_DEBUG` logs window creation and frame changes with
    callers.
  - `BITTEN_EVENT_DEBUG` logs menu items performed by index.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: view controllers hear their views appear and disappear

- `viewWillAppear`/`viewDidAppear` and `viewWillDisappear`/`viewDidDisappear`
  are called. A controller's view knows its controller. The callbacks fire
  when the view joins or leaves a visible window, and when that window is
  ordered in, out or closed, parents first and once each way. They were
  never called before.
- The target app's Settings window installs its initial page on
  appearance, so it used to open with an empty detail pane. It now opens on
  the Server page.
  - Settings still opens at its 720-point minimum, as it would on a Mac:
    the window is sized from its content before the page is added. The
    Terminal page's squeezed "Font style" column follows from that and the
    app's fixed field widths.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit/SwiftUI: dark mode follows the appearance

- System colours that change with the appearance are dynamic:
  `labelColor`, `secondaryLabelColor`, `textColor`, `textBackgroundColor`,
  `windowBackgroundColor`, `controlBackgroundColor` and `separatorColor`.
  They were fixed light values, so window backgrounds and AppKit text
  stayed light.
- Each view draws with its effective appearance current, and the window
  background is filled in the window's. Dynamic colours used to resolve
  for the application's appearance everywhere.
- Setting the appearance of the application, a window or a view tells the
  affected views (`viewDidChangeEffectiveAppearance`), marks them for
  display and redraws. The application's appearance has a real setter.
- Views that want `updateLayer` get it, in their appearance, before their
  layer is painted. Appearance-dependent layer colours set there now
  refresh.
- SwiftUI hosting views take their `colorScheme` from their effective
  appearance and rebuild when it changes. It was always light, so
  `.primary` text stayed dark on dark backgrounds.
- Template images in image views and buttons draw in the tint colour, or
  the label colour of the appearance. They drew as they were (black).
- A window asked to display while it is drawing (a view setting the
  window's appearance as it draws) displays after the frame. It used to
  draw re-entrantly and free the context in use.
- The drawing appearance is retained per thread.
- In the target app, switching Settings → Interface between Light and Dark
  now changes the whole app live: windows, Settings, the toolbar icons.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: menu pickers pop up their options

- A `Picker` in the menu style shows its options as a pop-up menu (the
  AppKit menus of #201). The titles are the options' text, the current one
  is checked and placed over the picker, and choosing one sets the
  selection. Clicking used to cycle to the next option.
  - In the target app, Settings → Interface → Toolbar behavior offers
    Always show, Show on hover and Hidden. Choosing Hidden hides the tab
    bar.
- `NSMenu.popUpMenuPositioningItem:atLocation:inView:` has its Swift name,
  `popUp(positioning:at:in:)`.
- The light bezel on bordered buttons in dark mode was a colour-scheme
  problem, fixed by #205.
- Target app (total `^MISSING`): 0 -> 0.

## Display: a page that connects stacks windows as the program left them

- The page stacks windows in the order their first frames arrive, and the
  server sent them newest window first. A page that connected or
  reconnected put the newest window (Settings) behind older ones (the main
  window). Its clicks then went to the window underneath.
- A client's first sync now sends windows back to front, by their
  order-front count.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit/SwiftUI: key equivalents reach views first; focus reaches platform views

- A command key goes to the key window's views (`performKeyEquivalent:`,
  offered to each visible subview) before the main menu, as in AppKit. A
  shortcut recorder or a button's key equivalent takes it first. NSView
  and NSWindow implement `performKeyEquivalent:`.
- A SwiftUI `.focused(...)` binding that is set makes the focused
  representable's AppKit view the window's first responder, or the first
  view inside it that accepts it.
- In the target app, Settings → Shortcuts records a shortcut once its
  field is clicked; ⌘N was recorded back for New Window.
- Debugging:
  - `BITTEN_EVENT_DEBUG` logs first-responder changes with callers.
  - `BITTEN_METHODS=ClassName` lists a matching view class's own methods
    when it joins a window.
- Target app (total `^MISSING`): 0 -> 0.

## Debugging: a view class's methods and stored properties

- `BITTEN_METHODS=ClassName` now prints the implementation address of each
  of the matching class's own methods. It also prints its ivars (Swift
  stored properties, with their runtime offsets and first byte) when the
  view joins a window and again a main-queue turn later.
- With it, and gdb breakpoints on the target app's code, the shortcut
  recorder in Settings → Shortcuts was checked. It begins recording on one
  click (it makes itself first responder from `viewDidMoveToWindow`, a turn
  later) and records ⌘N, now that command keys reach views first (#208).
  The Swift field offsets it reads were slid correctly by the runtime.
- Target app (total `^MISSING`): 0 -> 0.

## Window management: resize grip, zoom, minimise to a dock

- The display page gives resizable windows a grip at the bottom right.
  Dragging it sends `resize` (throttled to one per animation frame), and
  AppKit keeps the window's top left corner where it was. The yellow and
  green title-bar dots now send `miniaturize` and `zoom` (events 11 and
  12), and are grey when the window can't do either.
- `_bn_sendStyle` adds style flags 16 (resizable), 32 (miniaturizable),
  64 (zoomable) and 128 (miniaturized), taken from the style mask.
- `-[NSWindow miniaturize:]` hides the window but leaves it with the
  display, which shows it as a chip in a dock along the bottom of the page.
  Clicking the chip sends `deminiaturize` (event 13). Both directions pass
  key status on and post the will/did (de)miniaturize notifications, and
  `NSWindowWillMiniaturizeNotification` is now defined.
- Checked in the target app: the main window resizes from the grip, zooms,
  and minimises to a chip and comes back. Full redraws during a resize are
  slow, about 0.3–1 s each, and most of that time is CG compositing
  (`cg_blend_pixel`, `cg_read_pixel` in transparency layers).
- Target app (total `^MISSING`): 0 -> 0.

## CoreGraphics: CGRect members of a rectangle with negative extents

- The Swift CoreGraphics fixture checks `minX`, `midX`, `maxX`, `minY`,
  `midY` and `maxY` on a rectangle whose width and height are negative.
  They come from the standardized rectangle, as on macOS. Test only; the
  getters are the `swift_name` ones from #169. Salvaged from #164.

## Images drawn by a handler composite in their own buffer

- `-[NSImage drawInRect:]` now runs an image's drawing handler inside a
  transparency layer clipped to the image. Before, the handler drew
  straight into the destination. Apps tint a symbol by drawing it and then
  filling the image's rect source-atop, so that fill landed on whatever was
  behind the image. In the target app's command palette (⇧⌘P), each
  chevron and the search magnifier sat in a dark box, and the selected
  row's chevron was a solid white square. They now draw as plain glyphs.
  tests/appkit/compositing.m covers this.
- `BITTEN_SYMBOL_DEBUG=1` prints each system symbol name once as it is
  drawn (noting names drawn as a stand-in), and any SwiftUI named image
  that falls back to the placeholder.

- Target app (total `^MISSING`): 0 -> 0.

## The first responder leaving its window hands over to the window

- When a view that is its window's first responder leaves the window
  (removed, or inside a removed parent), the window becomes first
  responder, as on macOS. The view is asked to resign first and goes
  either way (`-[NSWindow _bn_dropFirstResponder]`).
- In the target app, switching back to an earlier tab with ⌃⇧Tab (or
  closing the current tab) used to show "Terminal Failed: The presented
  window does not contain block …". The removed tab's terminal stayed
  first responder, and the app looked its block up in the newly presented
  tab. Clicking a tab worked, because the click moved first responder
  first. Both keyboard paths now show the tab's panes.
  tests/appkit/basics.m covers this.
- Target app (total `^MISSING`): 0 -> 0.

## Split symbols: columns by rows

- `rectangle.split.CxR` symbols are drawn as C columns by R rows.
  `split.2x1` is side by side and `split.1x2` one above the other. Before,
  every split had a single vertical divider, so the target app's pane
  menu showed Split Down/Up with the same icon as Split Right/Left.
  tests/appkit/symbols.m covers both.
- Target app (total `^MISSING`): 0 -> 0.

## Observation: nested tracking reports to the tracking around it

- `withObservationTracking` merges what a nested tracking read into the
  enclosing tracking, as Swift's Observation does. A change to a property
  read only inside the inner closure now fires both onChange handlers.
  Before, only the inner one fired. tests/swiftlib/handoff.swift covers
  it. In the target app idle CPU is unchanged (16–17% with a viewer
  connected).
- Checked along the way: the target app's Zoom Pane / Restore Pane work.
  They just take several seconds while full redraws are slow.
- Target app (total `^MISSING`): 0 -> 0.

## Plain buttons offer their label the height they are offered

- A button that isn't bordered now proposes its label the height it is
  offered, as it already did for width. A label that takes all the room
  (`.frame(maxWidth: .infinity, maxHeight: .infinity)`) fills its share of
  a stack in both directions. Bordered buttons keep their bezel height.
- In the target app's Settings → Notifications, the Notification position
  picker (a 3×2 grid of capsule buttons in a 112×64 frame) had both rows
  squeezed together in the middle. The top row now sits at the top and
  the bottom row at the bottom. tests/swiftlib/swiftui.swift (`flexrows`)
  covers this.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: timelines stop when paused or gone

- A `TimelineView` with `.animation(paused: true)` runs no timer. A
  timeline that leaves the tree stops its timer; it used to keep firing,
  every 1/30 s for the life of the process.
- Each tick rebuilt the tree of every hosting view and redrew every
  window in software. In the target app, a timeline from its loading
  screen kept the main window redrawing 3–4 times a second after the
  screen was gone: 90–100% CPU while idle. Clicks that straddled one of
  those rebuilds were lost.
- Test: `tests/swiftlib/swiftui.swift` (timelines): a running timeline
  rebuilds, a paused one does not, and one removed from the tree stops.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: a write while the tree is rebuilt does not rebuild it again

- Observation registered by a tree that has since been rebuilt fires when
  a property it read changes, even after the tree is gone. A view that
  stores into a model while it is created (an initialiser storing what it
  was given) did that on every rebuild, so every rebuild asked for
  another, without end.
- A hosting view now counts its builds. A change seen by an earlier
  build's observation is ignored. Writes from outside the build, or to
  properties the current build has read, still rebuild.
- In the target app, the main window's content stored its presentation
  into its model on every rebuild, which kept the window rebuilding and
  redrawing at the rate it could draw.
- Debugging: `BITTEN_OBSERVATION_DEBUG` logs each write that fires a
  tracked change, with its key path.
- Test: `tests/swiftlib/swiftui.swift` (rebuildwrites).
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: a click survives a rebuild between press and release

- The tree is rebuilt whenever state changes, and a release used to tap a
  control only if it found the same node the press found. A rebuild in
  between (state changing while the button was held, or a timer) lost the
  click. A release now taps the node at the same place in the new tree.
- In the target app, onboarding's "Skip for now" did nothing while the
  window kept rebuilding.
- Test: `tests/swiftlib/swiftui.swift` (pressrebuild).
- Target app (total `^MISSING`): 0 -> 0.

## Display: frames convert with integers

- Windows hand the display premultiplied 8-bit BGRA, and the page wants
  straight RGBA. Each pixel went through CoreGraphics' general reader as
  doubles. 8-bit colour with alpha now converts with integer arithmetic,
  with the same result: rounded colour / alpha.
- A 1087x700 frame: 65 ms -> 6.3 ms (`tests/c/display.c` reports it). In
  the target app this was about a quarter of the CPU spent redrawing a
  window.
- Test: `tests/c/display.c` checks the conversion over 16 alphas
  against the old formula.

## Clicks in text views, the standard Edit menu, validated key equivalents

- NSTextView now maps points to text:
  - `characterIndexForInsertionAtPoint:` is new.
  - `characterIndexForPoint:` was a stub; it now converts from the screen.
  - A click places the insertion point, shift-click extends the
    selection, a double click selects the word, and dragging selects.
  - In the target app, clicking Settings → Search Settings used to crash:
    its text view subclass calls `characterIndexForInsertionAtPoint:`
    from `mouseDown:`.
- SwiftUI's default Edit menu has the standard items, sent to the first
  responder: Undo/Redo, Cut/Copy/Paste, Paste and Match Style, Delete and
  Select All. ⌘A selects all in the settings search field, and ⌘C/⌘V
  copy from it and paste into a terminal pane.
- Menus validate an item before its key equivalent fires, as AppKit's
  auto-enabling does. The item must have a target (its own, or along the
  responder chain) that takes its action, and that target's
  `validateMenuItem:` / `validateUserInterfaceItem:` must agree. A
  shortcut nothing can perform passes on to the window instead of being
  swallowed.
- Tests: tests/appkit/text.m (points, clicks, word selection),
  tests/appkit/basics.m (validation).

- Target app (total `^MISSING`): 0 -> 0.

## Metal: no reference counting per pixel

- The rasteriser read the pipeline into a strong local for every
  fragment, so each pixel cost a retain and a release, both through the
  locked side table. It is unretained now (the encoder holds the
  pipeline).
- A 1024x640 blended pass: 206 ms -> 118 ms (`tests/metal/render.m`
  reports it). In the target app, the terminal's idle redraws (a cursor
  blink) cost 72% CPU before this and the SwiftUI fixes, and 23% after.
- Target app (total `^MISSING`): 0 -> 0.

## Foundation: bookmarks; NSString getFileSystemRepresentation:maxLength:

- `-[NSURL bookmarkDataWithOptions:includingResourceValuesForKeys:relativeToURL:error:]`,
  `+URLByResolvingBookmarkData:options:relativeToURL:bookmarkDataIsStale:error:`
  and its initialiser: a bookmark holds the file's URL, and resolves while
  the file exists. Security-scoped access always succeeds.
- `-[NSString getFileSystemRepresentation:maxLength:]`.
- The target app's update framework calls both after it downloads an
  update. Its first launch with an empty home died there, about 35 s in.
- Test: `tests/foundation/sparkle.m`.
- Target app (total `^MISSING`): 0 -> 0.

## Intel macOS jq: file queries and extended libm

- The upstream jq 1.8.1 Mach-O reported its version but aborted before
  evaluating even a basic expression, at the unimplemented `pathconf`.
  `pathconf` and `fpathconf` translate Darwin POSIX selector values,
  preserve guest errno for indeterminate results, and report unsupported
  Darwin-only selectors with EINVAL.
- `fdopen$DARWIN_EXTSN` shares the stdio implementation, with translated
  errno on failure. Additional x86-64 libm exports include the gamma,
  Bessel, error, inverse hyperbolic, and floating-point helper functions
  imported by jq.
- Tests: `tests/c/files.c`, `tests/c/libm_ext.c`, and opt-in
  `tests/e2e/jq-macho.sh` with the unmodified upstream executable.
  jq imports: 22 missing -> 0. JSON stdin, file input, regular expression
  captures, and extended math run without stubs. From #167.
- Target app: not rechecked; the change only adds exports.

## Thread-local destruction for Intel macOS ripgrep

- The upstream ripgrep 16.0.0 Intel Mac executable searched successfully
  with one worker but aborted on `_tlv_atexit` when given four workers.
  Register Mach-O thread-local callbacks with glibc so they run in
  reverse order while Bitten's TLV storage is still live.
- The Mach-O lifecycle test checks both worker return and process exit.
  The upstream ripgrep fixture checks recursion, ignore rules and no-match
  status; both one and four workers pass. Unused unwind imports remain
  unsupported. From #168.
- Target app: not rechecked; the change only adds an export.

## Build: a failed libSystem stub generation fails the build

- `tools/gen-tbd.sh` read `mrun --list-exports` through a pipeline, so a
  failing mrun still produced a stub with no exports and exit status 0.
  It now captures the list first and fails with it. The Makefile writes
  the stub to a temporary file and moves it into place only on success,
  so a failure leaves nothing a later `make` would take as current.
- Test: `tests/gen-tbd.sh`, run by `make check`, uses an mrun that fails.
  From #55.
- Target app (total `^MISSING`): unaffected; build tooling only.

## Keyboard shortcuts on buttons, and unhandled keys reaching the window

- SwiftUI performs a button's `keyboardShortcut`. The hosting view's
  `performKeyEquivalent(with:)` finds the enabled button whose shortcut
  matches the key: ⌘ shortcuts, Return for `.defaultAction` (Enter too),
  and Escape for `.cancelAction`. Before, shortcuts were only used for
  menu items.
- A key nothing along the responder chain takes ends at the window, which
  offers it as a key equivalent (`-[NSWindow keyDown:]`). So does an
  Escape or Return that a text view turns into `cancelOperation:` /
  `insertNewline:` when nothing takes the command. The SwiftUI host now
  passes keys its tree doesn't handle up the responder chain instead of
  dropping them. NSView's `performKeyEquivalent:` is declared, with
  Swift name `performKeyEquivalent(with:)`.
- In the target app, Escape now cancels Settings → Remote Hosts → Add
  Remote Host. Escape still closes the command palette, and typing still
  goes to the terminal.
- Tests: tests/appkit/basics.m (Escape to a Cancel button),
  tests/swiftlib/swiftui.swift (`shortcuts`).
- Target app (total `^MISSING`): 0 -> 0.


## Switches and checkboxes take clicks again

- A regression from #198: a toggle's switch or check box is drawn by a
  leaf node (`_ToggleMarkNode`), which didn't count as content where a
  click lands. The toggle's control node therefore took no clicks, and
  every switch and checkbox stopped responding.
- The mark now counts as content over its frame. In the target app,
  Settings → Developer → Developer Mode switches on (its developer
  settings appear) and back off. tests/swiftlib/swiftui.swift
  (`toggleclick`) clicks a switch and a checkbox.
- Target app (total `^MISSING`): 0 -> 0.

## Closed windows are freed: view ownership, observation, monitors

Each time the target app opened Settings it kept about 12 MB that never
came back (Settings opened and closed 20 times: 137 → 376 MB). There were
several causes:

- **Retain cycles in the view tree.** NSView's `_superview` and `_window`
  were strong under ARC, so every view tree was a retain cycle (subview ↔
  superview, content view ↔ window) and nothing in a dropped hierarchy was
  freed. They are now `__unsafe_unretained`, as AppKit doesn't own them
  either. A view's `-dealloc` clears its subviews' superview. A window's
  `-dealloc` drops its first responder and tells its views they left it
  (`viewWillMoveToWindow: nil`, `viewDidMoveToWindow`). The window is
  forgotten first, so nothing can reach it while it goes.
- **Backing bitmaps.** A window's backing bitmap was kept in an `NSValue`
  holding a raw pointer and was never released. A holder object now
  releases it with the window, or when a resize replaces it.
- **SwiftUI window list.** SwiftUI's window list kept every window it had
  shown. A window is now dropped from it when it closes.
- **Observation that never fired.** `withObservationTracking` registrations
  on properties that never change waited forever, and their onChange
  closures kept whole SwiftUI trees alive. Our Observation now gives
  SwiftUI a token (`_bitten_withObservationTracking`,
  `_bitten_cancelObservationTracking`). A host cancels its tree's
  observation when it rebuilds and when it goes, and the closures hold the
  render context weakly.
- **Dead NotificationCenter registrations.** Selector registrations whose
  observer has gone, and registrations for a sender that has gone, are
  pruned, as on macOS where observers needn't remove themselves.
- **Event monitors.** The app's shortcut recorder fields remove their event
  monitors when they leave their window. They now get told they left it,
  so the 200 monitors each visit to Settings → Shortcuts added are
  removed. Before, every event ran through all of them.
- **Keys after a window closes.** Keys the display sends to a window that
  has closed (the one the page last had focused) now go to the key window
  instead of being dropped. Before, after closing Settings from its
  Shortcuts page, ⌘, did nothing.

Result: opening and closing Settings 16 times went from +240 MB to about
+65 MB, mostly heap that isn't returned to the OS. Live objects stay flat;
the remainder is the app's own observation loops.

Tests: tests/appkit/basics.m. A released window is freed with its views,
which are told they left it, and a view kept after its superview goes has
no superview.

Debugging aids:
- `BITTEN_ALLOC_STATS=N` prints, every N seconds, the classes with the most
  live instances (Objective-C objects and Swift class instances) and how
  many were made since the last report.
- `BITTEN_MONITOR_DEBUG` logs event monitors added (with callers) and
  removed.
- `BITTEN_WINDOW_DEBUG` also logs windows being freed.

- Target app (total `^MISSING`): 0 -> 0.

## NEXT.md brought up to date

- docs/NEXT.md described an early state: showing Metal frames, getting
  through onboarding, the CLI helper's first-launch exit. It now
  describes where things stand. The app runs end to end, and what's left
  is speed (CG compositing and terminal Metal at idle), bracketed paste,
  Return in text fields, and the display page's focus after a window
  closes. It also lists the debugging switches that find problems.
## The display page refocuses when the focused window closes

- Display (page.html): when the focused window closes, the frontmost
  window still showing (not miniaturized, not a borderless panel) takes
  focus, or none; keys no longer go to a window that is gone.
- Target app (total `^MISSING`): 0 -> 0.

## Icon tints composite only over the icon

- A profile of a window resize showed drawing a template image costing
  about 4% of the main thread. A transparency layer covers the whole
  context, so every tinted icon composited the whole window back.
- Three places now clip to what they cover before opening the layer:
  AppKit's template tint (`_bn_drawTemplateInRect:color:`), SwiftUI's
  template images, and filled symbols' knockouts. They pass the rect
  (`CGContextBeginTransparencyLayerWithRect`), so a layer bounded by it
  can be smaller.
- In the target app, idle CPU with a viewer connected went from 16–17%
  to about 12%. Icons look the same (command palette, pane menu).
- Target app (total `^MISSING`): 0 -> 0.

## A window's background replaces what it repaints

- Each repaint filled the window's background colour over the backing with
  normal blending. For a transparent window (the target app's main window
  has a clear background), that was a full blending pass over every
  repainted pixel that changed nothing, and it never cleared what the
  last frame left there.
- Where the background isn't opaque, the repainted area of the bitmap is
  now cleared directly (`memset` of the rows), and the colour is filled
  only if it shows at all. Opaque backgrounds fill as before.
- Target app (total `^MISSING`): 0 -> 0.

## Transparency layers hold only what can be painted

- CoreGraphics (context.c, raster.c, cg.h): a transparency layer allocates
  only the target's pixels within the clip's box and, for
  CGContextBeginTransparencyLayerWithRect, the rectangle's device bounds
  (drawing outside the rectangle is discarded, as documented). It used to
  allocate and clear the whole target (3 MB for a 1087x700 window) on
  every call. The layer's surface is "bounded": its data is offset so
  pixels keep their full-surface coordinates, and pixel writes and span
  fills outside the box are dropped, even if drawing inside the layer pops
  its clip. Ending a layer composites only its box within the clip.
- Test: tests/c/cg.c (a rectangle under a translated CTM, a clip, a
  layer whose state is popped).
- Target app (total `^MISSING`): 0 -> 0.

## Clips that change nothing are skipped; clipped-out views aren't drawn

- In a resize profile, each clipping view's `CGContextClipToRect`
  (clip views, views that clip to their bounds, layers that mask) cost
  about 6% of the main thread, since CG builds a mask each time.
- While a window draws, AppKit now tracks what of the bitmap the frame can
  still change, in device space: the repainted area, narrowed by each
  clipping view on the way down. A clip that wouldn't narrow it is
  skipped. A clipping view wholly outside it is not drawn at all, for
  example rows of a long list scrolled out of a clip view. This applies
  only to the window's own context.
- Checked in the target app: the main window, the command palette, Settings
  pages, and scrolling the Shortcuts list (rows scrolled in draw).
  Together with #235's bounded transparency layers, idle CPU is about 10%
  (from 16–17% earlier today), and memset no longer shows in the idle
  profile.
- Target app (total `^MISSING`): 0 -> 0.

## NEXT.md: what is still open

- Pasting into a terminal pane now arrives as a bracketed paste: bash
  highlights the pasted text. The earlier literal `[200~` fits an escape
  byte reaching readline after its key-sequence timeout while frames were
  slow.
- Return in the target app's text fields is the app's own (its delegate
  takes `insertNewline:`).
- With the speed-ups from #233–#236, idle CPU is about 10%. NEXT.md now
  lists speed, and paste timing to watch, as what's left.
- Target app (total `^MISSING`): 0 -> 0.

## Rounded corners clip only where they cut

- A layer with rounded corners that masks to bounds clipped every repaint
  to its rounded path (`CGContextClip`), about 3% of a resize profile.
  Repaints that lie wholly inside the rect less its corners (inside the
  side bands or the centre) now skip the clip; the rect clip already
  bounds them. Pane corners look the same.
- Target app (total `^MISSING`): 0 -> 0.

## Materials stand in for their blur

- NSVisualEffectView paints its material as a translucent colour (75–90%
  opaque) without blurring. The target app's command palette, a
  transparent window, showed the terminal text behind it clearly enough to
  read. macOS blurs what is behind a material past reading, so materials
  other than selection are now at least 96% opaque. Settings and its
  sidebar look the same.
- Target app (total `^MISSING`): 0 -> 0.

## Where the mouse is: tooltips show

- `-[NSWindow mouseLocationOutsideOfEventStream]` read a value nothing
  set, so it always reported (0, 0). It now converts the current mouse
  location into the window's coordinates.
- `+[NSEvent pressedMouseButtons]` always returned 0. It now reports the
  buttons held down, from the events delivered.
- The target app's hover tips check where the mouse is before showing.
  They saw (0, 0), off the hovered control, and never appeared. Hovering
  the toolbar's + now shows "New Tab ⌘T". tests/appkit/basics.m covers
  the mouse location.
- `BITTEN_METHODS=Name` now also covers classes that aren't views. The
  first time an instance of a matching class is made (Objective-C or
  Swift), its methods are printed with their implementations.
- Target app (total `^MISSING`): 0 -> 0.

## Task.sleep honours cancellation

- `Task.sleep` (for:, nanoseconds:, until:clock:) and the clocks' `sleep`
  ignored cancellation: a cancelled task slept out its time and carried
  on. As in Swift, a task already cancelled now throws `CancellationError`
  at once, and one cancelled while it sleeps wakes then and throws. The
  timer and the cancellation handler race to finish the sleep exactly
  once.
- Code that restarts a delayed action by cancelling the previous task
  (the target app's hover tips do) no longer runs the stale ones.
  tests/swiftlib/handoff.swift covers all three cases.
- Target app (total `^MISSING`): 0 -> 0.

## Live resize

- Resizing a window from the display page's grip is now a live resize, as
  in AppKit. The first size starts it: `inLiveResize` is YES for the
  window and its views, views get `viewWillStartLiveResize`, and the
  delegate and observers get `windowWillStartLiveResize`. The page sends
  nothing when the grip is let go, so the resize ends 0.35 s after the
  last size, with `viewDidEndLiveResize`, `windowDidEndLiveResize` and a
  last full display.
- The target app uses these hooks for its workspace. A grip resize
  settles to the right layout. tests/appkit/basics.m covers the start
  and end.
- Target app (total `^MISSING`): 0 -> 0.

## Tracking loops get events

- `-[NSApplication nextEventMatchingMask:untilDate:inMode:dequeue:]`, the
  window's `nextEventMatchingMask:` variants and
  `+[NSEvent trackEventsMatchingMask:timeout:mode:handler:]` returned
  nothing, so a modal tracking loop (a drag handled inside `mouseDown:`)
  ended at once.
- There is now an event queue. While a loop waits, events from the display
  are queued instead of sent. The loop takes the first one its mask
  allows, and the others stay queued, in order, and are sent once it
  returns. While waiting it runs the run loop, so windows keep redrawing.
- `postEvent:atStart:` queues too, at either end.
- `pressedMouseButtons` and `trackEventsMatchingMask:...` are declared.
- The target app uses all of these. Dragging a pane divider moves it, and
  dragging it back restores the layout. tests/appkit/basics.m covers
  queue order, masks, a timeout of zero and the tracking handler.
- Target app (total `^MISSING`): 0 -> 0.

## Window notifications: main, occlusion, move, update

- The main window is tracked apart from the key window. A window that can
  be main becomes main when it becomes key, and stays main while a panel
  (the command palette) is key. Main passes on when the main window is
  ordered out. `windowDidBecomeMain:` / `windowDidResignMain:` and their
  notifications are sent, and `NSApp.mainWindow` and `isMainWindow`
  follow.
- A window's occlusion state changes when it is ordered in or out or
  miniaturized (`windowDidChangeOcclusionState:`). Moving it sends
  `windowDidMove:`. After each batch of events every visible window posts
  `NSWindowDidUpdateNotification` (`windowDidUpdate:`), as
  `updateWindows` does.
- The target app observes all of these. tests/appkit/basics.m covers main
  hand-over and moves.
- Target app (total `^MISSING`): 0 -> 0.

## CFString appends and indexing stay linear

- Each `CFStringReplace` or append found its byte offsets by walking the
  UTF-8 from the start, then copied the whole string into a new buffer.
  Building a string by appending was quadratic, and indexing ASCII text
  walked it every time. In the target app's launch profile, `utf8_next`
  and `CFStringReplace` together were 16% of the samples.
- The end of a string, and any index in ASCII text (a byte per
  character), now map to a byte offset without a walk. Appends grow a
  mutable string's buffer geometrically and copy only what is added.
  Appending a string to itself still takes the copying path.
- Launch to the first interactive terminal went from about 6.0 s to
  5.5–5.9 s, and the two functions are gone from the profile.
  tests/c/cf.c covers 20,000 appends, indexing past a non-ASCII append,
  and a self-append.
- Target app (total `^MISSING`): 0 -> 0.

## Swift runtime: lookups that hit skip the lock

- Before the target app's `main`, about 10% of the time was taken or
  released locks. Much of it was in caches that only ever grow, locked
  even when they already held the answer: associated type witnesses and
  generic metadata.
- Each thread now keeps the entries it looked up recently, in a small
  direct-mapped table, and only a miss takes the lock. Generic metadata
  entries are checked against their descriptor and key arguments before
  use.
- `dx_alloc_note` (`BITTEN_ALLOC_STATS` / `BITTEN_METHODS`) costs a single
  load per allocation when both are off.
- Launch: time to `main` 1.28 → 1.22 s; first interactive terminal
  5.3–5.6 s.
- Target app (total `^MISSING`): 0 -> 0.

## Image lookups by name don't rescan the asset catalog

- `+[NSImage imageNamed:]` looked for a name it couldn't otherwise find
  by scanning the bundle's Assets.car byte by byte. That is 11 MB in the
  target app, scanned again on every lookup, including repeats of names
  that weren't there. Between `main` and the first frame it was about
  8.5% of the samples.
- Each name is now looked for once per catalog (with `memmem`), and
  `imageNamed:` remembers names it didn't find until an image takes the
  name (`setName:`).
- Launch to the first interactive terminal: 5.3–5.6 s → 4.3–4.75 s.
  Images look the same.
- Target app (total `^MISSING`): 0 -> 0.

## SHA-256 through the host's OpenSSL

- CommonCrypto (digest.c): SHA-256 blocks go through the host libcrypto's
  SHA256_Transform when it is installed (OpenSSL picks SHA extensions or
  AVX2 for the processor), else the portable code; BITTEN_NO_OPENSSL=1
  forces the portable code. 281 against 173 MB/s here (no SHA extensions);
  CryptoKit's SHA256 uses the same blocks. The target app hashes its
  bundled helper and the installed copy (92 MB each) at every launch.
- Tests: tests/c/crypto.c, tests/swiftlib/cryptokit (both paths).
- Target app (total `^MISSING`): 0 -> 0.

## A view that needs display repaints its own area

- `setNeedsDisplay:YES` on any view marked its superview, and so on up to
  the root, which asked for a full window redraw. Every small view update
  repainted the whole window. The target app's launch drew 16 full
  frames in its first 7 seconds.
- A view in a window now invalidates only its own area, in window
  coordinates, with a 12-point margin for what a layer draws just outside
  it (shadows, borders). `setNeedsDisplayInRect:` invalidates just that
  rect. A view whose frame changes invalidates where it was and where it
  is; before, a frame change asked for no display at all and only showed
  because something else redrew everything. Layout now runs before a
  frame reads what it must repaint, so views moved by layout are
  repainted in that same frame.
- Launch now draws 11 full frames and 10 partial ones in its first 7
  seconds. The main window, palette, Settings, context menu, grip
  resize, and pane zoom/restore were checked for stale pixels; none.
- Target app (total `^MISSING`): 0 -> 0.

## Who asks for full redraws

- `BITTEN_DISPLAY_DEBUG` now also logs, with callers, each request for a
  full window redraw (`display`, and a root view needing display). The
  target app's remaining full frames at launch come from its root SwiftUI
  hosting view asking to repaint after rebuilds; our SwiftUI host doesn't
  track finer regions.
- Target app (total `^MISSING`): 0 -> 0.

## NEXT.md: speed after today's work

- NEXT.md's speed item now has current numbers: about 10% idle CPU and
  about 4.5 s launch to interactive. It also names what's left: CG
  blending in full redraws, and the root SwiftUI host's whole-window
  repaints.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI rebuilds and layout requests repaint only what changed

- A rebuilt SwiftUI tree repainted its whole hosting view, which for the
  target app's root host is the whole window. It now repaints where the
  old tree drew and where the new one draws, with a margin; AppKit views
  in it repaint themselves as they move. That is the union of the frames
  of leaves and self-drawing nodes. A transform's content is mapped
  through the transform, and an effect's (opacity, clip, shadow, blur)
  gets a wider margin. The new tree is built in the window's layout pass,
  just before the frame reads what it must repaint. An invalidation while
  a rebuild is already pending adds nothing.
- `setNeedsLayout:` asked for a repaint of the view (the whole window
  for a root view). As in AppKit, it now only makes sure a layout pass
  comes; what layout moves repaints itself. A frame whose only change
  was layout (nothing dirty) draws nothing. A view out of the tree that
  still names a window no longer asks that window for a full redraw.
- Target app launch: the main window's full redraws went from 11 (16
  before #249) to 2, with 16 partial ones, in the first 7 seconds.
  Checked: palette and its keyboard navigation, Settings pages, a switch
  on and off, tooltips, resize; no stale pixels. `BITTEN_EVENT_DEBUG`
  now logs leaving tracking areas too.
- Target app (total `^MISSING`): 0 -> 0.

## Windows update after each frame, events or not

- A window posts `NSWindowDidUpdateNotification` (`windowDidUpdate:`)
  after each frame it draws, as well as after a batch of events. AppKit
  updates windows after every turn of the run loop, not only turns that
  had events.
- The target app keeps its workspace window covered until a window update
  shows its first layout, with a watchdog for when none comes. With no
  viewer connected yet (no events), none came: every launch logged
  "Workspace window initial layout is still pending" and waited for the
  watchdog. The error is gone, and the initial cover resolves in about
  700–830 ms instead of 1008 ms.
- Target app (total `^MISSING`): 0 -> 0.

## Off switches and checkboxes read as controls

- An off switch's track was 85% grey on the 93% grey of a settings page,
  with no edge, and almost disappeared. It is now a little darker with a
  thin edge. An unchecked checkbox is a light box with a grey border, as
  in AppKit, instead of a grey square. Both have dark-appearance colours.
  Checked in the target app's Settings → Interface ("Tint with theme").
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI stacks: shortfalls shared as SwiftUI shares them; measurements remembered

- When a stack's children want more than it has, they now share the
  shortfall as SwiftUI's stacks do: by layout priority, then least
  flexible first, each offered an equal share of what is left.
  `layoutPriority` is now honoured there. When everything fits, the
  stack lays out as before: children that don't grow get their ideal
  size, and flexible ones share the rest. Among those, children that stop
  growing at some size (a frame's `maxWidth`) now come before those that
  would take anything.
- Each view node remembers its sizes for the rest of a layout pass
  (`measure`), so nested stacks, which ask their children several times,
  don't multiply the work level by level. `BITTEN_NO_MEASURE_CACHE=1`
  turns it off.
- The target app's Terminal settings typography row still squeezes its
  first column. Its other columns are fixed-width and the Settings window
  is 720 points wide. On macOS the window is likely wider: SwiftUI sizes
  it to the content's ideal width, and ours under-measures an AppKit
  split view inside it.
- Target app (total `^MISSING`): 0 -> 0.

## NEXT.md: ideal sizes of AppKit views in SwiftUI

- Added to NEXT.md: representables without their own sizing measure
  small, and `fittingSize` doesn't solve constraints. That is why the
  target app's Settings window is narrower than on macOS and its Terminal
  typography row is squeezed.
- Seen with `BITTEN_DEBUG`: some generic Swift class instantiations
  register under the same Objective-C name ("defined more than once";
  the first wins for lookups by name). Lookups by class pointer aren't
  affected.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI window sizing: what decides it, logged

- `BITTEN_WINDOW_DEBUG` now also logs, for each window SwiftUI makes, its
  default size, resizability and content fitting size, and the size
  chosen. The target app's Settings sizes to its content: 720 by 520
  points, which is the content's own ideal size.
- Tried: making a hosting view report its content's ideal size to AppKit,
  and sizing representables from their AppKit subviews. Neither changed
  the Settings width, and the first made layout slower (the solver
  measured whole trees), so both were left out. NEXT.md has what is
  known about the squeezed typography row.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: flexible frames shrink, content-sized windows take their default size

- A frame with a minimum and no maximum (`.frame(minWidth: 0)`) now takes
  a smaller proposal than its content, down to the minimum, and one with
  a maximum takes a larger one up to it, which is SwiftUI's rule. Before,
  a minimum-only frame never went below its content, so stacks short of
  room couldn't shrink it. Test: `minframe`.
- A window whose scene uses `.windowResizability(.contentSize)` now opens
  at its default size, kept between the content's smallest and largest
  sizes, and can be resized within them, as in SwiftUI. Before, it took
  the content's ideal size and couldn't be resized. The target app's
  Settings asks for 740 by 520 and its content allows 720 to 900 points
  wide, so it now opens at 740 (not 720) and resizes up to 900. The
  Terminal page's typography row goes from a 5-point first column to
  about 40.
- Live resizing from the display page keeps windows within
  `contentMinSize` and `contentMaxSize`.
- Target app (total `^MISSING`): 0 -> 0.

## Swift runtime: the demangler keeps its symbol lookups

- Resolving a mangled type name looked standard types up by symbol each
  time (Optional as `_$sSqN`, then `_$sSqMn`), and each lookup walked
  every loaded image's export trie. Building a large SwiftUI page spent
  most of its time there: in the target app's Settings, switching from
  Integrations to Notifications took 1.4 to 3.4 s.
- The demangler now caches what each name resolves to. A name that wasn't
  found is looked up again once another image loads.
- The same switch now lands within 0.4 s. Launch to an interactive
  terminal went from 5.2–5.4 s to 4.6 s on the same machine.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: bitmap image reps with their own pixels

- `NSBitmapImageRep` can now be made with
  `initWithBitmapDataPlanes:…` (8-bit samples, chunky, its own buffer or
  the caller's), drawn into through
  `+[NSGraphicsContext graphicsContextWithBitmapImageRep:]`, read with
  `colorAtX:y:`, `bitmapData` and `bytesPerRow`, and written as PNG with
  `representationUsingType:properties:` (stored deflate blocks, no
  compression). Its `CGImage` shows the pixels as they are now.
- The target app makes one while it runs; it stopped with an
  unrecognized selector before.
- Test: `tests/appkit/drawing.m` draws into a rep, reads pixels back and
  round-trips it through PNG.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: a state change rebuilds only its own host

- Every `@State`, `@FocusState`, observed-object and observation change
  used to rebuild every hosting view in every window. Now a change to
  state a host's graph keeps rebuilds that host only. A host hands new
  values on to the views it hosts as it rebuilds. `@AppStorage` still
  rebuilds all hosts.
- Storing the value a state already holds (for Equatable types) no
  longer rebuilds anything, as in SwiftUI.
- A program marking a hosting view as needing display, when its tree is
  built and placed at its size, no longer repaints it. On macOS that
  redraws only the view's own empty layer. The target app does this about
  20 times a second on its Settings window. With the two changes above,
  that repainted both windows in full every 1.5 s, which made Settings
  respond slowly.
- With Settings open, the target app idles at 5% CPU, and its windows
  send no frames when nothing changes. Test: `statescope`.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: sheets are windows

- `.sheet` used to draw its content over the presenting view, inside that
  view's bounds and stretched to fill them. Now it is a window of its own,
  attached to the presenting window with `beginSheet`. It is sized to the
  content's ideal size, has a rounded edge and a hairline outline, and
  carries the presenting environment (with `dismiss`). It is updated when
  the presenting view rebuilds and closed (`endSheet`) when no longer
  presented. In the target app, Settings ▸ Remote Hosts ▸ Add Remote Host
  now opens as a sheet centred on the Settings window and takes typing.
  Escape closes it.
- `BITTEN_DISPLAY_DEBUG` now prints the window number of each frame it
  presents.
- Test: `sheetwindow`.
- Target app (total `^MISSING`): 0 -> 0.

## Themes ▸ New opens: GridRow's fields, NSColorWell

- Settings ▸ Themes ▸ New crashed the target app with a segfault in a
  value copy. Apple's frozen `GridRow` stores two fields, `alignment` and
  then `content`. Ours stored one `_tree`. Bytes are the same, but when
  a row's content has a size only known at run time, the program reads
  the content's offset from the metadata's field offsets (entry 1).
  Ours had only one entry, so it read whatever followed: offset 0
  instead of 16. Everything in the row was then read 16 bytes early.
  `GridRow` now stores `alignment` and `content`. Test: `gridrowfields`.
- `NSColorWell` was only a generated placeholder. It now keeps its colour,
  style (`colorWellStyle`), `supportsAlpha` and bordered state, draws its
  swatch, and activates on a click (there is no colour panel yet). The
  theme editor's swatches subclass it. Test: `tests/appkit/controls.m`.
- The theme editor now opens as a sheet over Settings. Its ANSI rows
  show only their first and last swatches; that is next.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI Grid: spanning and unsized cells, alignment

- `Grid` now lays out as SwiftUI's does. `gridCellColumns` makes a cell
  span columns (it widens the last one only when it needs more room).
  `gridCellUnsizedAxes` cells don't size their columns or row; they take
  the size the other cells give. A view in a grid that isn't a `GridRow`
  is a row spanning every column. Cells are placed by the grid's
  alignment, a row's `GridRow(alignment:)` and `gridColumnAlignment`.
  Before, every cell was one column wide, sized the grid, and was
  placed at the leading edge.
- In the target app's theme editor, the ANSI Standard and Bright rows
  showed only Black and Red. Their spanning heading widened the first
  column to the whole width. All eight swatches now show in each row.
- Test: `gridspan`.
- Target app (total `^MISSING`): 0 -> 0.

## Docs: where to pick up, updated

- `docs/NEXT.md` now gives today's speed figures (Settings idles at 5%
  with no frames sent; page switches are mostly blending) and what was
  settled: sheets as windows, the theme editor, GridRow's stored fields,
  and grids.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: title bar buttons where the display draws them

- `standardWindowButton:` returned buttons framed at (0, 0). Their frames
  now match the display page's dots: 14 by 16 at 9, 29 and 49 points
  from the left, centred in the 28-point title bar. The target app places
  its sidebar toggle after the zoom button. In the Left and Right
  toolbar layouts the toggle sat under the green dot; it now sits after
  the buttons.
- Test: `tests/appkit/basics.m`.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: clicks don't reach representables SwiftUI keeps from them

- Where SwiftUI's hit testing finds nothing, a hosting view asked all its
  AppKit subviews. That included the views of representables SwiftUI
  placed under `allowsHitTesting(false)`, which on macOS never get
  clicks. Now it asks only subviews the program added itself; otherwise
  the hosting view takes the click. In the target app's Settings, a click
  on empty space next to a row went to the row's search-spotlight anchor
  view.
- Test: `nohitrep`.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: text truncates

- Text wider than its frame used to be drawn whole, past the frame, over
  whatever came next. A line that doesn't fit is now cut with an ellipsis
  as `truncationMode` says (tail, head or middle). When `lineLimit`
  drops lines, the last line shown ends in an ellipsis. In the target
  app's Developer settings, the included commit and SHA-256 hashes ran
  under their copy buttons; they now read `202b1b3fc0…e2d47daa9`.
- Test: `truncate`.
- Target app (total `^MISSING`): 0 -> 0.

## Objective-C runtime: one lock to forget an ordinary object

- Each object's deallocation (Objective-C, and Swift through
  `swift_deallocClassInstance`) took its side-table shard lock twice:
  once to look for weak references and associated objects, and once to
  drop its entry. When there are none, which is most objects, the entry
  now goes under the first lock. Launch time doesn't change measurably
  (about 4.6 s either way); this lock showed up in launch profiles.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: toolbar items show in a full-size window's title bar

- A window's `NSToolbar` was kept but never shown. For a titled window
  with full-size content, its visible items now sit in the title bar's
  28-point strip, over the content, as in macOS's unified title bar.
  - They start after the window's buttons. Items after the sidebar
    tracking separator start from the window's split view divider, and
    flexible spaces share what is left.
  - Items with a view show that view. Others get a button: one per
    subitem for a group, which sends the subitem's action or the
    group's with `selectedIndex` set. Items validate before showing.
  - Clicks in the strip go to the items first.
- The target app's Settings window now shows its back and forward
  buttons and the page heading ("Notifications", "Blocked"). Back and
  forward navigate. Its main window's toolbar has no items, so nothing
  changes there.
- `BITTEN_TOOLBAR_DEBUG` logs each toolbar's items as they're made.
- Test: `tests/appkit/split.m`.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: template images take translucent colours

- A template image was tinted with source-atop. Where the tint is
  translucent, that leaves the image's own colour showing, so a disabled
  button's symbol (drawn in the 25% disabled text colour) looked as dark
  as an enabled one. Tinting now uses source-in: the colour where the
  image has coverage, at the colour's own opacity. Opaque tints draw as
  before. The target app's Settings back and forward buttons now look
  disabled when there's no page to go to.
- Test: `tests/appkit/drawing.m`.
- Target app (total `^MISSING`): 0 -> 0.

## Regex: captured components make typed values; a red-zone allocator

- Opening Settings ▸ Terminal ▸ Advanced Font Settings corrupted the heap
  ("corrupted double-linked list"). The app matches the character spacing
  with `Regex { …; Capture(.localizedDouble(locale:)); … }`, whose
  Output is `(Substring, Double)` (40 bytes). Our Regex wrote every
  output element as a 32-byte Substring, overrunning the buffer by 24
  bytes.
  - Captures now keep the value a captured component makes (its
    transform), through `accumulate`, `orderedChoice`, quantifiers and
    case-insensitivity.
  - A capture whose value can't be made fails the match.
  - The output tuple is written element by element at the offsets and
    with the types its metadata gives (Substring, the value, or an
    optional of either).
  - The page now opens and shows the spacing.
  - Test: `formatstyle` (a captured `localizedDouble`).
- `tools/redzone.c` is an `LD_PRELOAD` allocator for heap overruns. It
  gives every block a header and a red zone, checks the zone on
  free/realloc, and reports the block's size, its allocation site and
  the freeing site. That found this bug in one run (allocated by
  `swift_slowAlloc`, overrun and freed in `Regex._output`).
  `docs/NEXT.md` says how to use it.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: font lists read descriptors through CoreText

- `-[NSFontManager availableFontFamilies]` and `availableFonts` asked each
  font descriptor for its family and name with `objectForKey:`, as if
  descriptors were dictionaries. They now use
  `CTFontDescriptorCopyAttribute`. Both lists stay empty until CoreText's
  `CTFontCollectionCreateMatchingFontDescriptors` matches installed fonts
  (it returns the collection's own descriptors today; the other session
  has the details). Then the target app's font pickers ("No fonts found"
  under Fallback fonts ▸ Add…) get their lists.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: a resized popover stays beside its anchor

- `NSPopover` placed its window once. When the content changed the size
  afterwards (`contentSize`, or the window resized by its content), the
  window grew from its corner and drifted off the anchor. A shown popover
  now goes back beside its anchor, centred along the chosen edge and
  kept on screen, whenever its size changes.
- (The target app's font chooser is its own panel, placed by the app, top
  aligned with the Choose… button: that is its design.)
- Test: `tests/appkit/controls.m`.
- Target app (total `^MISSING`): 0 -> 0.

## Font collections and descriptors match the installed fonts

- CoreText (font.c, fonts.c): CTFontCollectionCreateMatchingFontDescriptors
  returns the installed faces matching any of the collection's
  descriptors (every face for an empty collection), plus the stand-ins for
  Apple fonts they name; it used to return the descriptors it was given,
  so font pickers listed nothing. CTFontDescriptorCreateMatchingFontDescriptors
  matches the same way: a family gives all its faces, and name, style,
  symbolic traits (bold, italic, monospace) and file narrow it.
  Results are sorted by family, weight and slant, one per PostScript name,
  and described by name, family, style, display name, traits and URL.
  New: CTFontCollectionCreateFromAvailableFonts,
  CTFontManagerCopyAvailableFontFamilyNames and
  CTFontManagerCopyAvailablePostScriptNames.
- Test: tests/c/coretext.c.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: windows have a frame view over their content view

- `window.contentView.superview` was nil. On macOS it is the window's
  frame view (the theme frame), as large as the window, and programs add
  views to it to draw over everything.
  - Windows now have one. The content view is its first subview, and
    views added later draw above the content and take clicks first.
  - The window draws and hit-tests through it. Tracking areas,
    visibility, appearance and live resize reach its views. Layout still
    starts from the content view, with views over it laid out on their
    own.
- The target app's Settings search spotlight now runs: clicking a search
  result dims the page around the setting it found. Its cut-out still
  shows a plain card instead of the setting, because Core Animation's
  `compositingFilter` (used to erase the dim there) isn't drawn yet
  (raised with the QuartzCore side).
- A view is its backing layer's delegate: `drawLayer:inContext:` now draws
  the view and its subviews when the layer is rendered on its own
  (`renderInContext:`); the window's drawing still paints views directly.
- Test: `tests/appkit/drawing.m`.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: a view's layers that blend are composited as a group

- When any sublayer of a view's backing layer (or theirs) has a
  `compositingFilter`, AppKit now draws those sublayers inside their own
  transparency layer, as Core Animation composites a layer tree by
  itself. A blending layer, such as the target app's spotlight cut-out
  erasing its dimming layer, then blends only with that view's layers,
  not with the window content under it. The blend itself is drawn by
  QuartzCore's layer rendering (raised with that side).
- Target app (total `^MISSING`): 0 -> 0.

## CALayer compositingFilter

- QuartzCore (CALayer.m): a layer with a compositingFilter is drawn as a
  group and composited with the blend mode the filter names: Core
  Animation names (multiplyBlendMode, destOut / destinationOut, plusL,
  sourceIn, xor, ...), Core Image names (CIMultiplyBlendMode,
  CISourceOutCompositing, CIAdditionCompositing, ...), or an object with
  such a name or type. Unknown filters draw normally.
- CoreGraphics (context.c): ending a transparency layer composited with a
  mode that changes the destination where the layer is clear (copy, clear,
  source in/out, destination in/atop) applies it to every pixel of the
  layer, not only the painted ones.
- Tests: tests/quartzcore/layers.m, tests/c/cg.c.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: blendMode and compositingGroup draw; toolbar strip background

- `.blendMode(_:)` and `.compositingGroup()` were accepted and ignored.
  - A blend mode now draws its content as a layer composited with the
    matching CoreGraphics mode, so `.destinationOut` erases what's under
    it.
  - A compositing group draws its content as one layer, so blends inside
    it mix only with each other.
  - Test: `blendout`.
- The toolbar strip of a full-size window now has the window background
  from the sidebar divider on. Scrolled content goes under it, as under
  macOS's unified title bar, instead of showing through behind the page
  heading.
- `BITTEN_VIEW_TREE` dumps from the window's frame view, so views a
  program adds over the content show up.
- The target app's search spotlight still shows a plain card in its
  cut-out. The dim isn't drawn by the overlay view the app adds (it has
  no layer or subviews when drawn). What draws it is still open
  (`docs/NEXT.md`).
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: canvases and blending hosts draw in layers of their own

- The target app's Settings search spotlight is a hosting view over the
  window holding a `Canvas`. The canvas fills a dim, then cuts the found
  setting out with `GraphicsContext.blendMode = .destinationOut`. Drawn
  straight into the window's backing, the erase went through the
  window's content too, leaving a blank card. On macOS a canvas, like a
  hosting view, draws into its own layer. Canvases now draw inside a
  transparency layer of their own, and so does a hosting view whose tree
  has a blend mode. The spotlight shows the setting through its cut-out.
- Test: `canvashole`.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: spacers give way in a stack short of room

- When a stack's children wanted more than it had, a Spacer took an equal
  share with the other flexible children: long wrapped text next to a
  Spacer got only half the room. Spacers now keep just their minimum
  length while the other children share the space, and get what's left
  after, as in SwiftUI. In the target app's Settings ▸ Interface ▸
  Customize panes, the "Minimized floating windows" description now
  wraps across the row instead of in a narrow column.
- Test: `spacershort`.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: content below a full-size window's toolbar strip

- In a full-size-content window whose toolbar shows items in the title
  bar's strip, the content view now sits below the 28-point strip, which
  is where macOS's safe area puts such content. This holds through
  resizes, style changes and toolbar changes.
- Before, the target app's Settings content was below the strip only
  because the style change to full-size content never re-laid the
  content view. Resizing the window moved the content up under the
  traffic lights and the page heading. A full safe-area system for
  SwiftUI (`ignoresSafeArea` is still a no-op) would be the general fix.
  The main window, whose toolbar has no items, is unchanged.
- Test: `tests/appkit/split.m`.
- Target app (total `^MISSING`): 0 -> 0.

## Docs: resize artifact noted

- `docs/NEXT.md` now records the thin lines left in the target app's main
  window after shrinking it by the grip and growing it back, with what
  is known so far.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: Settings pages are freed; Metal's device is owned by its caller

- Each visit to the target app's Settings ▸ Terminal page left its whole
  tree alive after Settings closed: about 4,700 objects, including the
  hosting views, their render contexts and the text fields' coordinators.
  A menu Picker's button closure held its own hosting view strongly, and
  the button is in that host's tree, so the host kept itself alive. It now
  captures the host weakly. After four visits the counts return to where
  they were before the first.
- With the pages freed, the app crashed on the third or fourth visit:
  `MTLCreateSystemDefaultDevice` returned the shared device without a
  retain. Metal declares it (and `MTLCopyAllDevices`) as returning a
  retained object, so each caller's release freed the shared device a bit
  more. The header now says so, and the function returns +1.
- Representables are told when they go away: `dismantleNSView` and
  `dismantleNSViewController` run when the view leaves the tree (its box
  is then forgotten, so a later one starts afresh) or when its host goes.
  The objectWillChange and onReceive subscriptions hold the host weakly,
  and dead hosts are pruned from the host list when a new one is made.
- Leak tools: `BITTEN_FIND_REFS=Class` (who points at live instances, on
  SIGUSR2), `BITTEN_TRACE_RETAINS=Class` (unbalanced retain stacks),
  `BITTEN_ALLOC_TOP=N` (how many classes alloc stats print), a zombie
  report for retains of freed objects under `BITTEN_HEAP_QUARANTINE=3`,
  and `tools/redzone.c` now records call sites and offers
  `redzone_lookup`. See `docs/NEXT.md`.
- Tests: `leakfree` (coordinators freed and dismantled, on leaving the
  tree and with the host; a host with a menu picker is freed) and the
  device ownership check in `tests/metal/descriptors.m`.
- Target app (total `^MISSING`): 0 -> 0.

## Observation: registrations belong to the registrar

- What waited on an observable object's properties was kept in one table
  keyed by the object's address, and never let go when the object went.
  The change handlers (and what they captured) lived on, and a new object
  at the same address could fire them. The registrar now carries an
  identity of its own, as in Observation. Registrations are keyed by it
  and dropped when it goes.
- Test: `tests/swiftlib/handoff.swift` (a handler waiting on an object
  that goes away is released).
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: several views in a background or overlay are layered

- `background { … }` and `overlay { … }` with more than one view laid them
  out one under the other, like a VStack, with 8-point gaps. SwiftUI
  layers them as a ZStack with the modifier's alignment. The target
  app's main window keeps its material backdrop and three zero-size
  helper views in one background, so the backdrop came out 24 points
  short. The window's bottom edge showed the desktop through the panes'
  translucent bottoms. The backdrop now fills the window.
- Test: `bglayers`.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: partial repaints cover whole pixels

- A partial repaint clipped to the dirty rect as given, which was often
  fractional (panes 350.333 points wide). Before drawing, the window
  clears that area to transparent, rounded out to whole pixels. The
  antialiased clip then repainted the edge columns only in part. In the
  target app's translucent main window, that left thin see-through
  vertical lines where panes met after a resize, and they stayed until
  those columns were repainted in full. The dirty rect is now rounded to
  whole pixels before clipping.
- Test: `tests/appkit/basics.m` (a fractional repaint in a clear window
  leaves every column opaque).
- Target app (total `^MISSING`): 0 -> 0.

## Tools: leak hunting on demand

- `kill -USR1` prints `BITTEN_ALLOC_STATS` at once, so two reports can
  bracket a repeated action. `BITTEN_FIND_REFS` reports how many
  instances match and follows the first `BITTEN_FIND_REFS_MAX` of them.
  It copies memory before reading it (`process_vm_readv`), so a stack or
  block unmapped by another thread mid-scan no longer crashes the
  program.
- With these, the Observation records left per visit to the target app's
  Settings ▸ Terminal (about 20) turned out to be the app's own
  `withObservationTracking` registrations, waiting on live settings
  objects that haven't changed. Observation keeps those too until a
  change or the object's end.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: view lists pass through custom views, modifiers and sections

- A custom view now gives the container around it its body's elements,
  as in SwiftUI: a view whose body is a ForEach or several views is
  several stack children or picker options, not one inner stack. Before,
  its views were stacked in an extra node with its own spacing.
- `ModifiedContent` asks its modifier how to build a list. Environment
  and trait modifiers (`.disabled`, `.tag`, …) pass the elements
  through, and other modifiers still wrap them.
- A Picker's options include those inside Sections. In the target app's
  Settings ▸ Terminal ▸ Cursor, the Shader picker (choices grouped in
  sections) showed every choice in a tall box. It is now one pop-up
  button showing the current choice.
- `BITTEN_SWIFTUI_TREE` also prints each picker's option count and
  content type.
- Test: `viewlists`.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: picker menus show dividers and section titles

- A menu Picker's Dividers are now separators in its menu, and its
  Sections' headers title their groups of options. The target app's
  cursor Blink speed menu reads Off | Slow, Normal, Fast | Custom, as on
  macOS, instead of one run of items.
- Checked in the target app (Settings ▸ Terminal ▸ Blink speed).
- Target app (total `^MISSING`): 0 -> 0.

## Apple font families list all their faces

- CoreText (font.c): matching an Apple family (Menlo, SF Mono, Helvetica...)
  returns every face of the open family standing in for it, each under the
  Apple font's names (Menlo-Regular, Menlo-Bold, Menlo-Italic,
  Menlo-BoldItalic) with its style, display name and traits; it returned
  one name-and-family descriptor, so style pickers listed nothing. An
  Apple name gives the face it picks. Reported Apple names keep the whole
  style: Oblique becomes Italic and the PostScript name drops the spaces
  ("Bold Oblique" was reported as Menlo-Bold).
- Test: tests/c/coretext.c.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: colours describe and compare by value

- NSColor's description was NSObject's, with the object's address in it.
  The target app keys a cache of rendered pane titles by a string built
  from colours' descriptions. Every new colour object made a new key, so
  each visit to Settings rendered and kept more title images, about
  0.6 MB of image memory per visit. Colours now describe themselves by
  value as AppKit's do ("sRGB IEC61966-2.1 colorspace r g b a"), and
  compare and hash by value. Dynamic colours compare by name and
  provider, and their description carries their current value. Colours
  made from them with another alpha say so. Malloc's bytes in use now
  stay flat across Settings visits (about 30 KB each, down from 600 KB).
- Found with the new tools: malloc totals and per-site summaries in the
  SIGUSR1 report, address targets for `BITTEN_FIND_REFS`, and
  `BITTEN_IMAGE_DEBUG` / `BITTEN_CACHE_DEBUG` (see `docs/NEXT.md`).
- Test: `tests/appkit/basics.m`.
- Target app (total `^MISSING`): 0 -> 0.

## libSystem/AppKit: freed memory goes back after a window closes

- `malloc_zone_pressure_relief` exists now and gives the allocator's
  free memory back to the system (`malloc_trim`). AppKit calls it two
  seconds after a window closes, once what the window held has been
  freed. glibc otherwise kept it: after four Settings visits the target
  app's resident size was 202 MB, and is now 164 MB.
- Test: `tests/c/odds.c`.
- Target app (total `^MISSING`): 0 -> 0.

## Stand-in fonts report Apple's style names; italic slant is positive

- CoreText (font.c): a font standing in for an Apple font reports its
  style in Apple's words through CTFontCopyName (style and subfamily keys)
  and CTFontCopyAttribute (Regular, Italic, Bold, Bold Italic), as its
  matching descriptors already did; it said "Book" or "Oblique", so a
  program choosing the Regular face of Menlo among #292's four found none
  and took another (the target app's terminal text came out italic).
  CTFontCopyFontDescriptor includes the style and the reported family.
- kCTFontSlantTrait is positive for italic faces (clockwise, as
  documented); it was negative.
- Test: tests/c/coretext.c.
- Target app (total `^MISSING`): 0 -> 0.

## objc: larger weak and associated-object tables

- Weak references and associated objects were kept in 1024 buckets by
  object address, under one lock. AppKit views keep several associated
  values each, and the target app has thousands of views, so lookups
  walked long chains (`objc_getAssociatedObject` was 1.4% of Settings
  page switches). The tables now have 65,536 buckets with a mixed hash.
  CPU over eight Settings page switches: 22.2 s -> 21.6 s.
- Target app (total `^MISSING`): 0 -> 0.

## objc: cheaper retains and autoreleased returns

- The retain tracer (`BITTEN_TRACE_RETAINS`) is checked with one flag at
  each retain and release instead of a call each time.
- `objc_autoreleaseReturnValue` decides whether the caller takes the
  object at +1 by reading the code at the return address, and it walked
  every loaded image to check that address on each call. The answer is
  now remembered per call site. CPU over eight Settings page switches:
  21.6 s -> 21.25 s.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI/AppKit: hidden hosting views wait to rebuild

- The target app keeps a hosting view for each Settings page it has
  shown, hidden when another page is up. All of them watch the shared
  navigation model, so each page switch rebuilt every page seen so far,
  3–4 times each. A hidden host now puts its rebuild off until it is
  shown again. One switch builds 6 trees instead of 23, and CPU over
  eight switches went from 21.25 s to 12.0 s.
- NSView sends `viewDidHide` / `viewDidUnhide` to a view and its shown
  subviews when it is hidden or shown, and redisplays where it was, as
  AppKit does.
- `BITTEN_PERF_MAP=1` writes the Mach-O images' symbols to
  /tmp/perf-<pid>.map for profiling, and the SwiftUI tree dump names
  each host and whether it is hidden.
- Tests: `hiddenhost`, and hide/unhide in `tests/appkit/basics.m`.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: cheaper text measuring

- Text widths were cached under a string key that joined the font name
  with its size printed as a float. Every measure formatted a float and
  hashed a long string. The caches are now keyed by a small struct (face
  name, size, text), and hold 64K widths instead of clearing at 4K. A
  text node keeps its last line wrapping, which measuring and drawing ask
  for several times in a pass. CPU over eight Settings page switches:
  12.0 s -> 11.2 s.
- Target app (total `^MISSING`): 0 -> 0.

## objc: side-table shards use spinlocks

- Every Objective-C retain and release locks a shard of the reference
  count side table for one hash probe. Those were pthread mutexes, and
  locking and unlocking them was about 5% of Settings page switches.
  They are spinlocks now, since nothing under them calls out or blocks.
  CPU over eight switches: 11.2 s -> 10.5 s.
- Target app (total `^MISSING`): 0 -> 0.

## The system font maps to Liberation Sans

- CoreText (fonts.c): the sans-serif stand-in for the system font (San
  Francisco), Helvetica, Arial and Lucida Grande prefers Arial/Helvetica-
  metric families (Liberation Sans, Arimo, Nimbus Sans) before Noto Sans
  and DejaVu Sans. DejaVu Sans runs 9-12% wider at UI sizes ("Typography"
  at 13 pt: 77.6 against 68.6 pt), so tight macOS layouts overflowed;
  missing glyphs still fall back to the other fonts.
- Dockerfile: fonts-liberation in the test stage and the runtime image.
- Target app (total `^MISSING`): 0 -> 0.

## stdlib/Foundation: faster UTF-8 strings and JSON decoding

- `String(decoding:as: UTF8.self)` copied every byte one at a time into
  an array, then into another, even from arrays and slices. Bytes that
  are laid out in memory are now read in place. JSON strings without
  escapes are decoded straight from their slice of the input, and the
  decoder builds a coding path only when it throws. The target app
  decodes its workspace state at launch: its first window frame comes
  at about 2.3 s instead of 2.9 s.
- Tests: `tests/swiftlib/foundation.swift` (strings with and without
  escapes, error paths, decoding from arrays, slices and lazy sequences).
- Target app (total `^MISSING`): 0 -> 0.

## Foundation: JSON encoding is linear in object and array size

- The JSON encoder copied an array or object's members each time it added
  one. It also looked for a repeated key by walking all the others. Both
  were quadratic in size: a large `[String: X]` or a long array took
  seconds. Members are now added in place, and objects past 16 members
  keep a key index. A repeated key still replaces its value.
- Test: `tests/swiftlib/foundation.swift` (2,000-key dictionary,
  5,000-element array, repeated keys).
- Target app (total `^MISSING`): 0 -> 0.

## objc/Swift runtime: quarantine setting read once

- Freeing an Objective-C object read `BITTEN_HEAP_QUARANTINE` from the
  environment every time (a walk of the environment), and so did Swift's
  slow deallocation when the quarantine was on. Both are read once now.
  The target app's first frame: about 2.3 s -> 2.15 s.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: menus show no stray separators

- A menu no longer shows a separator at its start or end, or one right
  after another. The target app's pane context menu ends with a
  separator, for items the system would add below it, and showed an empty
  line at the bottom. `BITTEN_MENU_DEBUG` lists each shown menu's items.
- Test: `tests/appkit/basics.m`.
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: appearance changes are observable; debugging switches

- Setting the application's appearance (or a window's) now announces
  `effectiveAppearance` to key-value observers of the application and of
  the windows that follow it, as AppKit does. Views hear
  `viewDidChangeEffectiveAppearance` with their own appearance current,
  so dynamic colours resolved there come out in the new appearance.
- Debugging: `BITTEN_APPEARANCE_DEBUG` logs appearance changes on the
  application, windows and views. `BITTEN_REP_DEBUG=Name` prints matching
  representables' values at each update. `BITTEN_VIEW_TREE=2` now shows
  layer background colours and shape-layer fills.
- Open: switching the target app to dark mode while it runs leaves the
  main window's chrome half light (see `docs/NEXT.md`).
- Test: `tests/appkit/basics.m` (KVO on effectiveAppearance).
- Target app (total `^MISSING`): 0 -> 0.

## AppKit: views' effectiveAppearance is observable

- When the application's, a window's or a view's appearance changes, each
  view whose effective appearance follows it announces `effectiveAppearance`
  to key-value observers. Views with an appearance of their own don't,
  since theirs didn't change.
- `BITTEN_VIEW_DEBUG=Name` prints matching SwiftUI views and modifiers
  (their values and colour scheme) as their bodies are made. With it,
  the live dark-mode issue narrows to the target app's own appearance
  state (`docs/NEXT.md`).
- Test: `tests/appkit/basics.m`.
- Target app (total `^MISSING`): 0 -> 0.

## stdlib: enums print their case

- `print`, `String(describing:)` and interpolation showed only an enum's
  type name: `InterfaceStyle` for both `.light` and `.dark`. They now show
  the case (`dark`), and for a single-payload enum the payload too
  (`value("x")`, `one(5)`). `debugPrint` qualifies it
  (`printing.Shade.dark`), and Mirror reflects the payload, labelled with
  the case. A multi-payload enum shows its case without the payload for
  now.
- The target app keys its window-surface styles by such descriptions.
  After switching to dark mode while running, light and dark read alike,
  and the window chrome kept the light style: a mid-gray title bar and
  light-gray inactive panes. It now turns fully dark, as a dark launch
  does. Inactive windows' panes now also fade, as the app's settings ask.
- Test: `tests/swiftlib/printing.swift` (`enums`).
- Target app (total `^MISSING`): 0 -> 0.

## stdlib: every enum payload prints

- Multi-payload and indirect enum cases now print and reflect their
  payloads too (`pair(a: 1, b: "z")`, `node(…Tree.leaf(1), …Tree.leaf(2))`).
  The runtime copies the value, lets the enum's value witness strip the
  tag (`destructiveProjectEnumData`), reads the payload (from the box for
  an indirect case) and destroys the copy.
- An enum held in an `Any` (a tuple element, say) printed only its type.
  Opening the value gave `Any` again, so the case is now found through
  the value's dynamic type.
- Test: `tests/swiftlib/printing.swift` (`enums`).
- Target app (total `^MISSING`): 0 -> 0.

## Foundation: cheaper JSON coding of small values

- The target app makes about 4,600 small JSON round trips at launch.
  `BITTEN_JSON_DEBUG` logs each encode and decode with its type and size.
  Their cost was the coding machinery, not parsing:
  - Coding paths are now made only when asked for: decoders and encoders
    keep their parent and key instead of an array for every nested
    value.
  - Keyed decoding looks small objects' keys up directly instead of
    building a dictionary for each one.
  - Encoding plain values (strings, numbers, Bool) skips the Date, Data
    and URL casts and the nested encoder.
- 20,000 small round trips: 921 ms -> about 650 ms.
- Tests: `jsonbench` and `jsonpaths` (coding paths still right for keys
  and indices, encoding and decoding) in `tests/swiftlib/foundation`.
- Target app (total `^MISSING`): 0 -> 0.

## Foundation/stdlib: JSON decoding at launch, continued

- The target app's JSON value type tries one type after another, so many
  decodes fail and build errors that carry a coding path. A decoder now
  makes its path once and keeps it, where it was rebuilt up to the root
  on every mismatch. Single-value encoders read their path only when
  asked.
- Arrays and string-keyed dictionaries decoded from JSON reserve their
  size first (`tools/gen-codable.py`). `allKeys` of small objects no
  longer builds a set.
- On the main thread, JSON decoding during the first 2.2 s of launch fell
  by about 30%. First frame: about 2.15 s -> 2.05 s.
- Target app (total `^MISSING`): 0 -> 0.

## libproc: process start time to the tick

- A process's start time (`proc_pidinfo`, `sysctl` `KERN_PROC`) was
  `/proc/stat`'s boot time, which is whole seconds, plus the start
  offset. So it could be up to a second early. It is now wall time now
  minus how long ago the process started by the boot clock, exact to a
  clock tick.
- The target app times its launch from this: its log said the first
  window frame came about 2 s after launch, while a stopwatch said 1.1 s.
  It now says 1.2 s, matching.
- Test: `tests/c/libproc.c`.
- Target app (total `^MISSING`): 0 -> 0.

## dispatch: autorelease pool functions looked up once

- Each dispatched task that drains an autorelease pool looked
  `objc_autoreleasePoolPush` and `Pop` up by name. They are looked up once
  now. CPU over eight Settings page switches: about 10.5 s -> 9.9 s
  (with the JSON changes before it).
- Target app (total `^MISSING`): 0 -> 0.

## Foundation: localized strings without per-character work

- `String(localized:)` and `LocalizedStringResource` escaped "%" by walking
  a string's characters, and formatted every localized string by splitting
  it into characters, even one with nothing to put in. "%" is now found
  among the bytes, and a format without one is returned as it is.
  SwiftUI's `Text` makes these on every rebuild.
- Target app (total `^MISSING`): 0 -> 0.

## CoreText resolves its CoreFoundation and runtime calls once

- CoreText (ct.h, line.c, font.c) and CoreFoundation's attributed strings
  (attributed.c): CALL() and the direct registry lookups (objc_msgSend,
  sel_registerName, the kCFType callbacks) keep the resolved pointer in a
  static per call site instead of hashing the name on every call; lines
  are made and drawn on every page switch.
- Target app (total `^MISSING`): 0 -> 0.

## Paused display links stop waking the process

- QuartzCore: a paused CADisplayLink parks its timer (fire date in the
  distant future) instead of firing 60 times a second only to be ignored;
  unpausing re-arms it. The target app pauses its terminal renderers' links
  between frames, so three links cost ~180 wakeups a second at idle; now the
  event thread wakes ~8 times a second and idle CPU fell from ~11% to ~9%
  (the rest is cursor-blink frames in the software rasterizer).
- AppKit: links from `-[NSView/NSWindow displayLinkWithTarget:selector:]`
  don't fire while the view or window is off screen (no window, ordered
  out, minimized, hidden), as on macOS. Declared in the SDK headers.
- Foundation: NSTimer maps a fire date a century or more away to a disarmed
  dispatch timer (the nanosecond delay used to overflow).
- `BITTEN_DISPLAYLINK_DEBUG=1` prints, per link and second, ticks sent and
  skipped.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI hosts skip rebuilds for changes a newer tree already shows

- A change to what a host's tree watched schedules a rebuild for the next
  main-queue turn. When the host built a new tree in between (its root view
  was set and the window drew), that tree already read the new value, yet
  it was thrown away and built again. The host now counts the trees it
  builds and keeps, and a change seen before the latest build began
  rebuilds nothing. The target app's Shortcuts settings page (~700 ms a
  build here) was built three times per visit, now twice.
- `BITTEN_REBUILD_DEBUG=1` logs each tree build, placement and draw with
  its time, and each invalidation with its reason (observed change, root
  view, appearance, all hosts).
- Test: swiftui `stalechange`.
- Target app (total `^MISSING`): 0 -> 0.

## String split by a literal no longer runs a regex

- _StringProcessing: `split(separator: some RegexComponent)` is
  `@_disfavoredOverload`, as in Swift, so `split(separator: "\n")` in our
  frameworks is the stdlib's Character split again instead of a regex
  search; and a String, Substring or Character separator given to it is
  looked for as text. SwiftUI's text wrapping split every Text's string
  this way on each measure and draw (~5% of a settings page switch, half
  of it in `Regex._all`). 8 page switches: ~8.1 s -> ~7.1 s of CPU.
- Tests: regex `collections` (literal splits, maxSplits, "\r\n" as one
  character, empty pieces).
- Target app (total `^MISSING`): 0 -> 0.

## Observation: cancelling trackings is no longer quadratic

- Each property's waiting trackings were an array, and cancelling one
  (every tracking of a SwiftUI tree, on each rebuild) removed it with a
  linear scan: with many views watching the same property, quadratic. A
  cancelled or fired tracking is now marked done and counted out; a list
  drops its done trackings when they outnumber the live ones, so firing
  order is kept. Trackings hold the lists they joined weakly (no cycle:
  an object that goes away still lets its change handlers go), and only
  those lists, so a new registrar at a gone one's address is untouched.
- Settings page switches: `cancelObservation` 3.3% -> 0.3% of CPU.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: stacking representables' views without quadratic scans

- `_orderPlatformViews` (after every layout of a host) matched the host's
  subviews against the tree's AppKit views with nested linear scans; it
  uses identity sets now. Settings page switches: 6.2% -> 0.6% of CPU.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI text wraps once per width

- `_TextNode` kept one wrapping (width and line limit); drawing asks for
  both the limited and the full wrapping, and measuring and drawing ask at
  different widths, so each draw wrapped the text twice more. It now keeps
  the full wrapping for the last two widths and takes the line limit's
  prefix of it; drawing only asks for the full one under a line limit.
  8 settings page switches: ~7.0 s -> ~6.75 s of CPU.
- Test: swiftui `linelimit` (wrapped text under lineLimit(2): measured
  and drawn as two lines).
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI finds a view type's dynamic properties once

- Every build reflected over every field of every view value and built
  its state key string ("path#field") before checking whether the field
  was a dynamic property at all. The installable fields are now found once
  per struct type (most have none, and are skipped outright), and keys are
  built only for them. Enums are still looked at each time (their fields
  are their current case's). 8 page switches: ~6.75 s -> ~6.4 s of CPU.
- Target app (total `^MISSING`): 0 -> 0.

## swift_retain and swift_release: the common case inline

- The exported entry points called the full retain/release functions (a
  second call, with the quarantine, overflow and deinit handling); they
  now do the common case themselves (a live counted object whose count
  neither overflows nor reaches zero: one compare-and-swap) and call the
  full functions for anything else. 8 page switches: ~6.4 s -> ~6.0 s of
  CPU.
- Target app (total `^MISSING`): 0 -> 0.

## NEXT.md: where speed stands; SwiftUI's per-build set sized up front

- NEXT.md's speed item: current numbers, what is left, and the profiling
  and debug switches added on the way.
- SwiftUI: the set of views seen in a build starts at the last build's
  size instead of growing (and rehashing its long path keys) as it fills.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: ContentUnavailableView as macOS shows it

- The label's icon is shown large (secondary) above its title, the view
  keeps a 16-point margin inside, and it centres itself in the space it
  is given. The target app's Settings ▸ Remote Hosts empty state pulls the
  view in by 10 points top and bottom (allowing for that margin); without
  one its title was drawn above the top of the page.
- Test: swiftui `unavailable`.
- Target app (total `^MISSING`): 0 -> 0.

## SwiftUI materials as nearly opaque as AppKit's

- SwiftUI's `Material` styles drew the window background at 55-95%
  opacity; with no blur behind them, text under a thin material stayed
  readable. They now use at least 96%, as NSVisualEffectView here does.
  (Blur across windows, a palette window over terminal text, would belong
  to the display's compositor.)
- Target app (total `^MISSING`): 0 -> 0.

## The display page blurs behind-window materials

- Display (page.html, display.c): window style flag 256, a behind-window
  material (an NSVisualEffectView blending behind the window): the page
  blurs and saturates what shows through a transparent window
  (backdrop-filter), as a Mac does behind popovers and panels.
## Menus write Page Up, Page Down, Home, End and F-keys as macOS does

- A menu item's key equivalent of a function key other than the arrows
  and forward delete was drawn as its private-use character (a box): the
  target app's tab menu has Move Tab Left/Right on ⌃⇧⇞ and ⌃⇧⇟. Home,
  End, Page Up/Down, Clear, Enter, Back Tab and F1-F35 now have their
  symbols. `BITTEN_MENU_DEBUG` also prints each item's key equivalent.
- Test: appkit basics (menu key labels).
- Target app (total `^MISSING`): 0 -> 0.

## AppKit asks the display to blur behind materials and menus

- A see-through window showing a behind-window NSVisualEffectView (the
  target app's command palette) now sends the display's style flag 256,
  and the page blurs what is behind it (#328). There the material's tint
  is as light as macOS's (at most 80%) instead of nearly opaque. Menus
  are the same kind of window and are blurred behind too; terminal text
  no longer shows through either.
- Menus follow the appearance: dark background, stroke and separators in
  dark mode (their text was already dynamic, so it was white on light).
- Test: appkit basics (which windows have a behind-window material).
- Target app (total `^MISSING`): 0 -> 0.

## CIColor from an NSColor, and back

- `-[CIColor initWithColor:]` (AppKit's CoreImage addition) was missing:
  the target app once died on it during a run of Settings page switches
  (unrecognized selector). It is made from the colour's CGColor (CoreImage
  messages the NSColor, without linking AppKit), and
  `+[NSColor colorWithCIColor:]` goes the other way.
- Test: appkit basics (CIColor round trip).
- Target app (total `^MISSING`): 0 -> 0.

## Selector audit; NSDecimal, layout-manager and attachment gaps filled

- `BITTEN_SELECTOR_DUMP=path` writes every method name loaded classes
  implement with each SIGUSR1 report, and `tools/selector-audit.py`
  compares that with a program's `__objc_selrefs`: the target app sends
  39 selectors nothing implements (after a crash on one, #331).
- Filled: `-[NSDecimalNumber initWithDecimal:]`, `+decimalNumberWithDecimal:`
  and `decimalValue` (NSDecimal is Swift's Decimal); NSLayoutManager's
  `glyphIndexForCharacterAtIndex:`, `characterIndexForGlyphAtIndex:`,
  `defaultBaselineOffsetForFont:`, `extraLineFragmentRect`(and its
  container); NSTextView's `usesFindPanel`; NSAttributedString's
  `attributedStringWithAttachment:`; NSView's Look Up
  (`showDefinitionForAttributedString:…`, no panel).
- Tests: foundation more (NSDecimal round trips, NaN, zero), appkit basics.
- Target app (total `^MISSING`): 0 -> 0.

## CoreImage makes QR codes

- `CIQRCodeGenerator` (and CIFilterBuiltins' `+[CIFilter QRCodeGenerator]`
  with `message` and `correctionLevel`), which the target app sends
  (`tools/selector-audit.py`): the message in byte mode at the smallest
  version (1-40) its level allows, Reed-Solomon error correction over
  GF(256) in interleaved blocks, finder, timing and alignment patterns,
  format and version information, and the mask of least penalty. The
  output is one pixel per module, black on white, with a one-module
  margin; a message too long for version 40 gives no image.
- Checked by decoding: versions 1-20 at all four levels read back with
  OpenCV's QRCodeDetectorAruco (`BITTEN_QR_OUT=dir` writes the test's
  codes as PGM images).
- Test: media `qrcode` (137 tests).
- Target app (total `^MISSING`): 0 -> 0.

## CoreImage over Metal textures; two ScreenCaptureKit calls

- `-[CIImage initWithMTLTexture:options:]` (and `+imageWithMTLTexture:`)
  read the texture's pixels (8-bit RGBA or BGRA) through Metal's
  `getBytes:…` (messaged, not linked); `+[CIContext
  contextWithMTLDevice:(options:)]` makes the CPU context.
- ScreenCaptureKit: `+[SCShareableContent
  getCurrentProcessShareableContentWithCompletionHandler:]` (nothing to
  share, as for the others) and `SCStreamConfiguration.captureResolution`.
- All sent by the target app (selector audit).
- Test: media (texture to image, both calls).
- Target app (total `^MISSING`): 0 -> 0.

## NEXT.md: what the selector audit leaves

- The selectors the target app sends that nothing implements are now all
  compare-only, behind `#available(macOS 26/27)` or respondsToSelector:,
  or sent to TextKit 2 objects it never gets; NEXT.md says so.
- Target app (total `^MISSING`): 0 -> 0.

## Asset catalogs mapped, not copied into malloc

- NSData honours `NSDataReadingMappedIfSafe`/`MappedAlways`: a regular
  file is mapped read-only and unmapped when the data goes (a mutable
  read still copies).
- The asset catalog reader maps its .car file, as CoreUI does, and its
  rendition and facet values point into the mapping instead of copies.
  The target app's two catalogs (about 22 MB) were read whole into malloc
  and their renditions copied again (11 MB): malloc in use after opening
  Settings went from ~65 MB to ~42 MB, resident memory ~210 MB to ~150 MB.
- Test: foundation more (mapped reads).
- Target app (total `^MISSING`): 0 -> 0.

## Two malloc arenas

- mrun limits glibc malloc to two arenas (unless `MALLOC_ARENA_MAX` is
  set). With one per core's worth of threads, each dispatch worker's
  arena kept its own freed memory: over 54 Settings page switches the
  target app's malloc held 136 -> 154 MB and resident memory 193 -> 211 MB
  with in-use flat at 83 MB; with two arenas held stays at 125 MB and
  resident at 190 MB. Page-switch CPU is unchanged within noise.
- Target app (total `^MISSING`): 0 -> 0.

## Descriptions checked against Swift's own; CoreGraphics overlay API; IndexPath

- New test swiftlib `describe`: String(describing:) and
  String(reflecting:) of 66 kinds of value (numbers, strings, optionals,
  collections, tuples, structs, generic structs, enums with payloads,
  indirect enums, raw-value enums, errors, ranges, metatypes, Result,
  AnyHashable, existentials, classes) against what the Linux toolchain's
  standard library prints; all already matched.
- CoreGraphics: CGPoint, CGSize, CGVector and CGRect print as Apple's
  overlay prints them ("(1.0, 2.5)", "(x, y, w, h)"), not as plain structs;
  and the overlay's conveniences exist (`.zero`, `.null`, `.infinite`,
  Int/Double initialisers, min/mid/max, width/height, standardized,
  integral, insetBy, offsetBy, union, intersection, intersects, contains,
  applying).
- Foundation: `IndexPath` (it was missing); Foundation descriptions
  (Data, URL, UUID, Date, Decimal, IndexPath, NSRange) checked.
- Target app (total `^MISSING`): 0 -> 0.

## Strings, numbers and JSON checked against Swift's own

- New test swiftlib `behaviour`: 60 results of string operations
  (case mapping, comparison, splitting, trimming, parsing), number
  printing and arithmetic, String(format:), sorting, and JSON encoding
  and decoding (sorted keys, pretty printing, slashes, dates, data, key
  strategies, escapes, errors) against Swift 6.3's standard library and
  swift-foundation run on Linux. Three differed:
  - `capitalized` upper-cased a word's first letter instead of title-casing
    it; Unicode.Scalar's `titlecaseMapping` now has the letters whose title
    form differs (ǅ, ǈ, ǋ, ǲ, ligatures, ß, Greek with subscript iota).
  - String(format:) with bytes that aren't UTF-8 (a %s given something not
    a C string) gave an empty string; the rest of the text is kept, the
    bad bytes as U+FFFD.
  - convertToSnakeCase of "URLString": swift-foundation on Linux writes
    "u_rl_string", Foundation on macOS "url_string", as ours does; the test
    expects macOS's.
- Target app (total `^MISSING`): 0 -> 0.

## Foundation checked against swift-foundation; NumberFormatter and more

- New test swiftlib `fbehaviour`: 53 results of DateFormatter,
  ISO8601DateFormatter, NumberFormatter, Calendar, URLComponents and URL
  paths, Data (base64, encodings), PropertyListEncoder XML, CharacterSet,
  NSRegularExpression and Swift Regex, against swift-foundation on Linux
  with fixed locales and UTC. What differed or was missing:
  - NSNumberFormatter did not exist: added (none, decimal, currency and
    its ISO code, plural and accounting forms, percent, scientific, and
    English spell-out and ordinal; rounding modes, digit counts,
    significant digits, prefixes and suffixes, parsing), with a table of
    common locales' separators and currencies.
  - NSObject is CustomStringConvertible and CustomDebugStringConvertible
    (as on macOS), so Objective-C objects print their -description in
    Swift ("1234.5", not "__NSCFNumber").
  - `URL(string:relativeTo:)` resolves the reference by RFC 3986 instead
    of appending it as a path component.
  - `range(of:options:)` and `replacingOccurrences(of:with:options:)`
    honour `.regularExpression` (with `$1` templates).
- stdlib: `RangeReplaceableCollection.filter` returns `Self`, so
  `"abc".filter { ... }` is a String, not `[Character]`.
- Target app (total `^MISSING`): 0 -> 0.

## Scanner, Measurement, normalization and more, checked against Linux Foundation

- New test swiftlib `mfbehaviour`: 44 results of NSString path and
  comparison operations, normalization, line and component splitting,
  Scanner, ByteCountFormatter, Measurement conversion and collection
  algorithms, against the Linux toolchain. What was missing or differed:
  - stdlib: `Dictionary(grouping:by:)`; `String.Index.utf16Offset(in:)`.
  - Foundation: `Scanner` (NSScanner with its classic methods and the
    Swift ones: scanInt, scanDouble, scanString, scanCharacters(from:),
    scanUpToString, scanCharacter, currentIndex); `Measurement` with
    `Unit`, `Dimension`, `UnitConverterLinear` and the common dimensions
    (length, mass, duration, temperature, speed, volume, area, angle,
    information storage, energy, pressure, frequency, power);
    `precomposed/decomposedStringWith{Canonical,Compatibility}Mapping`
    (NFC, NFD, NFKC, NFKD; the common compatibility mappings);
    `padding(toLength:withPad:startingAt:)`; `enumerateLines`.
  - Diacritic-insensitive comparison and `folding` drop accents rather
    than only lower-casing; `localizedStandardCompare` breaks ties as
    collation does (unaccented, then lower case, first).
- Target app (total `^MISSING`): 0 -> 0.

## Numbers, string algorithms and Codable synthesis checked; collection searching

- New test swiftlib `stdbehaviour`: 46 results of Double and Float
  printing over tricky values, integer edge cases and overflow reporting,
  parsing, split variants, string algorithms, Character and Unicode.Scalar
  properties, stable sorting and Codable synthesis (enums with payloads,
  integer-keyed dictionaries, nested optionals, the decoding errors and
  their paths, non-conforming floats), against Swift 6.3 on Linux. What
  was missing or differed:
  - _StringProcessing's collection algorithms without regexes:
    `ranges(of:)`, `firstRange(of:)`, `contains(_:)`,
    `replacing(_:with:maxReplacements:)`, `replace`, `trimmingPrefix`
    (a sequence, a predicate or a regex) and `trimPrefix`. The regex
    versions are disfavoured, as in Swift, so `"aaa".replacing("aa",
    with: "b")` replaces text rather than compiling a pattern.
  - JSONEncoder wrote a Float through its Double value
    (0.10000000149011612); it writes the Float's own digits (0.1).
- Target app (total `^MISSING`): 0 -> 0.

## FormatStyle: currencies, notations, signs, rounding, byte counts, date fields, durations

- New test swiftlib `formats`: 39 results of FormatStyle against
  swift-foundation on Linux with fixed locales and UTC; all now match.
- Numbers: one formatter for the integer, floating-point and Decimal
  styles, rounding on the shortest decimal digits by any rounding rule
  (and increment), with sign strategies (`.always()`), notations
  (`.compactName` "1.5K", `.scientific`), decimal-separator display,
  integer-length limits and scale; significant digits round the integer
  part too ("98,800", as ICU; the old formatstyle test expected "98,765").
  Currency styles (`.currency(code:)` for Double, Int and Decimal) go
  through NumberFormatter; `Decimal.FormatStyle` and parsing strategies
  for integers and currencies; `ByteCountFormatStyle`.
  The modifier methods stay concrete on each style: the target app binds
  `FloatingPointFormatStyle.precision(_:)` and friends by symbol (a first
  version that moved them into a protocol extension aborted it).
- Dates: the time zone is honoured; field-by-field styles (`.year()`,
  `.month(.wide)`, `.day()`, `.weekday()`, `.hour()`, `.minute()`, ...);
  long and complete dates join their time with " at "; ISO 8601 field
  selection (`.year().month().day()`); `Date(_:strategy:)` with
  `.iso8601`.
- Durations: `.time(pattern:)` ("1:02:05") and `.units(allowed:width:)`
  ("1 hr, 2 min, 5 secs").
- Target app (total `^MISSING`): 0 -> 0 (checked with `mrun --check`).

## Concurrency checked against Swift's own; AsyncSequence algorithms; TaskLocal

- New test swiftlib `concbehaviour`: 18 results that don't depend on
  scheduling (async let, task groups and their errors, actors, AsyncStream
  and makeStream, AsyncThrowingStream, task-local values in child,
  unstructured and detached tasks, cancellation, checked continuations),
  against Swift 6.3 on Linux; all match (stable over repeated runs).
- `_Concurrency` gains the standard async algorithms with their sequence
  types: `map`, `filter`, `compactMap`, `flatMap`, `prefix(while:)`,
  `drop(while:)` (each also throwing), `prefix(_:)`, `reduce(into:)`,
  `min`/`max` (by a predicate or Comparable).
- `@TaskLocal` (`TaskLocal`, `withValue` sync and async, `$name`) over the
  runtime's existing task-local storage.
- Target app (total `^MISSING`): 0 -> 0.

## Regex checked against Swift's own: options, lookahead, backreferences, RegexBuilder

- New test swiftlib `regexbehaviour`: 55 results (39 patterns' matches
  and captures, match/replace/split APIs, and RegexBuilder) against Swift
  6.3's _StringProcessing on Linux; all match. What the engine lacked:
  - `^` and `$` matched at every line break; now only at the input's
    ends unless `(?m)`. Scoped options `(?ismx-ismx)` and `(?i:...)`,
    `(?s)` (dot matches newlines) and `(?x)` (whitespace and comments).
  - Lookahead `(?=...)` and `(?!...)`, atomic groups `(?>...)`;
    lookbehind is rejected, as Swift 6.3 rejects it.
  - Backreferences `\1` and `\k<name>`; `\Q...\E`; `\X`; `\p{...}` and
    `\P{...}` (general categories and common binary properties); set
    intersection `[a-c&&b-d]`.
  - `match.0` on any Match (Swift's `(Output, _doNotUse: ())` key path).
- RegexBuilder: builder blocks accumulate up to six captures; `ChoiceOf`,
  `Lookahead`, `NegativeLookahead`, `Anchor`, repetition behaviours
  (`.reluctant`, `.possessive`), `Repeat` forms, `Reference` with
  `Capture(as:)` and `match[ref]` (and as a component), captures with
  `transform:`, and `TryCapture`.
- Target app (total `^MISSING`): 0 -> 0.

## Observation's macros; @Observable checked against Swift's own

- The Observation overlay declares `@Observable`, `@ObservationTracked`
  and `@ObservationIgnored` (expanded by the toolchain's ObservationMacros
  plugin), so Swift code built here can use the macro rather than writing
  registrar calls by hand.
- New test swiftlib `obsbehaviour`: 15 results with @Observable models
  (tracked reads, one change per tracking, ignored and computed
  properties, collection mutation, nested objects, nested tracking,
  unread properties, equal values not notifying as the macro now
  expands) against Swift 6.3 on Linux; all match.
- Target app (total `^MISSING`): 0 -> 0.

## Calendar, serialization and binary plists checked against Swift's own

- New test swiftlib `calbehaviour`: 33 results of Calendar arithmetic
  across daylight-saving changes, components between dates, ordinality,
  matching and enumeration, time zones, DateComponents and DateInterval,
  JSONSerialization, binary property lists and Data, against the Linux
  toolchain's Foundation. What was missing or differed:
  - A local time inside a spring-forward gap resolved an hour early
    (2:30 as 1:30); it takes the offset before the change (3:30), and an
    ambiguous fall-back time the earlier instant.
  - DateComponents' description is Foundation's ("month: 2 day: 29
    isLeapMonth: false ").
  - `Calendar.ordinality(of:in:for:)`, `enumerateDates(startingAfter:...)`,
    `TimeZone.nextDaylightSavingTimeTransition(after:)`.
  - JSONSerialization's Swift API (`data(withJSONObject:options:)` and
    `jsonObject(with:options:)` throwing, with option sets) and
    PropertyListSerialization's (`propertyList(from:options:format:)`,
    `data(fromPropertyList:format:options:)`).
  - `NSNull()` made a new object; it is the one NSNull (JSONSerialization
    compares by identity and rejected it).
  - Binary property lists can be written ("bplist00": shared equal
    values, as CoreFoundation writes them, UIDs for keyed archives);
    PropertyListEncoder's default binary output was XML.
- Tests: foundation archive (binary keyed archive, binary plist round
  trip), swiftlib foundation (bridging, NSNull).
- Target app (total `^MISSING`): 0 -> 0.

## Files and processes checked against Swift's own; FileManager's Swift API

- New test swiftlib `filebehaviour`: 28 results of FileManager
  (directories with and without intermediates, attributes, copy, move,
  remove, enumeration, subpaths, symbolic links, permissions), URL
  resource values, reading and writing strings and data, FileHandle and
  Process, in /tmp/bitten-fm-diff, against the Linux toolchain's
  Foundation; all match once FileManager's Swift API is Apple's:
  `contentsOfDirectory(atPath:)`, `subpathsOfDirectory(atPath:)`,
  `destinationOfSymbolicLink(atPath:)` and `attributesOfItem(atPath:)`
  throw (their returns are nullable, as in Apple's headers), and the
  attribute keys and file types are the typed `FileAttributeKey` and
  `FileAttributeType`.
- Target app (total `^MISSING`): 0 -> 0.

## Reflection differential test

`tests/swiftlib/reflbehaviour` (30 cases checked against the native toolchain: Mirror, key paths, type names, casts) found and fixed:
- Mirror: `superclassMirror`, tuple labels `.0`, and leaf mirrors with no children for numbers, Bool, String, Character and scalars. Printing a tuple still leaves out the positional labels.
- Dynamic casts between Array, Dictionary and Set of other element types (`any as? [Any]`, `as? [String: Any]`): casts.c hands these to stdlib helpers that cast element by element.
- `AnyKeyPath.debugDescription` (`\Root.a.b?.c!`): stored offsets are mapped back to field names through field descriptors.

Target app (total `^MISSING`): 0 -> 0.

## Codable differential test

`tests/swiftlib/codbehaviour` (63 cases: JSON key, date, data and float strategies; nested, unkeyed and super containers; error paths; property list coders) found and fixed:
- `URL(string:)` percent-encodes characters a URL cannot hold (`"file:///tmp/a b"`), as Foundation does for apps built with the macOS 14 SDK or later. It used to return nil.
- JSONDecoder and JSONSerialization accept one trailing comma in arrays and objects.
- JSONEncoder writes Decimal as a plain number, and JSONDecoder reads it from the number's own digits.
- Error coding paths: a non-conforming Double names its key; the ISO 8601 date error reports the enclosing path, as Apple's coder does.

Target app (total `^MISSING`): 0 -> 0.

## Numeric differential test

`tests/swiftlib/numbehaviour` (69 cases: parsing and printing, integer and floating-point arithmetic, rounding, strides, ranges, SIMD) found and fixed:
- `dividingFullWidth` was missing. It is now generic long division on magnitudes, so no 128-bit division helpers are needed.
- `ClosedRange.clamped(to:)`, `ClosedRange.overlaps` (with closed and half-open ranges) and `Range.overlaps(ClosedRange)`.
- `PartialRangeFrom` is a Sequence (`(1...).prefix(3)`, `zip(1..., xs)`).
- New stdlib/SIMDExtras.swift:
  - vector-scalar integer operators, comparisons with a scalar, and mask logic (`.&`, `.|`, `.^`, `.!`);
  - `replacing(with:where:)`, `pointwiseMin`/`pointwiseMax`, `clamped`, `addingProduct`, and per-lane bit counts;
  - SIMD4 low/high halves and even/odd halves.
- `Double.random(in: a..<b)` could return b when rounding the product landed on it. It now draws again, as Apple's does.

Float16 is left out because it is unavailable on Intel Macs.

Target app (total `^MISSING`): 0 -> 0.

## Collections differential test

`tests/swiftlib/collbehaviour` (34 cases: arrays, slices, dictionaries, sets, lazy sequences, strings as collections, nested descriptions) found that these were missing. The new stdlib/SequenceExtras.swift adds:
- `prefix(while:)` and `drop(while:)`, both eager (Sequence and Collection) and lazy (`LazyPrefixWhileSequence`, `LazyDropWhileSequence`)
- `starts(with:)`, `lexicographicallyPrecedes` and `count(where:)`
- `sequence(first:next:)` and `sequence(state:next:)` (`UnfoldSequence`), and `AnySequence`
- tuple `==`, `!=`, `<`, `<=`, `>` and `>=` for arities 0 and 2 through 6

Also fixed:
- ReversedCollection is lazy when its base is, so `xs.lazy.reversed().map` stays lazy.
- Function values print as `(Function)`.

Target app (total `^MISSING`): 0 -> 0.

## Data and URL differential test

`tests/swiftlib/databehaviour` (39 cases: Data, URL, URLComponents, percent encoding, UUID, `String(format:)`, Foundation String APIs) found and fixed:
- `URL.user` and `URL.password` were stubs that returned nil. NSURL now parses the userinfo (`-user` and `-password`). It also keeps the scheme's case as written and strips the brackets from an IPv6 host.
- Format strings handle positional arguments (`%2$@ %1$@`). A first pass learns each position's type, then the va_list is read in order. This covers NSString, NSLog and exceptions.
- Collections that are their own slice (Data, ArraySlice, Substring) keep their indices through `removeFirst`, as in Apple's library.
- `URL.appending(path:)` no longer leaves a directory's trailing slash behind; `URL.appending(queryItems:)` is added.
- URLComponents:
  - `URLComponents(string:)` percent-encodes invalid characters, as for the macOS 14 SDK;
  - query items keep `+`.
- `addingPercentEncoding` always encodes non-ASCII characters.
- New string methods:
  - `uppercased(with:)`, `lowercased(with:)` and `capitalized(with:)`, with Turkish and Azerbaijani i;
  - `commonPrefix(with:options:)`.

Target app (total `^MISSING`): 0 -> 0.

## Language-features differential test

`tests/swiftlib/langbehaviour` adds 31 cases, checked against Swift 6.3 on Linux. They cover:
- protocols with associated types, opaque and existential types
- property wrappers and result builders
- enums: raw values, CaseIterable, indirect
- typed throws, Result and LocalizedError
- parameter packs, in functions and in generic types
- dynamic member lookup and dynamic calls
- noncopyable types
- class hierarchies with class methods
- optionals and pattern matching
- literals

All matched on the first run, so the test guards the runtime's metadata, witness tables and pack handling. It builds for macOS 15.

Target app (total `^MISSING`): 0 -> 0.

## AttributedString differential test

`tests/swiftlib/attrbehaviour` (21 cases: custom attribute scopes, runs, mutation, merging and transforming attributes, character views, descriptions, NSAttributedString basics) needed most of AttributedString's public API.

New in the API:
- `AttributeDynamicLookup` is now the root of attribute key paths, as on Apple. The Foundation scope is declared here; SwiftUI extends it with its own (`s.foregroundColor`). Custom scopes work the same way.
- `AttributeContainer().key(value)` builders.
- `runs` (`Runs`, `Run`) and `runs[\.key]` / `runs[\.a, \.b]` slices, also on substrings.
- `transformingAttributes`, `replaceAttributes`, and `mergeAttributes(_:mergePolicy:)`.
- A settable `characters` view: kept characters keep their attributes, and new ones take the attributes of the character before.
- A `unicodeScalars` view.
- `index(_:offsetByCharacters:)` and `range(of:options:locale:)`, on substrings too.

Also changed:
- Descriptions use Apple's format: `text {\n\tkey = value\n}`.
- `NSAttributedString.Key` is a typed extensible enum as on Apple. AppKit's key constants have that type, and `NSLinkAttributeName` is added. At the ObjC level the keys are still NSString, so the ABI does not change.

Target app (total `^MISSING`): 0 -> 0.

## Unicode differential test

`tests/swiftlib/unibehaviour` (86 cases: grapheme breaking for emoji, flags, ZWJ sequences and Indic clusters; scalar and Character properties; canonical equivalence; case mapping; string views; transcoding) found:
- `Unicode.Scalar.Properties.canonicalCombiningClass` and the `Unicode.CanonicalCombiningClass` type were missing.
- `numericValue` was nil for fractions and large values (½, Ⅿ). The 378 such scalars from UnicodeData.txt are in the new stdlib/UnicodeNumeric.swift, parsed on first use.
- `String(Substring.UTF8View)` and `String(Substring.UTF16View)` (failable) and `String(Substring.UnicodeScalarView)` were missing, and so were `UTF8.width` and `UTF16.width`.
- Escapes pad their hex digits as Apple's do: `\u{07}`, `\u{00E9}`. The older printing test's hand-written `\u{1}` is now `\u{01}`.

Grapheme breaking and the properties themselves all matched. Scalar names (`properties.name`) are left out: they would need about 1 MB of tables, and the target app does not use them.

Target app (total `^MISSING`): 0 -> 0.

## Dispatch differential test

`tests/swiftlib/dispbehaviour` (20 cases: serial and concurrent queues, barriers, groups, semaphores, work items, asyncAfter, time arithmetic, QoS, DispatchData, queue-specific values, target queues and suspension, timer and data sources) found these missing from the Dispatch overlay:
- `DispatchWorkItem`, entirely. It is now pure Swift over a lock and a group: perform, wait (with timeouts), notify, cancel and the barrier flag. The queue and group entry points that take work items are added too.
- `DispatchQueue.qos`. `dispatch_queue_get_qos_class` now returns the queue's own QoS, unspecified unless one was given, as Apple's does, instead of walking to the target.
- The instance method `getSpecific(key:)`.
- DispatchData:
  - `subdata(in:)`, `copyBytes(to:from:)` and `regions`;
  - `init(bytesNoCopy:deallocator:)` and the typed `append` overloads.

Target app (total `^MISSING`): 0 -> 0.

## Foundation runtime differential test

`tests/swiftlib/frtbehaviour` (11 cases: NotificationCenter, OperationQueue and operations, Timer and RunLoop, locks, conditions and threads, ProcessInfo) found:
- Bridged dictionary keys did not find their Swift keys. A `userInfo["k"]` lookup on a posted notification failed because the bridged key was an AnyHashable of an NSString, whose hash differs from the String's. Now:
  - NSString and NSNumber have custom AnyHashable representations (String; Bool or number), as Apple's do.
  - AnyHashable normalizes numbers as Apple's library does: `AnyHashable(UInt8(1)) == AnyHashable(1) == AnyHashable(1.0)`, with equal hashes, while `base` keeps the original type. Integer and floating-point boxes hash their canonical value directly.
  - The older anyhashable test's "different numeric types differ" check is reversed to match the native result.
- NSConditionLock was missing; it is added. `lockBeforeDate:` is added to NSLock and NSRecursiveLock.
- `RunLoop.run(mode:before:)` and `run(until:)` were not imported under those names; the header now names them.
- Casting an Objective-C block object to a block-convention function type is allowed, so NSArray<block> bridges to `[() -> Void]` (`BlockOperation.executionBlocks`).

Page-switch CPU is unchanged: 6.4–6.5 s with the change against 6.4–6.8 s without it in an A/B.

Left out because Linux is no reference here:
- UserDefaults: swift-foundation hangs or returns wrong URLs.
- `Notification ==` with userInfo: corelibs ignores userInfo, while Apple's Darwin overlay compares it, as bitten does.
- `Thread.name` after the thread exits.

Target app (total `^MISSING`): 0 -> 0.

## Concurrency differential test 2

`tests/swiftlib/conc2behaviour` adds 22 async cases. They cover:
- Duration arithmetic and descriptions, and clocks
- AsyncThrowingStream, buffering policies and `onTermination`
- cancellation and its handlers, and `checkCancellation`
- task groups: completion order, throwing, cancelled, discarding and empty
- continuations, priorities and `async let`

Only the async `Clock.measure` was missing; it is added, with `Clock.sleep(for:tolerance:)`. scratchpad gen.py now also writes async drivers (start the task, run the main queue, finish).

Target app (total `^MISSING`): 0 -> 0.

## One build per Settings page visit

Visiting a Settings page built it twice. The page's hosting view rebuilt for the app's rootView change in the layout pass. Then the observed selection change arrived a turn later through `Task { yield }`, the scene host rebuilt, and its update set the page's rootView again, rebuilding the page a second time (Shortcuts: about 600 ms each).

Now:
- Observed changes made on the main thread are recorded as they happen (`_GraphHost.pending`). A host about to rebuild in a layout pass applies them first.
- A host does not rebuild while an enclosing host is waiting to rebuild. It defers to the next pass, so the outer host re-roots it first and it builds once.
- `NSHostingView.rootView` set to an identical value (identical bytes; for AnyView, the same boxed type with identical bytes) no longer rebuilds. The app's page values carry fresh closures and key paths, so this does not fire for them; it covers simpler hosts.

Eight Settings page switches went from about 6.4 s to 4.5–4.9 s of CPU. Every page, dark and light mode, and the command palette render as before.

Target app (total `^MISSING`): 0 -> 0.

## dump(_:)

The standard library had no `dump`. The new stdlib/Dump.swift writes Swift's format:
- `▿`, `▹` and `-` bullets, with names and indentation;
- `#n` numbers for class instances and metatypes, so a repeated reference prints only its number;
- `super:` lines;
- element counts for collections, tuples, dictionaries and sets;
- descriptions or the type (and an enum's case) as the summary;
- the `maxDepth` and `maxItems` cut-offs with their "(n more children)" lines.

`tests/swiftlib/dumpbehaviour` (34 cases against Swift 6.3) matched on the first run, so the Mirrors of collections, optionals, tuples, enums and class hierarchies match too.

Target app (total `^MISSING`): 0 -> 0.

## Swift deallocation skips the side table

Every Swift class instance's deallocation looked itself up in the Objective-C runtime's side table (a lock and a cache-missing probe) to clear weak references and associated objects. Almost no object has any. Changes:
- A new refcount bit, `RC_OBJC_SIDE`, takes bit 34; the strong count keeps 29 bits.
- The runtime sets the bit on a Swift-refcounted instance when it makes a side entry for it.
- Deallocation consults the side table only when the bit is set.

In a profile of Settings page switches, `rc_find` fell from 2.6% to 1.4% of samples; the dealloc part (1.45%) is gone.

`tests/swiftlib/objcside` checks two things on pure Swift objects: an associated object is released, and an Objective-C `__weak` reference is cleared. With the mark disabled the test crashes.

`objc_AssociationPolicy` is an enum in Swift, as in Apple's header (`.OBJC_ASSOCIATION_RETAIN`).

Target app (total `^MISSING`): 0 -> 0.

## NSRegularExpression differential test

`tests/swiftlib/nsrebehaviour` (32 cases against ICU through swift-foundation) covers:
- options, captures and named groups, lookaround, Unicode, empty matches
- replacement templates, escaping, counting, enumeration with stop
- String's `.regularExpression` searches

Everything matched except full case folding. Case-insensitively, a literal whose folding is several characters now also matches that folding, so `straße` finds `STRASSE`, as ICU does. This covers ß, ẞ, ŉ and the ff/fi/fl/ffi/ffl/st ligatures.

Target app (total `^MISSING`): 0 -> 0.

## ListFormatter's Swift API

ListFormatter's `stringFromItems:` now imports as `string(from:)`, as on Apple, and the class has the `locale` property. A probe against Apple outputs I'm confident of checked the other formatters the target app uses (ByteCountFormatter, DateComponentsFormatter, RelativeDateTimeFormatter and the list format style); they gave the expected text. Linux's Foundation has none of these classes, so they have no differential test. `tests/swiftlib/listformatter` covers the fixed API.

Target app (total `^MISSING`): 0 -> 0.

## Text editing keys; a side-effect-free selector dump

The selector audit (`BITTEN_SELECTOR_DUMP` with `BITTEN_ALLOC_STATS`) realized every class while the program ran. That set up classes the program never used, mid-run. Once it ended with the updater's `SUAutomaticallyUpdate` preference turned off, and once with a crash at exit. The dump now reads unrealized classes' own method lists, and their pending categories, from their read-only data without realizing them. The preference, restored at once, stays as it was.

The audit then found NSTextView key-binding actions that the key interpretation sends but nothing implemented. Each of these did nothing in the app's text fields (the Settings search field is a text view):
- Option-arrows (`moveWordLeft:`/`moveWordRight:`) and Option-Delete (`deleteWordBackward:`/`deleteWordForward:`);
- every Shift-arrow selection (`move…AndModifySelection:`). These now extend from an anchor and can come back over it;
- Shift-Tab (`insertBacktab:`).

Also:
- In a field editor, Tab and Shift-Tab move between controls. The window's key-view loop is implemented as AppKit makes it without full keyboard access: editable text fields, text views and tables in reading order. `selectNextKeyView:` and `selectPreviousKeyView:` were empty stubs.
- tests/appkit/text checks the word moves, extending selection and the key-view loop.
- In the app, typing "font size" in Settings search, then Option-Left and "X", gives "font Xsize". Shift-Left twice and "Y" give "fontYsize", and Option-Delete leaves "size".

Target app (total `^MISSING`): 0 -> 0.

## Undo in text views

NSTextView's `undo:` and `redo:` reached the undo manager, but no edit ever registered anything, so Cmd-Z did nothing in the app's text fields. Now, when `allowsUndo` is set, every replacement registers its inverse. Characters typed one after another extend a single "Typing" step, and moving the selection or a new line ends it. Undoing and redoing select the text put back. NSResponder's `undoManager` is declared in the header. In the app, typing "theme" in Settings search, then Cmd-Z, empties the field, and Cmd-Shift-Z brings it back. tests/appkit/text checks the coalescing, undo and redo of typing and of a word deletion, and that nothing is registered when undo is off.

Target app (total `^MISSING`): 0 -> 0.

## Triple-click

A triple click in a text view selects the paragraph with its line ending, as AppKit does (the whole field in a single-line field). tests/appkit/text checks it after the double-click word selection.

Target app (total `^MISSING`): 0 -> 0.

## Text view context menu

Right-clicking in a text field showed nothing. NSTextView now has AppKit's `+defaultMenu`: Cut, Copy and Paste, enabled when they apply, and a Transformations submenu (Make Upper Case, Make Lower Case, Capitalize). It also implements `uppercaseWord:`, `lowercaseWord:` and `capitalizeWord:`, which work on the selection or the word at the insertion point. A view's own menu still comes first, and the delegate's `textView:menu:forEvent:atIndex:` can change the default one. It shows in the app's Settings search field; tests/appkit/text checks the enabled states, the transformations, and that an own menu takes precedence.

Target app (total `^MISSING`): 0 -> 0.

## Observation stops with its render context

A SwiftUI render context now cancels its Observation registrations when it goes. They used to stay in the observed objects' waiter lists until a watched property changed.

While hunting a small growth across Settings open/close cycles (`BITTEN_ALLOC_STATS` with `BITTEN_ALLOC_TOP`, then `BITTEN_FIND_REFS`), the contexts themselves turned out to be freed. What remains, about 50 small objects per visit, are the app's own `withObservationTracking` registrations on long-lived models, whose `onChange` keeps the window's models. Apple's Observation keeps those until a change too.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI TextField edits like a text field

bitten's SwiftUI TextField kept its focus in a weak reference to its node. The rebuild that each keystroke causes made a new node, so typing stopped after one character unless the field used `@FocusState`. The field also only appended or deleted at the end.

Now:
- Each field's editing state (focus, insertion point, selection anchor, horizontal scroll) lives in the render context under the field's path and survives rebuilds.
- Arrows move the insertion point: with Option by word, with Command to the ends, with Shift selecting.
- Delete and forward delete remove the selection, a character or (with Option) a word.
- A click places the insertion point.
- Cmd-A, Cmd-C, Cmd-X and Cmd-V work, as do the Edit menu's `copy:`, `cut:`, `paste:` and `selectAll:` sent to the hosting view. A paste's line breaks become spaces.
- Long text scrolls to keep the insertion point visible, and the selection is drawn.
- Key events carry their modifiers to the tree (`_KeyboardFocus.modifiers`).

`UnicodeScalar`, the stdlib typealias, was missing and is added. tests/swiftlib/swiftui `textfield` checks the editing, including through a rebuild mid-edit. The target app's own fields are AppKit text views, so the app is unchanged.

Target app (total `^MISSING`): 0 -> 0.

## Process differential test

`tests/swiftlib/procbehaviour` adds 12 cases. They cover:
- Process with arguments, environment, working directory, piped input and output
- exit statuses and signals, and launch failures
- termination handlers, `terminate()` and `Process.run`
- Pipe and FileHandle basics

All matched swift-foundation on the first run, so the test stands as a regression guard (a missing executable's error is checked only for failing, since its code differs between Linux and macOS).

Target app (total `^MISSING`): 0 -> 0.

## Locale and TimeZone differential test

`tests/swiftlib/locbehaviour` (22 cases against ICU through swift-foundation) needed most of Locale's modern API. Changes:
- Locale gets Apple's typed parts:
  - the `LanguageCode`, `Region`, `Script`, `Currency` and `MeasurementSystem` structs. `LanguageCode` was a String typealias; the target app binds none of these;
  - `language` (with each language's usual script);
  - `region`, `currency`, `currencySymbol` and `measurementSystem`, and the quotation delimiters;
  - `Locale.Components`, and identifiers from and to components.
- `regionCode` no longer takes a script ("zh_Hans_CN" is CN, not Hans).
- Separators: Arabic decimal and grouping separators, the no-break space that fr_CA groups with, and the ’ that de_CH groups with.
- Calendar derives `firstWeekday` and `minimumDaysInFirstWeek` from its locale's region (CLDR week data), unless set. Its month and weekday names and day periods come from the locale's language: de, fr, es, it, pt, ja, zh and ar, and lower-case am/pm for British English and similar.
- `TimeZone.daylightSavingTimeOffset` measured against the zone's first standard type, which is usually local mean time, so New York gave 3362 s instead of 3600. It now compares with standard time near the date.
- `TimeZone.knownTimeZoneIdentifiers` reads the system's zone table.

Display names (`localizedString(for…)`, time zone names) are left out: they would need CLDR name tables, and the target app uses none.

Target app (total `^MISSING`): 0 -> 0.

## Combine: operators, subscriptions that end, per-object objectWillChange

A hand-written behaviour test (`combinebehaviour`, 26 checks against what Apple's Combine does) drove this.

- Map, Drop, ReceiveOn and MergeMany are built on one operator subscription. It is both the upstream's subscriber and the downstream's subscription, and it cancels the upstream when it finishes or is cancelled. The global `_keepAlive` array, which kept every subscription alive for the life of the program, is gone: a cancelled or released `AnyCancellable` now frees its chain.
- New operators: filter, compactMap, removeDuplicates, scan, drop(while:), prefix/first/output(at:/in:), prefix(while:), first(where:), last, collect (all and by count), mapError, replaceError, setFailureType, handleEvents, catch, delay, debounce, flatMap, merge, combineLatest, zip, switchToLatest and share.
- New publishers: Empty, Fail, Deferred, Future, and `Publishers.Sequence` with `Sequence.publisher`.
- `objectWillChange` is kept as an associated object of its object instead of in a table keyed by address. It goes away with the object, and a new object at the same address gets a new publisher. The lock that guards it starts zeroed: a lock from uninitialized memory hung the target app's launch before its network monitor started, and its updater was left with automatic installs off.
- stdlib: the CountableRange, CountableClosedRange and CountablePartialRangeFrom typealiases.

Target app (total `^MISSING`): 0 -> 0.

## FormatStyle differential test

A new test (`fsbehaviour`, 252 cases) runs the number, percent, date, ISO 8601, list, byte-count, duration and currency styles the target app uses, with expected values from swift-foundation.

- Floating-point numbers show up to six fraction digits by default, as ICU does: pi is "3.141593" and 1234.5678 keeps all its digits. Before, they stopped at three.
- Integers format from their own digits. `Int.max` lost its last digits through a Double.
- In de, es, sv, fr and similar languages the percent sign follows a no-break space ("50 %").
- `Date.FormatStyle` date and time styles follow the locale:
  - en_US joins an abbreviated date to its time with " at ".
  - en_GB, de and fr put the day first and use a 24-hour clock. German writes "1. Jan. 1970, 0:00".
  - An hour without its AM/PM marker stays on the 12-hour clock.
  - A weekday alone goes before the time with a space.
- ISO 8601 parsing:
  - The full style needs a time.
  - Fractional seconds are added as Apple adds them, counting from 2001.
- Lists are joined with the locale's word, such as "und" or "et", with no comma before the last item.
- `ByteCountFormatStyle` has its own `Units` option set, as Apple's has.
  - A unit is used from just short of a whole one: 999 bytes is "1 kB" and 1,023 binary bytes is "1 kB".
  - Byte counts are grouped ("1,000 bytes").
- `Duration` styles abbreviate seconds as "sec" and round the last unit half to even.
- `formats` now fixes the locale for its duration case. Linux's current locale wrote "secs".

Target app (total `^MISSING`): 0 -> 0.

## String(format:) differential test; locale formats; a pool per run-loop pass

A new test (`sfbehaviour`, 28 cases from swift-foundation) covers integer, float and string conversions, flags, widths, star and positional arguments, and locale separators.

- New APIs: `String(format:locale:_:)`, `String(format:locale:arguments:)` and `localizedStringWithFormat`, with `-[NSString initWithFormat:locale:…]` and `+localizedStringWithFormat:` under them.
- With a locale, decimal integers and fixed-notation floats are written with the locale's separators and grouped: "1.234,50" in German, "1,234 items" in US English.
- `%p` of null prints "0x0", as on macOS, not glibc's "(nil)".
- `-cStringUsingEncoding:` (and `UTF8String`) returns converted bytes that are autoreleased. Before, they were freed when the method returned.
- The main run loop drains an autorelease pool around its observers and around its main-queue work, as AppKit's loop does. Until now, objects autoreleased there waited for the thread to exit.

Target app (total `^MISSING`): 0 -> 0.

## Rebuild debugging: what changed

`BITTEN_REBUILD_DEBUG` now names what invalidated a host:
- a `@State` or focus value that changed, by its type;
- an `ObservableObject`'s objectWillChange, by the object's type;
- an observed read in a body or in a placement.

`BITTEN_OBSERVATION_DEBUG` also logs `@Published` writes.

With these, a Settings page's second build has a cause: after the first placement, the app stores what it measured in `@State`. On the Shortcuts page that is about 200 `Int` values, a `CGSize` and a `CGFloat`. Each write rebuilds the whole host. NEXT.md records this as the case for reusing unchanged subtrees.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: a new tree settles before it is drawn

The actions a build or placement starts used to run on a later main-queue turn. These are appear and disappear actions, `onChange`, geometry changes and preference changes. They now run as soon as the host has placed its new tree. If they changed the tree's state, the host rebuilds before drawing (at most three times). SwiftUI does the same: it updates until the graph settles before a frame.

On a Settings page the app's appear actions and geometry handlers store what they measured. Before, the first tree was drawn once or twice, then rebuilt and drawn again. Now it is rebuilt first and drawn once. Actions started when no host is laying out still run on the next turn.

Nine Settings page switches took about 5.4 s of CPU on main and 4.1 s with this change. Each is the mean of several runs, and the runs vary by about 15%.

Target app (total `^MISSING`): 0 -> 0.

## Generic metadata: a larger per-thread cache

`swift_getGenericMetadata` keeps the entries each thread used recently, so that a lookup does not take the metadata lock. A SwiftUI build of a Settings page uses a few thousand distinct generic types. With 256 slots most lookups missed, then took the lock and probed the shared table. There are now 4096 slots.

In a profile of page switches, the function's share of tree building fell from 5.1% to 2.6%. What remains is the hit path.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: a deep modifier chain no longer copies its subtree at every level

`ModifiedContent` used to copy its whole value (the content subtree included) several times at each level. It read the value once, and its modifier closure, its body closure and the content closure each captured their own copy. A view under twenty modifiers was copied about eighty times.

Now the value is boxed once, and the closures share the box. A view's body is boxed the same way before it is built. Value-witness copies and destroys were about 19% of tree building on the Shortcuts page and now barely show in the profile. That page's builds went from 600–700 ms to 450–620 ms.

Target app (total `^MISSING`): 0 -> 0.

## URLComponents differential test

A new test (`urlcbehaviour`, 39 cases from swift-foundation, which macOS 15 and later use) covers parsing, building from parts, percent-encoded setters, and resolved URLs.

Parsing:
- Non-ASCII characters are percent-encoded in the encoded parts: "/é" becomes "/%C3%A9".
- A "%" that starts no escape is encoded too: "/%zz" becomes "/%25zz". `URL(string:)` does the same.
- A host is never encoded to make a string valid: "https://exa mple.com" is not a URL.

Setting parts:
- `host` keeps a bracketed IP literal as given.
- A colon anywhere else in `host` is encoded, and the components then make no `string` (a registered name may not hold escapes).
- A path starting "//" with no authority makes no `string`.
- Components with no parts give the empty URL reference.

Left out: a relative URL's own components. Here URL keeps no base URL, and the target app does not use one.

Target app (total `^MISSING`): 0 -> 0.

## tools/settings-bench.py

A benchmark for the Settings speed work. It runs the target app, clicks through every Settings page, and prints the CPU time the process used, over several runs. Before, this measurement was a script kept outside the repository. NEXT.md now quotes its figure: about 4 s for nine page switches, including what the idle terminals use.

Target app (total `^MISSING`): 0 -> 0.

## String search and comparison differential test

A new test (`strbehaviour`, 85 cases from swift-foundation) covers the target app's most-used String APIs: trimming, the contains variants, comparisons and sorting, `range(of:options:range:)`, `replacingOccurrences` and `folding`.

How strings are now compared and searched:
- Comparisons and searches work on folded scalars:
  - canonically decomposed, unless `.literal`;
  - compatibility-decomposed for `.widthInsensitive`;
  - without accents for `.diacriticInsensitive`;
  - fully case-folded for `.caseInsensitive` ("Straße" matches "strasse", "ﬁ" matches "fi").
- Because they compare decomposed text, "Ábc" now sorts just after "abc", where it used to sort after every ASCII letter.
- A diacritic-insensitive search finds accented text, including searches that run backwards and `replacingOccurrences`. A match still starts and ends on whole characters.
- Localized comparisons order text roughly as a collation does: spaces, then punctuation, symbols, digits and letters. So "_x" sorts before "9".
- `localizedCaseInsensitiveCompare` also ignores width, as a collation's secondary level does.
- `folding(.caseInsensitive)` folds fully.

Left out of the test:
- U+200B, which is whitespace only on Linux.
- `contains("")`, because which overload a test picks differs. The target app calls Foundation's.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: sliders are freed

A slider's node kept its drag and tap closures, and those closures held the node strongly. So every slider node lived forever, together with what its closures held. Visits to Settings pages with sliders left two nodes and their focus requests behind each time. The closures now hold the node unowned, as the tap gesture already did. A heap report taken after three more Settings visits shows no growth in nodes or hosts.

Target app (total `^MISSING`): 0 -> 0.

## NEXT.md: SwiftUI state of views that leave

A leak check across Settings walks found that a host's state storage is never pruned. The resulting strings grow by about a hundred per walk. Hosts, nodes and contexts stay level now that the slider leak is fixed. NEXT.md records the semantic side as well (a view that comes back keeps its old state), and where pruning would have to happen to stay safe.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: Text takes any foreground style

`Text.foregroundStyle(_:)` (the modifier that returns Text) only took a `Color`. Any other style was dropped, so `.secondary` and `.tertiary` text drew in the primary colour. The target app styles a lot of text this way: setting descriptions, "— Active" in Themes, the sheet header's subtitle, and the rotating example address in the Add Remote Host sheet. All of it showed as black.

A non-colour style is now kept as a text modifier. It uses the existing class-backed case, so Text's frozen layout is unchanged. It is resolved against the text's environment when drawn.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: context menus

`.contextMenu(menuItems:)` did nothing, and the target app uses it nine times. It now wraps the view in a node that holds the menu's items. A right click on a hosting view finds the innermost such node under the pointer and pops up an NSMenu built from its buttons, dividers and nested menus. Shortcuts show as key equivalents. Each item holds the target that runs its action, so the menu leaves nothing behind once it closes.

A `Menu` inside a menu built from views (a context menu, or the menu bar's commands) is now a submenu. Before, it stood in for its first item's action.

In Settings ▸ Themes, a right click on a built-in theme now offers Duplicate Theme.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: a Menu pops up its items

A click on a SwiftUI `Menu` ran its first item's action instead of showing the menu. The target app has ten Menus, so a click could silently do something. A click now pops the items up below the button as an NSMenu, the way a Picker pops up its options. An item's action runs only when that item is chosen.

Target app (total `^MISSING`): 0 -> 0.

## Tool tips; SwiftUI `.help`

Tool tips never showed. Now:
- AppKit: when the pointer rests for 0.8 s on a view that has a tool tip, the tip appears in a small window just below the pointer. AppKit takes the tip from the innermost view that has one. A SwiftUI host reports the tip of its content under the pointer. Moving onto a different tip, clicking, typing or scrolling puts it away.
- SwiftUI: `.help(_:)` (used ten times by the target app) gives a view its tool tip.
- `BITTEN_EVENT_DEBUG` logs each tip that is about to show.

A new SwiftUI check (`helpmenus`) covers:
- a host's tool tip at a point;
- the context menu a right click gets, with a divider and a nested Menu as a submenu.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: defaultScrollAnchor

`defaultScrollAnchor` did nothing; the target app uses it three times. A scroll view now takes the anchors from its environment, per role, or from the plain call for all three roles:
- the initial offset (`.bottom` starts at the end of the content);
- size changes: a view resting at its anchor stays there as the content grows, so a log scrolled to the bottom follows new lines;
- the alignment of content shorter than the view, along the vertical axis.

A new SwiftUI check (`scrollanchor`) covers a long list and a short one anchored at the bottom.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: short names for places in the tree

State is keyed by a view's place in the tree. That place used to be a path string that grew one step per level ("/0/m/c/3/content/…"). Every node copied its parent's string into a new allocation, and every state lookup hashed and compared the long string. In a profile of Settings page switches, `__StringStorage` creation was the largest source of mallocs while building trees, and `_StringGuts.append` took 7% of it.

Each step from a place (a child index or a name) is now numbered once in a table, and a place is named by its number ("~1k3"). Names stay a few characters at any depth, short enough to need no allocation. They only name state and are never taken apart, so nothing else changes.

Tree building fell from 21.9% to 19.6% of samples. Mallocs under it fell from 9.4% to 5.9%. Screenshots are unchanged.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: a modifier chain lends its parts instead of copying them

After #381, each level of a `ModifiedContent` chain still copied its whole value once, content subtree included. Its parts were read out of a boxed copy. A graph value can now lend its value to a function without copying it. A modifier's content and modifier are reached through the whole value by nested borrows. The value is owned once, in a box, where a view is built from a value or a body. Only views that need their own value (to install state, or to call `body`) copy it, and then only their own part.

Value-witness copies of view values no longer show in the profile of Settings page switches, and tree building fell from 19.6% to 18.9% of samples. Screenshots are unchanged.

Target app (total `^MISSING`): 0 -> 0.

## URL paths and error descriptions

The new `urlpbehaviour` test has 99 cases from swift-foundation. They cover file and web URLs:
- appending, with directory hints, spaces and leading slashes;
- path extensions;
- deleting components;
- standardizing;
- path components;
- equality.

What changed:
- `path(percentEncoded:)` was decoded and lost a directory's trailing slash. It now returns the URL's own encoded path.
- A web URL's path is now replaced through URLComponents. Appending to "https://example.com", which has an empty path, used to put the path before the scheme.
- Adding or removing an extension keeps a directory a directory. "/" with an extension is "/.bak", and a host-only URL is left as it is.
- `standardized` removes "." and ".." components but keeps "//". `standardizedFileURL` also collapses "//". A path that ends in "." or ".." names a directory.
- `URL(filePath:directoryHint: .notDirectory)` drops a trailing slash.

`Error.localizedDescription` is now checked by a hand-written test (`errdesc`), because Linux writes these messages differently from macOS:
- An enum error's code is its case number, counting cases with payloads first, as the compiler numbers them. Before, every case was 1.
- NSError gives macOS's messages for common Cocoa file and coder errors and for URL loading errors. File messages quote the file's name when the error carries its path, as in “The file doesn’t exist.” and “The Internet connection appears to be offline.”. The generic message is used only for other errors.

Target app (total `^MISSING`): 0 -> 0.

## UUID and JSON date differential test

A new test (`uuidbehaviour`, 19 cases from swift-foundation) covers the target app's most-used Foundation values:
- UUID parsing (case, braces, bad lengths and digits);
- UUID printing, ordering and coding;
- the JSON date strategies, round-tripped;
- ISO 8601 inputs with fractions and offsets.

Everything already matched, so no code changes.

Target app (total `^MISSING`): 0 -> 0.

## Observation: placements re-register; registrations in alloc reports

A host's placement of its tree registers what it reads. That includes bodies built while placing, such as geometry readers. Until now each placement added registrations and only a rebuild cancelled them, so a tree laid out again without a rebuild piled them up, as on a window resize. A placement now cancels the previous placement's registrations before making its own.

`BITTEN_ALLOC_STATS` reports now include an Observation line:
- how many properties are watched;
- how many registrations are waiting, and how many of those are cancelled but not yet dropped;
- the most watched properties.

In the target app, waiting registrations grow by about 170 per walk through Settings and the command palette. They sit on the app's own objects (windows, sessions, servers), whose properties don't change during the walk. SwiftUI's own registrations are cancelled on rebuild, so the growth is the app's own withObservationTracking calls waiting for a change, which is how Apple's Observation behaves too.

Target app (total `^MISSING`): 0 -> 0.

## Observation report: SwiftUI's share

The Observation line in `BITTEN_ALLOC_STATS` reports now says how many waiting registrations are SwiftUI's own. Over two walks through Settings and the command palette, waiting registrations grew by about 770. Only about 110 of those are SwiftUI's. The rest come from the target app's own `withObservationTracking` calls (31 call sites).

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: selectable text

`textSelection(.enabled)` did nothing; the target app uses it 52 times. It now wraps its content in a control:
- a drag selects the characters of the text under it, from where the drag began to the nearest gap at the pointer, and the selection is highlighted;
- Copy (on the hosting view) copies the selection when no text field is being edited;
- a click clears the selection.

Buttons and other controls inside still take their clicks first. A new SwiftUI check (`textselect`) drags across a text, copies it, and clicks the selection away.

Target app (total `^MISSING`): 0 -> 0.

## AppKit: a layout pass makes no strings

`_bn_layoutSubtree` runs for every view on every layout pass. It decides whether a view must lay out again by comparing the view's size and subview count with the last ones. The last ones were kept as a string made with `stringWithFormat:`, one per view per pass. In a profile of Settings page switches, that formatting was 13% of placing the SwiftUI tree's AppKit views.

The size and count are now kept in a small object per view and updated in place.

The Shortcuts page's first placement fell from about 250 ms to 195 ms, and the formatting no longer shows in the profile. Screenshots are unchanged.

The first benchmark after the change gave 3.1 s for nine page switches, down from about 4.0 s. Later interleaved runs of the old and new code spread from 3.1 to 6.3 s, because the benchmark also counts the app's own background work. So the benchmark cannot show this change, and the 3.1 s figure doesn't stand.

Target app (total `^MISSING`): 0 -> 0.

## objc_getAssociatedObject: only the atomic policies retain and autorelease

`objc_getAssociatedObject` retained and autoreleased the value whenever the association retains it. Apple's runtime does that only for the atomic policies, `OBJC_ASSOCIATION_RETAIN` and `_COPY`, whose getter bits (0x100, 0x200) say so. The nonatomic ones hand the value out as stored, kept alive by the association.

AppKit here keeps many view properties as nonatomic associations and reads them on every layout and drawing pass. Each read cost a retain, an autorelease-pool entry and a later release. In a profile of Settings page switches, `objc_release`'s self time fell from 0.78% to 0.59% of samples. Tests pass, and a Settings walk with freed memory poisoned (`BITTEN_HEAP_QUARANTINE=3`) runs clean.

Target app (total `^MISSING`): 0 -> 0.

## Associated objects: one record per object

An object's associations used to be separate entries in the hash chain of the object's bucket. A read compared entries one by one, and a view has a dozen or so. Each object now has one record in the chain, holding a small array of key, value and policy. Setting a value replaces or appends an entry, removing one swaps in the last, and `objc_removeAssociatedObjects` unlinks the object's record and releases what it holds. The has-associations mark on the object is still set under the association lock, as before.

In a profile of Settings page switches, `objc_getAssociatedObject`'s self time fell from 1.42% to 1.04% of samples. Tests pass, and a Settings walk with freed memory poisoned runs clean.

Target app (total `^MISSING`): 0 -> 0.

## NSView's subviews are copied on change, not on read

`-[NSView subviews]` returned a copy of the subview array, and it is read for every view on every layout and drawing pass. Each copy retained every subview and released them again. The array is now replaced rather than changed in place once it has been handed out: adding, inserting, replacing, sorting or removing a subview works on a fresh copy, and reading returns the array itself.

In a profile of Settings page switches:
- `-[NSView subviews]` fell from 1.08% to 0.12% of samples, including what it calls;
- `CFArrayCreate` fell from 0.97% to 0.14%;
- the layout pass fell from 7.6% to 6.4%.

The earlier try at this was judged on the noisy page-switch benchmark and reverted; profile shares are the measure here. Tests pass, and a Settings walk with freed memory poisoned runs clean.

Target app (total `^MISSING`): 0 -> 0.

## NSNotificationCenter: observers kept by name

Every post used to do three things over the center's whole observer list:
- prune it, loading each weak observer and sender;
- copy it;
- compare every observation's name.

Observations are now kept in one list per name, plus a list for those that observe any name. A post prunes and reads only the two lists that can match, and merges them by registration number so delivery keeps registration order. Adding prunes only the list it adds to. Removing searches the lists the name selects, or all of them for a nil name.

In a profile of Settings page switches, `postNotification:` fell from 1.58% to 0.31% of samples, including delivery. Tests pass, and a walk with freed memory poisoned runs clean. That walk includes a switch to dark mode and back, which is carried by notifications, and it still propagates.

Target app (total `^MISSING`): 0 -> 0.

## NSHashTable and NSMapTable: hashed, and raw pointers handled

Both tables used to keep their entries in arrays and search them one by one, pruning dead weak entries over the whole table on every lookup. They also treated opaque keys (`NSPointerFunctionsOpaqueMemory`, `OpaquePersonality`, `IntegerPersonality`) as objects: a raw pointer used as a key was retained and sent `-isEqual:`. An attempt to index notification observers by address through an NSMapTable ran into this and got slower, so it was backed out.

Entries now sit in buckets by hash:
- the pointer's own value for identity and opaque keys;
- `-hash` for object keys.

Dead weak entries are dropped from a bucket when it is looked at, and from the whole table when it is counted or enumerated. Raw pointers are never retained, copied or messaged: the methods take their keys unretained, and stored keys are compared as pointers before any `-isEqual:`. Only object kinds are copied in (`NSPointerFunctionsCopyIn`).

A new test, `tests/foundation/tables.m`, covers:
- strong, weak and copied keys and values;
- identity and raw-pointer keys;
- weak entries going with their objects;
- 5,000 entries with removals, enumeration and copying.

Target app (total `^MISSING`): 0 -> 0.

## NSNotificationCenter: observers indexed by address

`removeObserver:` with no name had to search every name's list. Views remove themselves as observers when they go, so it ran often. Each observer's registrations are now also kept under the observer's address, in a CF dictionary with raw-pointer keys, because the observer may already be gone. Removing an observer looks only at its own registrations and takes each from its name's list.

Pruning a dead registration also drops it from that index. Every 256th registration prunes all lists, so registrations under names nothing posts again don't linger.

`removeObserver:name:object:` fell from 0.93% to 0.36% of samples. Tests pass, and a walk with freed memory poisoned runs clean, including a dark-mode switch and Settings closed and reopened.

Target app (total `^MISSING`): 0 -> 0.

## Key-value coding: getters found once per class

`valueForKey:` built the names `isKey` and `getKey` and searched the class for them on every call. Drawing a layer-backed view read the layer's `geometryFlipped` this way, so each frame made strings. Drawing now calls the layer's property directly. `valueForKey:` remembers, per class and key, which getter or object ivar answers the key, with the getter's return type.

A new test, tests/foundation/kvc.m, asks the same key of different classes and of a subclass, and covers getters named `isKey` and `getKey`, ivars, and undefined keys. A walk with freed memory poisoned runs clean, and Settings draws as before.

Target app (total `^MISSING`): 0 -> 0.

## NSString: searching a range without copying it

`componentsSeparatedByString:` copied the rest of the string before each search, so splitting a long string into lines took time proportional to its length squared. Reading a Metal library's manifest split it this way on each load. It now reads the characters once and cuts the parts from them. `rangeOfString:options:range:` searches the range in place instead of searching a copy of it, and honours `NSAnchoredSearch`, which it ignored before. Short strings are searched from a buffer on the stack.

A new test, tests/foundation/search.m, covers ranged, backwards, anchored and case-insensitive searches, and splits with empty parts, separators at the ends, overlapping separators and 20,000 lines.

Target app (total `^MISSING`): 0 -> 0.

## Auto Layout: skip the update-constraints walk when nothing asks for it

Every layout pass called `updateConstraintsForSubtreeIfNeeded` on the whole tree. Each view's flag was an associated object, so each view cost a lookup, even though almost no view is ever flagged. Flagged views are now kept in one set by address, and a pass with none flagged returns at once. A view leaves the set when it is freed, so a later view at the same address does not inherit the flag. Collecting constraints for the solver no longer copies each view's constraint list.

`bn_layout_tree` fell from 1.81% to 1.01% of samples while switching Settings pages. tests/appkit/layout.m now covers `updateConstraints` running once per flag in a nested view, a flag cleared before the pass, and a freed flagged view. A walk with freed memory poisoned runs clean, and the main window draws the same.

Target app (total `^MISSING`): 0 -> 0.

## Auto Layout: constraints found from the views that hold them

Each window's views are laid out as they are drawn, and each pass searched the whole view tree (300 to 1,100 views here) for constraints. Only three views in the target app hold any. Views that hold constraints, and stack views, which make their own, are now kept in a set by address. A pass takes those inside its tree and orders them as the tree walk met them, by their subview index paths, so the solver sees constraints in the same order as before. A view leaves the set when it is freed.

`collect` was 1.01% of samples while switching Settings pages and is now below 0.05%. Tests pass, a walk with freed memory poisoned runs clean, and the main window and Settings pages draw the same.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: state of views that leave the tree is dropped

A host keeps state by place in the tree and never dropped any. So a view that left (an `if` turned false) and came back got its old `@State`, where SwiftUI starts it afresh, and places that never came back kept their state. A host now records which places a kept tree's build and its placement use, and after the placement drops plain state stored under any other place. Placement counts because it builds content too (a GeometryReader's). Sizing builds are never placed and prune nothing. Plain state means `@State`, `@StateObject`, focus, text field, scroll and remembered values. AppKit views, timers, sheets and tasks still go when their view disappears.

A new SwiftUI test, statereturn, fails without this: a view that comes back now starts at 0. Views that stay, including one inside a GeometryReader, keep their values across rebuilds. Settings pages, search and the main window draw the same, and a walk with freed memory poisoned runs clean.

Target app (total `^MISSING`): 0 -> 0.

## Checked: launch JSON and Settings open/close

Launch spends much of its first second in JSON. That is the target app's own work, thousands of small encodes and decodes of an any-JSON value type, each decoded by trying one type after another. A benchmark of that pattern decodes as fast here as swift-foundation does natively on Linux (about 100 µs a payload) and encodes about 1.5 times slower, at most some 60 ms of launch. Opening and closing Settings seven times leaves no SwiftUI hosts, render contexts or nodes behind. Live Observation registrations grow only with the app's own `withObservationTracking` calls, which wait for a change as they do on macOS. (Also fixes a list break in docs/NEXT.md.)

Target app (total `^MISSING`): 0 -> 0.

## JSONEncoder: written from the encoder's tree

The encoder built a tree of nodes, copied each finished subtree into plain values at every level, and then wrote those. Its writer also made small arrays for each literal and number, and a hex table for each string. It now writes from the nodes as they stand. Strings that need no escaping are copied whole, and nothing is allocated per value. A benchmark of the target app's pattern (small payloads with an any-JSON value) encodes in 97 ms instead of 185 ms, faster than swift-foundation natively (about 125 ms). The first window frame comes at about 0.9 s instead of 1.2 s.

A new differential test, tests/swiftlib/jwbehaviour.swift, covers escapes, pretty-printed and sorted output, nested and super encoders, values that encode nothing, and numbers, with expected output from swift-foundation. Two differences it found are fixed. A top-level value that encodes nothing throws, as on macOS, instead of writing `{}`. Empty arrays and objects pretty-print with a blank line inside (`[\n\n  ]`).

Target app (total `^MISSING`): 0 -> 0.

## JSONDecoder: errors as swift-foundation reports them

The target app decodes any-JSON values by trying one type after another, so most attempts fail and build an error. Each failure wrote the type's name into a new description, and each array element's key built its "Index N" name. Descriptions are now made once per type and kind of value found, and index keys name themselves only when asked.

A new differential test, tests/swiftlib/jdbehaviour.swift, compares 33 failing and succeeding decodes with swift-foundation, which macOS 14 and later use for JSON. The differences it found are fixed:
- The kind found takes an article ("found a string", "an array", "a dictionary"; "number", "bool" and "null" do not).
- A Bool reports null as a type mismatch.
- Containers asked of null report "Cannot get keyed (unkeyed) decoding container -- found null value instead".
- A number no value of the type can hold (300 as UInt8, 1.5 as Int, 1e400, 1e39 as Float) is "The given data was not valid JSON." with no path. Before, 1e400 decoded as infinity.
- A Decimal from anything but a number is a type mismatch with no description.

Target app (total `^MISSING`): 0 -> 0.

## JSON parser: surrogates and leading zeros as swift-foundation has them

A new differential test, tests/swiftlib/jpbehaviour.swift, runs 36 documents through JSONDecoder: escapes, surrogate pairs, numbers, whitespace, repeated keys and malformed input. It compares the results with swift-foundation, whose JSON coders macOS 14 and later use. The parser now rejects a `\u` escape that is a lone or unpaired surrogate, where it put in U+FFFD. It also rejects a number with a leading zero (`01`, `-01`) and, as swift-foundation does, `0e1`.

tests/swiftlib/dispbehaviour.swift scheduled three `asyncAfter` blocks 20 ms apart, each from its own "now", and once ran them out of order on a loaded machine. They are now 100 ms apart.

Target app (total `^MISSING`): 0 -> 0.

## JSON strategies, ISO 8601 dates and coding error descriptions

A new differential test, tests/swiftlib/jsbehaviour.swift, runs 43 cases through the JSON coders' strategies: dates, data, key conversion and custom keys, non-conforming floats and URLs. It compares them with swift-foundation and Swift 6.2. Two differences are fixed:
- The `.iso8601` date strategy now takes only what swift-foundation takes: an upper-case `T`, a zone (`Z` or ±hh[:]mm), and `.` before a fraction. It used to also accept a space or `t`, a missing zone, `z` and `,`. Out-of-range fields still carry over (February 30 is March 2).
- `DecodingError` and `EncodingError` describe themselves as Swift 6.2 does on macOS 26. For example: "DecodingError.typeMismatch: expected value of type Int. Path: a[2].b c. Debug description: …", with the underlying error last. Before, they printed as plain enum cases.

Target app (total `^MISSING`): 0 -> 0.

## Property list coders as swift-foundation has them

A new differential test, tests/swiftlib/plbehaviour.swift, runs 30 cases through PropertyListEncoder and PropertyListDecoder: XML output, binary and XML round trips, top-level values and decoding errors. It compares them with swift-foundation, which macOS 14 and later use.
- **XML output** is now written by the encoder itself, as swift-foundation writes it. Data goes on base64 lines inside `<data>`, 68 characters wide at the first level and narrower with depth. Reals take their shortest form (`0.1`, `1e+20`, `3`). Empty containers are `<dict/>` and `<array/>`.
- **Top-level fragments.** A lone number, string, boolean or date at the top level throws ("Top-level Int encoded as number property list fragment."). Data is still let through.
- **Decoding** no longer reads numbers from strings or Bools from integers. Mismatches say what was found ("found an integer", "a real number", "a data value"). A key not found is described as JSONDecoder describes it. A number that does not fit is an error ("Parsed property list number <2.5> does not fit in Int.") instead of being truncated. A too-large Float is an error in a binary document and infinity in an XML one.

One difference is left. For an integer too large for its type in an XML document, swift-foundation names the line ("Invalid <integer> value on line 1"); here the binary wording is used.

Target app (total `^MISSING`): 0 -> 0.

## IndexSet and CharacterSet checked; IndexSet codes as Apple's overlay does

A new differential test, tests/swiftlib/isbehaviour.swift, covers 44 cases against swift-corelibs-foundation. For IndexSet: insertion and removal, ranges, neighbours, set algebra, shifting, filtering and Codable. For CharacterSet: membership in the standard sets for letters, digits, spaces, punctuation, marks, emoji and URL parts; custom and inverted sets; trimming, splitting and percent encoding. All of them matched except IndexSet's Codable form. It was a flat array of location, length pairs. It is now `{"indexes": [{"location": …, "length": …}]}`, as Apple's overlay writes and reads it, so IndexSets saved on a Mac decode here and the other way round. (Entry for #422.)

Target app (total `^MISSING`): 0 -> 0.

## CoreGraphics clips: cleared and scanned only where they can cover

Every clip, and views clip to their bounds as they draw, made a mask the size of the window and cleared all of it. Then it scan-converted the clip path and, at each pixel it wrote, widened the mask's box. While switching Settings pages, clipping took 9.9% of samples, half of it in `memset` and page faults. Now:
- **Clearing.** A clip's mask is cleared only where the path can land: its bounds, padded for antialiasing, inside the current clip's box. Nothing reads a mask outside its box. `cg_blend_pixel` now checks the box too, and the other readers already kept to it.
- **Rectangles,** which are what views clip to, skip the scan converter. Every sample row of a rectangle crosses the same two edges, so a row's coverage depends only on how many of its samples fall inside. It is summed exactly as the scan converter sums it, and rows that come out the same are copied.
- **Box updates.** The scan converter's rows update the mask's box once per row, not once per pixel.
- **Buffer reuse.** Up to four freed mask buffers are kept for reuse, so a clip no longer maps and faults in fresh megabytes.

Clipping fell from 9.9% to 1.0% of samples. The main window and five Settings pages are identical to the pixel before and after. tests/c/cg.c now checks that a rectangle clip matches, to the bit, the same rectangle traced as a general path (scan converted), at fractional edges and inside an outer clip. That check fails if the rectangle path's edge coverage is changed.

Target app (total `^MISSING`): 0 -> 0.

## CoreGraphics: the coverage of repeated fills is kept

Views fill the same shapes and text at the same places frame after frame, and each fill flattened its path and scan-converted it again. Now the coverage the scan converter computes for a device-space path is kept: its rows of per-pixel coverage, keyed by the path itself, the fill rule, antialiasing and the surface size. Filling the same path again composites those rows without flattening or scanning. A pixel's coverage does not depend on the window scanned, because integer offsets subtract exactly. So rows are kept only for a path lying wholly inside the window (clip) it was filled through, and are composited inside each later fill's window. Paths that cross their clip are filled as before. The cache holds up to 24 MB and drops its oldest entries first.

Scan conversion fell from 12.3% to 4.3% of samples while switching Settings pages. Text drawing (`CTLineDraw`) fell from 7.7% to 6.2%; the rest of it is building glyph outlines and compositing. The main window and six Settings views are identical to the pixel. tests/c/cg.c checks that a kept fill, the first time and replayed, draws byte for byte what the same shapes draw when scan-converted (filled with a far subpath clipped away, so not kept), for both fill rules. Skipping one kept row fails it.

Target app (total `^MISSING`): 0 -> 0.

## Software Metal: a pass's unchanged first draw is copied; clears fill by copying

Idle with the main window up took about 10% of a core. Nearly all of it was each terminal pane's cursor-blink frame shaded in software. The renderer clears the pane and draws every cell's background with one full-screen triangle, a shader call per pixel (`cell_bg_fragment`, `raster_triangle`, `store_pixel`), though the cells rarely change. Two changes:
- **Kept first draws.** A pass's first draw after a clear writes a pure function of what it is given: the pipeline (its compiled functions, blending, write mask and input map), the draw, viewport, scissor, blend colour, the target and its clear colour, and the bytes of every buffer its functions read. Draws that read textures or samplers are left out. The target's pixels after such a draw are now kept with those inputs, compared in full rather than hashed, for up to six passes. The same draw later copies them instead of shading every pixel. Glyphs and the cursor are still drawn on top as before.
- **Clears** convert the colour once and copy it across the target, instead of converting it per pixel.

Idle CPU fell from about 10% to 2%. The panes are identical to the pixel except for the cursor cell, which blinks. tests/metal/render.m gains a texture-free shader, tests/metal/shaders/tint_fragment.ll, and checks that a kept draw is reused yet still follows a tint changed in place, another clear colour and another target. It fails if buffer contents are left out of what is compared.

Target app (total `^MISSING`): 0 -> 0.

## Measured: Settings page switches

`tools/settings-bench.py` (three runs, nine page switches each) now gives 2.31, 2.27 and 2.73 s of CPU, about 2.4 s on average. Before the clip, fill-cache and Metal work it gave about 3–4 s. docs/NEXT.md is updated with this, with idle at about 2%, and with what was settled.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: tag(_:) also tags the Optional

Since macOS 14, `.tag(x)` is `tag(x, includeOptional: true)`. It writes the tag for both `V` and `V?`, so a Picker or List with an optional selection matches options tagged with plain values. Ours wrote only `V`. The target app inlines Apple's version, which writes both traits (the picker debug dump shows `TagValueTraitKey<Optional<…>>` beside each tag), so it was not affected; programs that call ours were. tests/swiftlib/swiftui.swift (viewlists) now checks that a picker with an `Int?` selection shows the option tagged `2`. It fails without the change.

(While looking: the Terminal page's font style picker does not open on a click, and resting on it shows its help text, "Regular". It is greyed like the Weight field next to it, so it is likely disabled for this font, as on macOS. Its "…" label is the width question in docs/NEXT.md.)

Target app (total `^MISSING`): 0 -> 0.

## AppKit: setSubviews: in one pass; SwiftUI hosts skip unneeded reordering

SwiftUI hosts put their AppKit views (text fields, anchors, trackers) in SwiftUI's drawing order with `setSubviews:` when a page is first placed. `setSubviews:` asked the new list whether it contained each current subview, so it was quadratic. The Shortcuts page has hundreds of anchor views, so it cost 2% of samples while switching Settings pages. It now checks membership by identity in a set. Hosts also skip the check, which reads (and so copies) the whole subviews array, when no view's subviews have changed since the last check and the tree wants the same order. AppKit counts every change to subviews, and the count is exported as `bn_subviews_generation`.

Ordering fell from 2.5% to 0.4% of samples, and `setSubviews:` from 2.0% to 0.02%. tests/appkit/basics.m now checks that `setSubviews:` reorders, removes and adds views by identity. The main window and Settings pages, including search and the Shortcuts filter, draw as before.

Target app (total `^MISSING`): 0 -> 0.

## Swift runtime: lock-free repeat lookups for witnesses, boxes and metadata state

Four runtime entry points took a mutex on every call just to read tables that only grow:
- `swift_getAssociatedConformanceWitness`: a resolved slot is kept for good.
- `swift_getWitnessTable`: a table is made once per conformance and type.
- `swift_checkMetadataState`: complete metadata stays complete.
- `swift_allocBox`'s box metadata, made once per type. Every boxed existential, such as a `CodingKey` passed as `any CodingKey`, went through it.

Each now keeps a small per-thread cache of recent results in front of the lock, as `swift_getGenericMetadata` already did. Only a miss takes the lock.

At launch, which is mostly JSON coding, mutex locking fell from 2.2% to 0.9% of samples. In the JSON benchmark it no longer shows. Tests pass, a walk with freed memory poisoned runs clean, and the pages draw the same.

Target app (total `^MISSING`): 0 -> 0.

## Key-value observing notifies automatically; an operation queue race fixed

**Automatic notification.** Setters never told observers: only explicit `willChangeValueForKey:`/`didChangeValueForKey:` and `setValue:forKey:` did, so `observe(\.count)` on a Swift `@objc dynamic` property never fired. Now, as in Foundation, the first observer of a key that has a setter turns the object into an instance of a subclass made for its class (`NSKVONotifying_<Class>`). That subclass's setter for the key notifies around the original, and `-class` still answers the original class. Setters taking words, pointers and objects, `float`, `double`, `CGPoint`/`CGSize` and `CGRect` are covered. Classes that notify by hand opt out through `+automaticallyNotifiesObserversForKey:` (NSProgress's unit counts), and `setValue:forKey:` no longer adds a second notification when the setter is one of ours.

**Swift classes.** Swift code reaches the vtable, sizes and destroyer through an object's isa, so `objc_allocateClassPair` now makes a subclass of a Swift class as a copy of its whole Swift metadata, as objc4 does.

**Key paths** (`child.value`) are observed through each step and follow the child when it is replaced.

tests/swiftlib/kvo.swift covers Swift's `observe` with old and new values, `.initial`, `.prior`, two observers, `invalidate()`, the token going away and a nested path.

**Operation queue race.** With the change, launching the target app crashed in 2 of 3 runs with "dispatch: unbalanced group leave" while Sparkle checked for updates. Notification timing had exposed a race in NSOperationQueue: `addOperation:` made the operation visible to other threads' scheduling before entering the queue's dispatch group. An operation started and finished at once by another thread then left the group before it had been entered. The group is now entered first, and five launches in a row run clean. tests/foundation/operations.m adds operations from four threads while others finish, though it does not reproduce the narrow window by itself.

(The prefs file's `SULastCheckTime` is restored after each test run, so the app checks for updates at every launch, and the check now shows its "An update…" banner in the main window.)

Target app (total `^MISSING`): 0 -> 0.

## CoreGraphics: plain colour fills blend in the row loop

Each partly covered pixel of a fill (antialiased edges, text) went through `cg_blend_pixel`, which checked the surface, clip and format again for every pixel. For a plain colour drawn source-over into 8-bit colour, `fill_row` now checks those once per row and blends each pixel itself. It uses the same arithmetic, moved into an inline helper shared with `cg_blend_pixel`, so results are identical to the bit. Fill compositing (`fill_row` and `cg_blend_pixel`) fell from 6.0% to 3.6% of samples while switching Settings pages. Tests pass, and the main window and Settings pages are identical to the pixel; the update banner is masked out of the comparison.

Target app (total `^MISSING`): 0 -> 0.

## Display: opaque pixels pass straight through

Each frame sent to the browser display converts the window's premultiplied pixels to straight-alpha RGBA. The loop read the format's channel positions for every pixel and went through the unpremultiply test for every channel, though nearly all window pixels are opaque. Opaque, fully transparent and already straight pixels are now copied directly, which is what the old arithmetic produced for them, and the channel positions are read once. `to_rgba` fell from 1.6% to 0.5% of samples while switching Settings pages, and browser screenshots are identical.

Target app (total `^MISSING`): 0 -> 0.

## SwiftUI: a pending change is shown in the next frame

The `-Onone` build (`make SWIFT_FLAGS=-Onone BUILD=build-onone check`) failed one check: after a click toggled `@State`, the frame drawn next still showed the old state. A state change records a pending rebuild that ran on a later main-queue turn. Laying out a host applied pending changes only right after a fresh build. The optimised build passed only because the test's identical `rootView` happened to force a rebuild. Now laying out applies a change made since the tree was built, before the frame is drawn, as SwiftUI does. It goes through the usual invalidation so the window repaints the host's area, because layout also runs outside drawing (hit testing, tool tips). A first version that rebuilt without that left the Settings sidebar showing the previous page as selected.

Both builds' tests pass. Settings pages, search and the main window are identical to the pixel to before.

Target app (total `^MISSING`): 0 -> 0.

## Text: lines laid out once, outlines built once

SwiftUI text created a new `CTLine` for every draw, with an attributed string, shaping and layout each time, and its colour among the attributes. Drawing it built every glyph's outline again. Two caches now:
- SwiftUI keeps drawn lines by font and text (up to 4096) with `kCTForegroundColorFromContextAttributeName`, and sets the colour on the context. A run then draws with the same `CGColor` through the same call as before.
- A CoreText run keeps the outline path it last drew, for that range and text matrix.

Text drawing (`_TextNode.draw`) fell from 8.8% to 7.2% of samples while switching Settings pages, and line creation from 0.7% to 0.3%. The rest is compositing. Tests pass, and Settings pages are identical to the pixel.

Target app (total `^MISSING`): 0 -> 0.

## docs: NEXT.md brought up to date

docs/NEXT.md now lists the latest settled work: automatic key-value observing, the NSOperationQueue race, pending SwiftUI changes and the text caches.

Target app (total `^MISSING`): 0 -> 0.

## NSFontManager lists a family's members

`availableMembersOfFontFamily:` always answered a single "Regular" member. It now lists each face of the family from CoreText's matching descriptors: PostScript name, style name, weight (5 regular, 9 bold) and traits. For an Apple family served by a stand-in, as with any font, these are the Apple names, so Menlo gives Regular, Bold, Italic and Bold Italic as on a Mac. tests/appkit/basics.m checks Menlo's four members and an empty family name.

(Looked into while checking the Terminal page's font style picker: its menu, built by the target app through CoreText, shows "Regular" alone. CoreText returns all four faces, so the app most likely leaves out the bold and italic variants itself.)

Target app (total `^MISSING`): 0 -> 0.

## Combine: key-value observing publishers follow changes

`publisher(for:options:)` sent the current value with `.initial` and nothing after, because key-value observing had not been implemented. Now that it has (#431), the publisher observes the key path for as long as it is subscribed. As Combine does, it sends the object's value at each callback: the value now, each new value, and with `.prior` the old value before each change. tests/swiftlib/kvo.swift covers a sink across changes and after cancelling, and with `.prior`. tests/swiftlib/foundation.swift had published a key path to a property that is not `@objc`. That traps on macOS too, because there is no key-path string to observe, so its property is now `@objc dynamic` and the test checks that a change arrives. The target app, which binds the publisher, runs and draws as before.

Target app (total `^MISSING`): 0 -> 0.

## os: OSLog(subsystem:category:) and the message-first os_log

`OSLog(subsystem:category:)` trapped ("not supported; use Logger"). That was on the assumption that compiled programs never reach it, but `os_log(..., log: OSLog(subsystem:category:))` is a common pattern. As in Apple's overlay, it now delegates to `os_log_create`, imported into Swift as the factory initializer `OSLog(__subsystem:category:)` through a small C entry point. The overlay also gains Apple's message-first `os_log(_:dso:log:type:_:)` and `OSLog.isEnabled(type:)`. As in the other `os_log`, the format alone is logged. A new test, tests/swiftlib/oslog.swift, makes handles, logs through them and through `Logger`s, and checks type gating.

Target app (total `^MISSING`): 0 -> 0.

## URL(string:): characters checked per part, as swift-foundation does

`URL(string:)` took whatever our NSURL accepted, which was nearly anything, so its percent-encoding of invalid characters (macOS 14 and later) never ran. `encodingInvalidCharacters: false` refused nothing. A new differential test, tests/swiftlib/uibehaviour.swift, runs 19 strings both ways against swift-foundation. The Swift initializer now checks each part as RFC 3986 allows. A host may hold only its own characters, or an IP literal in brackets (with a zone such as `%25en0`); a space in a host makes the URL nil either way. In the path, query and fragment, other characters are percent-encoded as UTF-8, or make the string invalid when not encoding. That covers brackets, `<` `>`, non-ASCII and a `%` that starts no escape (now `%25`). All the URL tests pass, and the target app connects to its server and draws as before.

Target app (total `^MISSING`): 0 -> 0.

## URL: components, percent-encoded parts and the last component

A new differential test, tests/swiftlib/umbehaviour.swift, covers 21 cases of URL path building and parts against swift-foundation: `appending(path:directoryHint:)`, `appending(component(s):)`, `appending(queryItems:)`, `URL(filePath:directoryHint:relativeTo:)`, and encoded and decoded paths, hosts, users, queries and fragments. Fixed:
- `appending(component:)` escaped a "/" inside the component and then encoded the escape again (`%252F`). It now adds the component to the encoded path once, with its "/" as `%2F`.
- `appending(components:directoryHint:)` (variadic) and `append(components:)` were missing.
- `host`, `user`, `query` and `fragment` with `percentEncoded:` gave the same string either way. Encoded they are now the raw parts; decoded, without escapes.
- `lastPathComponent` splits the encoded path before decoding, so an escaped "/" stays inside the component.

Target app (total `^MISSING`): 0 -> 0.

## Date.ISO8601FormatStyle: parsing by the style, and week dates

A new differential test, tests/swiftlib/isobehaviour.swift, has 49 cases against swift-foundation: the target app's own style (separators, fractional seconds, UTC), time zones, date-only, time-only and week-date styles, round trips, and parsing. Fixed:
- **Parsing** now reads the style's fields in order with its separators exactly. Before, it guessed separators: it took a space for `T`, and dates with no separators at all for the default style. Fractional seconds and the colon in an offset stay optional, as swift-foundation has them.
- **Missing fields.** Fields a style leaves out are 1970-01-01 and midnight, so a time-only style reads back its own output.
- **Week dates** (`year().weekOfYear().day()`) are ISO 8601 week dates: the week-numbering year, the week, and the weekday from Monday as 1. Before, they printed the calendar year and the day of the month, and did not parse.

Target app (total `^MISSING`): 0 -> 0.

## Metal frames reach the layer with fewer copies

Each frame a terminal pane presents was copied into a buffer, copied again into a `CFData`, and converted pixel by pixel into the image's RGBA. The conversion read the format's channel positions for every pixel. Now 8-bit rows without padding become the `CFData` directly. `convert_in` reads the channel positions once and copies rows that are already premultiplied RGBA whole; for those its arithmetic changed nothing. Idle with the main window up fell from about 2.8% to 1.4% of a core, and the panes are identical to the pixel.

Target app (total `^MISSING`): 0 -> 0.

## NSOperationQueue observes asynchronous operations

With key-value observing in place (#431), the queue observes an asynchronous operation's `isFinished` instead of polling it every 10 ms. It still checks every quarter second, for an operation that changes without telling observers. An operation now finishes in its queue only once, however it was seen to finish. tests/foundation/operations.m runs one asynchronous operation that tells observers, done within 0.2 s, and one that does not, found by the check.

Target app (total `^MISSING`): 0 -> 0.

## String: line ranges, replacing ranges, transforms; apostrophes in capitalized

A new differential test, tests/swiftlib/sxbehaviour.swift, has 26 cases against swift-foundation. It covers capitalization (plain and localized), lines and line ranges, replacing a range, transforms, common prefixes, comparison options, standard and localized search, regular-expression replacement, folding and padding.
- **Added:**
  - `lineRange(for:)` and `paragraphRange(for:)` (every Unicode line terminator; paragraphs end only at paragraph separators).
  - `replacingCharacters(in:with:)`.
  - `StringTransform` with Foundation's names.
  - `applyingTransform(_:reverse:)` for stripping combining marks and diacritics, full width to half width in both directions, and Cyrillic to Latin by ICU's scheme ("Привет" to "Privet"). Other transforms give nil, as Foundation does when a transform fails.
- **Fixed:** `capitalized` started a new word after an apostrophe ("O'Neil"). An apostrophe is inside a word ("O'neil"), while a hyphen still starts one ("X-Ray").

Target app (total `^MISSING`): 0 -> 0.

## Checked: byte counts, durations, lists, percentages, currencies

A new differential test, tests/swiftlib/fmbehaviour.swift, has 22 cases against swift-foundation in `en_US`. It covers byte counts (file, memory and binary styles), durations in units and patterns at every width, lists, percentages, currencies and measurement conversions. All of them matched; no code changed. swift-foundation's default locale on Linux is `en_001`, which writes "2 secs" and "2 hrs" where `en_US` writes "2 sec" and "2 hr", so the test names its locale. Measurement and person-name format styles are not in swift-foundation on Linux, so they have no reference here.

Target app (total `^MISSING`): 0 -> 0.

## docs: NEXT.md settled items

docs/NEXT.md now lists the URL, ISO 8601, String, os, NSFontManager and Combine work, and the note about generated tests naming their locale.

Target app (total `^MISSING`): 0 -> 0.

## Main-thread checks cached per thread

Dispatch (`on_main_thread`) and Swift concurrency (`sw_on_main_thread`) asked
the kernel for the process and thread ids on every check, which SwiftUI paths
do often (`__getpid` was 0.74% of a Settings page-switch profile). Each thread
now answers once and keeps the result; a fork handler resets it for the child,
whose only thread is its main thread. The profile no longer shows the calls.
Target app (total `^MISSING`): 0 -> 0.

## Curve flattening without hypot

Choosing how many segments a quadratic or cubic gets summed control-polygon
leg lengths with `hypot`, whose overflow care is slow in glibc (0.67% of a
Settings page-switch profile, mostly glyph outlines). Flattening now uses
`sqrt(dx*dx + dy*dy)`; segment counts and pixels are unchanged (Themes page
identical), and `hypot` is down to 0.15% (stroking).
Target app (total `^MISSING`): 0 -> 0.

## Images from a bundle's own asset catalog

`-[NSBundle imageForResource:]` fell back to `+[NSImage imageNamed:]`, which
looks only in the main bundle, and SwiftUI's `Image(_:bundle:)` ignored its
bundle. The target app keeps its tab, pane-header and coding-agent icons in a
package resource bundle's `Assets.car`, so tab icons drew as bare dark tiles,
pane headers had no icon and Settings > Integrations had no agent logos.
Both now read the given bundle's catalog (the main bundle still goes through
`imageNamed:`), and the AppKit header declares `NSBundleImageExtension`.
- Test: tests/appkit/catalog.m (a hand-made Assets.car in a non-main bundle).
Target app (total `^MISSING`): 0 -> 0.

## Banded asset-catalog bitmaps

Large deepmap2 renditions are split into KCBC bands, and their MLEC header
holds the band count where an unbanded one holds the payload length. The
reader took the count (2) as a length, cut the payload to two bytes and
decoded nothing, so 11 of the target app's 165 tab and agent glyphs
(pi, bat, clang, php, k9s and others) were missing: Settings > Integrations
showed a placeholder for the pi logo. A payload starting with KCBC now runs
to the end of the rendition; all 165 glyphs decode.
- Test: tests/appkit/catalog.m gains a two-band rendition.
Target app (total `^MISSING`): 0 -> 0.

## Symbols: command, eye, lineweight

A symbol-debug walk of the target app found `eye` (main-window toolbar) and
`lineweight` (Settings) drawn as the unknown-name outline, and `command`
(toolbar) drawn as a keyboard. They now have their own glyphs: the looped
square of ⌘, an eye with iris and pupil, and three rules thin to thick.
- Test: tests/appkit/symbols.m checks that eye and lineweight are not the
  stand-in and that command differs from keyboard.
Target app (total `^MISSING`): 0 -> 0.

## Symbols: diagonal arrow pairs, grids, stacks, text size

Rendering every symbol the target app asks for side by side showed four drawn
wrong though "known": `arrow.up.left.and.arrow.down.right` (the pane zoom
button) as a four-way tangle, `rectangle.grid.2x2` as a plain rectangle,
`rectangle.stack` the same as `rectangle.on.rectangle`, and `textformat.size`
as an I-beam. Diagonal pairs are now two arrows, out to the corners when the
name starts "up" (expand) and in otherwise (contract); `rectangle.grid.CxR`
is C x R small boxes; `rectangle.stack` a card with two edges behind it; and
`textformat.size` a small and a large A.
- Test: tests/appkit/symbols.m (expand leaves the middle clear; a grid is
  not a rectangle).
Target app (total `^MISSING`): 0 -> 0.

## Symbols: speaker and struck-through names

The target app's tab menu asks for `speaker.slash` (Mute Tab), which drew the
unknown-name outline. `speaker` is now a box and cone, filled for `.fill`,
with `wave.N` sound arcs, and any known glyph whose name has a `slash` token
(`speaker.slash`, `eye.slash`, `bell.slash`) is struck through top left to
bottom right.
- Test: tests/appkit/symbols.m (speaker.slash is not the stand-in).
Target app (total `^MISSING`): 0 -> 0.

## Symbols: sun, gauge, hand, box, waveform, connected points, computers

Feeding every symbol-like name in the target app's binary through the
renderer with BITTEN_SYMBOL_DEBUG left seven system symbols drawn as the
stand-in: `sun.max`, `gauge.with.dots.needle.33percent`, `hand.raised.fill`,
`shippingbox.fill`, `waveform.path.ecg`,
`point.3.connected.trianglepath.dotted` and `desktopcomputer.and.macbook`.
Each family now has a glyph (sun.min, cube, plain waveform bars, display and
laptopcomputer come with them; the gauge needle follows an `NNpercent` token).
The app's `custom.*` symbols come from its own catalog and already decode.
- Test: tests/appkit/symbols.m (the names draw; shippingbox.fill is not the
  stand-in).
Target app (total `^MISSING`): 0 -> 0.

## Symbols: rectangle, capsule, shield and octagon containers; dashes

Rendering the symbols named in the target app's binary that the renderer
counts as known showed container modifiers dropped: `minus.rectangle` and
`plus.rectangle.on.rectangle` as a bare minus or plus, `plus.capsule`,
`exclamationmark.shield` and `xmark.octagon.fill` without their shapes, and
`square.dashed` solid. `.rectangle` (after a content glyph such as plus,
minus, xmark or arrow; `.on.rectangle` adds one behind), `.capsule`,
`.shield` and `.octagon` are now containers like `.circle` and `.square`
(filled ones knock the glyph out), and `.dashed` outlines are dashed.
- Test: tests/appkit/symbols.m (the containers draw beyond the glyph).
Target app (total `^MISSING`): 0 -> 0.

## Images drawn upright in flipped views keep their context honest

`-drawInRect:fromRect:operation:fraction:respectFlipped:hints:` flipped the
transform to draw upright in a flipped view but left the current
NSGraphicsContext saying "flipped", so system symbols, which draw by the
context's flippedness, came out upside down: the Settings search field's
magnifying glass had its handle at the top right and the Terminal page's
text-size icon read "∀∀". The context now says y runs up while that draw
runs. Drawing handlers likewise now see a context (and transform) in their
image's own orientation, as on macOS. The app's deliberate mirror of the
"Below" toolbar-layout icon (`scaleEffect(y: -1)`) is unchanged.
- Test: tests/appkit/imageflip.m (a symbol and a handler image drawn with
  respectFlipped in a flipped context).
Target app (total `^MISSING`): 0 -> 0.

## Inactive windows show grey title-bar buttons

With Settings open the target app's main window kept red, yellow and green
buttons, though it was neither key nor main (the app already dims its own
content then). The display's window flags gain 512, inactive: set when a
titled window is neither key nor main and sent again whenever key or main
status changes. The page draws such a window's buttons grey, coloured again
under the pointer, as macOS does. `-_bn_styleFlags` computes the flags.
- Test: tests/appkit/basics.m (a window losing key and main is inactive).
Target app (total `^MISSING`): 0 -> 0.

## Dispatch: notify blocks queued before waiters wake

`dispatch_group_leave` (and so Swift's `DispatchWorkItem.wait`, built on a
group) woke waiters before queueing the group's notify blocks; under load a
waiter's next `q.sync {}` could run before the notify block it expected on
`q` (tests/swiftlib/dispbehaviour failed 8 of 30 runs beside a CPU hog).
As in libdispatch, the leave that empties the group now queues the notify
blocks first and only then lets waiters return (a `waking` count keeps
them waiting meanwhile); `dispatch_block_create` blocks do the same.
- Test: tests/c/dispatch.c `test_group_notify_before_wake` (300 rounds;
  failed every run under load before).
Target app (total `^MISSING`): 0 -> 0.

## Asset-catalog bitmaps: decoded in place, at the screen's scale

The target app's tab and agent glyphs are large catalog bitmaps (bash 784 px,
pi 1400 px at @2x) drawn at 16 points, decoded on the main thread as they
first draw. The deepmap2 and stored-BGRA decoders appended each pixel with
its own `-appendBytes:` (about 90 ns a pixel: bash 65 ms, pi 182 ms); they
now grow the buffer once per block and write in place (same bytes, 3-4x
faster). The reader also prefers the rendition at the screen's scale, as
NSImage picks its representation for the display, falling back to the
highest: bash now takes 7 ms, pi 14 ms, and first frames come in 0.73-0.83 s
(were 0.85-1.0 s). Tab and agent icons look the same.
Target app (total `^MISSING`): 0 -> 0.

## Transparency layers composite a row at a time

Ending a transparency layer read and blended every pixel of its box through
`cg_read_pixel` and `cg_blend_pixel` (floats, a bounds and clip check each):
in a profile of opening the target app's command palette, `cg_read_pixel`
alone was 9.9%. For the usual case (source over onto an 8-bit colour target)
`cg_composite_row8` now composites a row directly: bounds and clip box
clamped once, clear pixels skipped on their alpha byte, the same
`blend_normal8` sums per pixel (output unchanged). `cg_read_pixel` is down
to 0.05%.
Target app (total `^MISSING`): 0 -> 0.

## Images on whole pixels skip resampling

`CGContextDrawImage` filled the destination rect with a sampled image paint:
every device pixel mapped back into the image and sampled (bilinear when
smoothing). An image drawn at its own size, unrotated and on whole device
pixels, needs none of that: each pixel centre lands on a texel centre. Such
draws (y-up or flipped CTM) now composite image rows straight onto the
target with `cg_composite_row8` (group alpha, clip and bounds as before).
- Test: tests/c/cgimage.c (aligned draws match the sampled fill to within
  one level, in both CTM orientations, with alpha, a clip and off-bitmap
  placement; a planted row-order bug fails it).
Target app (total `^MISSING`): 0 -> 0.

## Layer contents backing-aligned

The target app's three terminal panes sit at x = 8, 366.333 and 724.667
(thirds of the window), each showing a 351-pixel contents image in a
350.333-point layer. Drawing it scaled and a third of a pixel off resampled
every pane on every frame: the text came out smeared (the left pane's "Nov"
read "\ov") and image sampling was 22% of a profile of opening the command
palette. Core Animation puts contents on the display's pixels; now
unscaled contents within a pixel of their own size are drawn at their own
size on whole device pixels, which also takes the new aligned-image path.
The text is sharp and `draw_image` is down to 2.3%.
- Test: tests/appkit/layers.m (contents a third off and a third short land
  pixel for pixel).
Target app (total `^MISSING`): 0 -> 0.

## Private generic types keep their arguments in their names

Swift emits the anonymous context around a private declaration with that
declaration's own generic signature. Counting it as an enclosing generic
context made a private generic type's parameters look inherited, so its
arguments went unprinted: `Priv<Int>` and `Priv<String>` were both "Priv".
`String(describing:)` of such types was wrong, and generic classes
specialized on them got the same Objective-C class name: the target app
logged 49 "class ... is defined more than once; using the first" (27 for
one cache class, others for the property-list coders' key containers), and
lookups by name could find the wrong specialization. Anonymous contexts are
now skipped when counting inherited parameters; the app logs none.
- Test: tests/swiftlib/describe.swift (private generic names, as the Linux
  toolchain prints them).
Target app (total `^MISSING`): 0 -> 0.

## BGRA images convert a word at a time

At idle the target app's cursor blink re-renders a terminal pane through
Metal and presents it as a new CGImage; converting the drawable's
premultiplied BGRA pixels to the image's RGBA went byte by byte and was
10% of an idle profile. Premultiplied BGRA now swaps the red and blue bytes
of each 32-bit word (a loop the compiler vectorizes): `convert_in` is 3.4%
of idle and idle samples fell 11% (816 -> 727 over 20 s). Pixels unchanged.
Target app (total `^MISSING`): 0 -> 0.

## Sheets take key but not main

`canBecomeMainWindow` was `canBecomeKeyWindow`, so a sheet (the target app's
Add Remote Host sheet over Settings) became main as well as key, and its
parent, neither key nor main, showed grey title-bar buttons (#458). On macOS
a sheet never becomes main: its parent stays main and active. Sheets now
answer NO.
- Test: tests/appkit/basics.m (a sheet is key, its parent main and lit).
Target app (total `^MISSING`): 0 -> 0.

## Observation registrations drop their key sets

Opening and closing the target app's Settings 20 times grew its memory
about 0.6 MB a cycle. Live-object counts showed SwiftUI's own observation
registrations steady (386) but the app's `withObservationTracking`
registrations growing about 100 a cycle (on window, session, font and
settings models: they wait for a change, as they would on macOS). Each kept
the set of keys it read, which is only needed until it is filed under each
key. `_track` now drops the set once filed: the sets are gone from the
live counts and growth over 15 cycles fell from about 9 MB to 1.7 MB.
Target app (total `^MISSING`): 0 -> 0.

## Stroking without hypot

The stroke outliner (segment normals, joins, dash lengths) and the arc
helpers measured vectors with `hypot`, slow in glibc for overflow care that
drawing coordinates never need; in a profile of switching to the target
app's Terminal settings page, `hypot` was 3.5% of its Canvas drawing (#449
did the same for curve flattening). Path code now uses `vlen`
(`sqrt(x*x + y*y)`); the Terminal and Themes pages are pixel-identical.
Target app (total `^MISSING`): 0 -> 0.

## Scanline fill: an active edge list kept in x order

The rasterizer tested every edge of a shape on every subsample row and
sorted each row's crossings with qsort. Edges are now sorted by their top
once; each subsample row visits only the edges it crosses (added as the
scanline reaches them, dropped once passed), kept in the order of their
last crossings so the next row's crossings come nearly sorted and an
insertion sort is about linear. Output is the same (equal-x crossings
bound empty spans): a 2,000-point star filled 5 times went from ~540 ms to
113 ms and 3,000 small rounded rects from ~104 ms to ~80 ms with identical
checksums; the target app's main window and Terminal, Themes and Interface
settings pages are pixel-identical.
Target app (total `^MISSING`): 0 -> 0.

## Docs: the target app's window runs

docs/TARGET-APP.md, the README's target-app table and "What is next", and
the mac-terminal example's comments still said the app's window could not
run or left its terminal panes white, and that the runtime image lacked the
shader compiler. They now describe what runs (live terminal panes, tabs,
splits, palette, menus, every Settings page) and point to docs/NEXT.md for
what remains (mostly speed); the asset-catalog row mentions package
resource bundles and banded bitmaps.
Target app (total `^MISSING`): 0 -> 0.

## Scroll views draw the rows they show

A scroll view clipped its content but drew all of it: every row of the
target app's Shortcuts page (hundreds) was drawn on each frame, though a
dozen show. While a scroll view draws, the part it shows (its frame,
within any enclosing one) is kept, and containers with several children
skip those wholly outside it (with a 50-point margin for shadows and the
like). Culling stops where frames are not in those coordinates: under a
transform (`_TransformNode`), in a nested hosting view, in a
`GraphicsContext` and in `ImageRenderer`. The Shortcuts page, scrolled
top, middle and far, and the Terminal (scrolled), Themes and Interface
pages are pixel-identical; a Shortcuts visit costs about 10-20% less CPU
(~850 -> ~700 ms) and a Themes visit ~245 -> ~200 ms.
- Test: tests/swiftlib/swiftui.swift `scrollcull` (200 rows in a 30-point
  view draw only a few, the visible ones in place).
Target app (total `^MISSING`): 0 -> 0.

## Docs: current speed figures in NEXT.md

docs/NEXT.md's speed section now gives today's numbers (nine Settings page
switches 1.7-2.1 s of CPU, a Shortcuts visit 0.7-0.85 s, Themes about
0.2 s, first frame 0.8-0.95 s) and warns that `BITTEN_REBUILD_DEBUG`'s own
timings run several times too high: measure from /proc CPU time or an
unflagged profile.
Target app (total `^MISSING`): 0 -> 0.

## Dynamic-property installation without per-build reflection

Installing a view's `@State`, `@Environment` and similar wrappers looked up
each such field through reflection on every build (cached only which
field indices to visit): resolving a field's type demangles its mangled
name, about 2% of a profile of visiting the target app's Shortcuts page.
Each struct view type now keeps its installable fields' offsets, names and
types after the first build. Pages are pixel-identical; nine Settings page
switches cost 1.66 s of CPU (1.82 s before, three runs each).
Target app (total `^MISSING`): 0 -> 0.

## SwiftUI place names made once

Every step into a view's structure asked `_PathTable.name` for the short
name of its place ("~1k3"), formatting the id in base 36 each time (about
0.6% of building the target app's Shortcuts page). Names are kept by id
(ids only grow) and formatted once.
Target app (total `^MISSING`): 0 -> 0.

## Inactive title-bar buttons in dark mode

#458's grey inactive buttons were the light-mode grey in every window: in
the target app's dark mode the main window, behind Settings, showed
near-white dots on its dark title bar. Display flag 1024 now marks windows
whose effective appearance is dark, and the page draws their inactive
buttons dark grey, as macOS does.
- Test: tests/appkit/basics.m (a dark window says so).
Target app (total `^MISSING`): 0 -> 0.

## Symbols: block arrows, two-arrow circles, a horizontal bolt

Three symbols named in the target app drew wrong: `arrowshape.*` as line
arrows (now a block arrow, outlined or `.fill`ed, turned to its direction),
`arrow.trianglehead.2.clockwise` as a single circular arrow (the
two-arrow test now comes before the clockwise one), and
`bolt.horizontal.circle` with an upright bolt (now on its side).
- Test: tests/appkit/symbols.m (the two-arrow circle and the block arrow
  differ from the single circle and the line arrow).
Target app (total `^MISSING`): 0 -> 0.

## Symbols: badges

Names with a badge (`person.badge.clock`, `person.badge.key`,
`folder.badge.questionmark`, `macwindow.badge.plus`,
`rectangle.stack.badge.plus`: the target app uses these) drew only their
base, the badge dropped. `bn_draw_symbol` now draws the base, cuts a gap
for the mark at its bottom right (in a transparency layer, so the cut
never shows through the view under the symbol) and draws the mark there.
`key` gets its own glyph (bow, shaft, two teeth).
- Test: tests/appkit/symbols.m (a badged symbol differs from its base;
  key is not the stand-in).
Target app (total `^MISSING`): 0 -> 0.

## Symbols: record, inset rectangles, terminal containers

Three more of the target app's symbols: `record.circle(.fill)` (a dot,
knocked out of a filled circle), `rectangle.inset.filled` (an outline with
a filled rectangle inset in it) and `exclamationmark.terminal` (the mark
in a terminal window, `.terminal` now a container like `.rectangle`).
- Test: tests/appkit/symbols.m (the record dot's knock-out; the terminal
  container drawn).
Target app (total `^MISSING`): 0 -> 0.

## Symbols: stacked 3D squares

`square.stack.3d.up` (named in the target app) drew a plain rounded square.
It is now three layers seen from above: the front one whole, the two
behind showing their tops.
- Test: tests/appkit/symbols.m (it is not a plain square).
Target app (total `^MISSING`): 0 -> 0.

## Symbols: clipboard, branch, text insert and alignment

More symbols named in the target app, previously stand-ins of a sort:
`doc.on.clipboard` (now a clipboard with its clip and lines, not stacked
pages), `arrow.triangle.branch` (a stem with a branch curving off, both
with arrows), `text.insert` (lines and a caret),
`arrow.up.and.down.text.horizontal` (the arrow beside lines) and
`text.alignleft` / `aligncenter` / `alignright` / `justify` (lines of
alternating length, aligned; all were an I-beam).
- Test: tests/appkit/symbols.m (clipboard is not stacked pages; left and
  right alignment differ).
Target app (total `^MISSING`): 0 -> 0.

## Docs: what keeping environment identity would take

The incremental-update plan in docs/NEXT.md needs environments that keep
their identity when nothing in them changed. A measurement of the
environment writes in two Shortcuts-page visits (which types, how many,
which compare) is now recorded there, with what interning would need.
Target app (total `^MISSING`): 0 -> 0.

## Duration format styles, differential-tested

A new differential test (65 cases against swift-foundation, en_US) found
`Duration`'s format styles off in five ways: `.condensedAbbreviated` used
narrow labels ("2d 23h" for "2 days 23 hr"); the last unit shown was not
rounded with carries ("60m" for "1h"; "11d 13h" for "11 days 14 hr" when
`maximumUnitCount` cuts the rest); `.show` zero units left out leading
zeros; and the clock patterns ignored `padHourToLength`/`padMinuteToLength`
and `fractionalSecondsLength` ("1:01" for "01:01.25") and printed long
leading fields without grouping ("1440:00" for "1,440:00"). The units
shown are now chosen first, the total rounded to the smallest of them and
split again; the patterns keep their padding and fraction length.
- Test: tests/swiftlib/relbehaviour.swift (made with the Linux toolchain).
Target app (total `^MISSING`): 0 -> 0.

## DateFormatter and NumberFormatter, differential-tested

A new differential test (55 cases, expected from the Linux toolchain's
Foundation) found:
- `DateFormatter.Style` imported its cases as `.shortStyle` and the like in
  Swift built against bitten's headers (now `swift_name`d: `.short`...).
- Week of year (`w`) gave 53 for a last week of December that runs into
  January (it is the next year's week 1).
- Scientific style padded to six digits from a rescaled value
  ("-4.900000E-3"); it now prints the value's own shortest digits
  ("-4.9E-3", "1.2345678E3").
- Spell-out dropped a fraction's leading zeros ("zero point one two three"
  for 0.000123).
- Plural currency names were singular for 1 shown as "1.00" (CLDR counts the
  shown decimals: "1.00 US dollars").
- French put U+202F, not U+00A0, before "%" and "€".
Left out of the test, as the Linux reference differs from macOS or needs
data bitten lacks: rounding modes, lenient parsing, date styles and
spell-out in other languages, long time-zone names, templates.
- Test: tests/swiftlib/dfbehaviour.swift.
Target app (total `^MISSING`): 0 -> 0.

## NSDateFormatter in other languages

Date and time styles and month and weekday names were English whatever the
locale ("11/15/23, 7:13 AM" for de_DE). `tools/gen-date-locales.py`
generates `frameworks/Foundation/NSDateFormatterLocales.h` from the Linux
toolchain's Foundation (ICU's CLDR data): for 39 locales, month and weekday
names (format and standalone, wide and abbreviated), AM/PM and the format
of every dateStyle/timeStyle pair. NSDateFormatter looks its locale up (by
identifier, then language; English without a row keeps the built-in en_US
data) for styles, names in formatting and parsing (`M`/`E` format names,
`L`/`c` standalone ones), the symbol getters and AM/PM unless set.
"15.11.23, 07:13", "15 nov. 2023", "2023年11月15日 7:13".
- Test: tests/swiftlib/dfbehaviour.swift (styles in seven locales, symbols
  and names in four).
Target app (total `^MISSING`): 0 -> 0.

## English time zone names in date patterns

`z` printed POSIX abbreviations (JST, CET, BST), `zzzz` an offset
("GMT+09:00") and `v`/`vvvv` the zone's identifier, where CLDR's English
gives "GMT+9", "Japan Standard Time", "Japan Time" and "Japan Standard
Time" (and EST, Eastern Standard Time, ET, Eastern Time for New York).
`tools/gen-tz-names.py` generates `NSTimeZoneNames.h` (435 zones) from the
Linux toolchain's Foundation: short and long standard and daylight names
and short and long generic ones (standard and daylight told apart by each
zone's own DST flag). English locales use them for `z`, `zzzz`, `v` and
`vvvv`, so a full time style ends in "Japan Standard Time"; other
languages keep abbreviations and offsets. Zones that crash the Linux
formatter (old aliases) are skipped, and UTC keeps CLDR's own names
("UTC", "Coordinated Universal Time") where Linux prints GMT's.
- Test: tests/swiftlib/dfbehaviour.swift (seven zones, two dates).
Target app (total `^MISSING`): 0 -> 0.

## Date.FormatStyle in other locales

`Date.FormatStyle` had hand-written patterns for en_US, British English,
German and French only: Japanese, Italian, Spanish, Portuguese, Chinese and
Russian dates came out in English order and names (50 of 70 differential
cases off). A native check showed that ICU's pattern for the style's
skeleton (numeric `yMd` plus `jmm`, `yMMMd`, `yMMMMd`, `yMMMMdEEEE`,
`jmmss`) through `DateFormatter` gives exactly what the native style gives,
and that the pattern already carries the locale's date-time join ("um",
"à", "alle ore", "at"). `tools/gen-date-locales.py` now also writes each
locale's pattern for 180 skeletons (year, month in four widths, day,
weekday short or wide, and hour-minute(-second)), and
`+[NSDateFormatter dateFormatFromTemplate:options:locale:]` returns them
for those templates in locales with a row. `Date.FormatStyle` builds the
skeleton from its styles or its fields and formats with it for any
non-English locale and en_GB/AU/CA/IN, keeping the built-in en_US code
otherwise (eras, narrow or padded fields and zones also stay there). A
style's time takes a one-digit hour ("4:07", where the skeleton gives
"04:07"); a field-built `.hour()` keeps the locale's padding, as native.
en_US field formats join a named month to a time with " at ".
- Test: tests/swiftlib/dsbehaviour.swift (15 locales, 2 dates, 450 cases).
Target app (total `^MISSING`): 0 -> 0.

## Calendar matching, week numbers and adding, differential-tested

A new differential test (500 cases in four zones, against the Linux
toolchain) found four Calendar faults. `nextDate(after:matching:)` stepped
minute by minute from the start (up to half a million steps) and kept the
start's seconds, so "next 9 am" came out 9:00:20; it now walks days,
gives units below the smallest one asked for their least value and those
above it free, and follows the matching policy for a day a month lacks
(the 31st of November: the 1st of December under `.nextTime`, the start's
smaller units kept under the preserving policies, none under `.strict`),
for a time the clocks skip and for a repeated time (`.last`), forward and
backward. Week of year now follows `minimumDaysInFirstWeek` and the
year's edges (31 December 2024 is week 1 of 2025 in en_US; 1 January
2021 is week 53 of 2020 in ISO and German), and week of month is 0 for a
first partial week shorter than that minimum. Adding years and months
clamps the day after each (29 February 2024 plus a year, two months and
three days is 1 May 2025, not 2 May).
- Test: tests/swiftlib/calarith.swift.
Target app (total `^MISSING`): 0 -> 0.

## ByteCountFormatStyle as swift-foundation formats

A differential test (326 cases) showed `ByteCountFormatStyle` ignoring
`allowedUnits` ("2 kB" where only bytes were allowed), moving to the next
unit too early (999,500,000 bytes is "999.5 MB", not "1 GB"), formatting
one byte with an actual count as "1 byte" alone, and English text in
every locale. It now follows swift-foundation's algorithm (the code macOS
runs): each unit's largest count allowing for its rounding, the first
allowed unit as Apple counts it (so a single unit is always used, and an
array literal of units, which starts from the empty set, means all), no,
one or two fraction digits from kB, MB and GB, zero spelled out with kB
or bytes in the languages that spell it, and the actual count after it.
`tools/gen-byte-count-locales.py` generates `ByteCountLocales.swift` (39
locales: unit patterns, byte words for sample counts, zero texts and
parentheses, full-width in Japanese and Chinese), and a CLDR integer
plural rule picks the byte word ("1 байт", "2 байта", "5 байт"). `Units`
holds a `UInt`, as Apple's does.
- Test: tests/swiftlib/bcbehaviour.swift.
Target app (total `^MISSING`): 0 -> 0.

## Number symbols per locale, generated; NSMutableString replaceOccurrences

NSNumberFormatter and the Swift number styles each had a hand-written
table of separators for about twenty languages. A differential test of 39
locales (285 cases) found missing and wrong entries: Spanish, Italian,
Portuguese (Portugal), Polish and Hungarian leave "1000" ungrouped
(minimum grouping digits 2); Portugal groups with a no-break space;
Romanian, Greek, Vietnamese and Hungarian had English separators;
Swedish, Norwegian and Finnish write U+2212 for minus; Turkish puts % first
("%12"); Dutch and Swiss French write "€ -1,50"; most locales name foreign
currencies their own way ("US$" in Brazil, "USD" in Poland).
`tools/gen-number-locales.py` now generates both tables
(`NSNumberLocales.h`, `swift/NumberLocales.swift`): separators, minimum
grouping, minus sign, percent pattern, CLDR's positive and negative
currency patterns, and each locale's symbol for 31 currencies. Formatting
adds ICU's currency spacing (a no-break space where a symbol's letter meets
the digits: "USD 1.50", but "USD-1.50" and a bare "USD" prefix). Arabic
keeps its own separators.

`-[NSMutableString replaceOccurrencesOfString:withString:options:range:]`
(Swift's `replaceOccurrences(of:with:options:range:)`) did not exist; it
now replaces forward or backward, case-insensitively, anchored (each match
where the last ended) or by regular expression with a template.
- Test: tests/swiftlib/nlbehaviour.swift; bcbehaviour gains the cases
  that waited on these separators.
Target app (total `^MISSING`): 0 -> 0.

## Lists, compact numbers and exponents in other locales

A differential test (426 cases, 15 locales) found list formats in English
outside nine languages, and those nine missing their own commas (Japanese
"、", Chinese "和"); compact numbers always "K", "M", "B" (Japanese and
Chinese count in 万 and 億/亿, Korean in 천 and 만, Russian "тыс.", German
leaves thousands whole); and scientific notation always "E" (Swedish and
Norwegian write "×10^−4"). `tools/gen-list-compact-locales.py` generates
`swift/ListCompactLocales.swift` (39 locales: the and/or joins in three
widths, between two items and at the start, middle and end of a longer
list; each magnitude's compact name to 10^18, for a shown 1 and for other
numbers, and the power of ten it counts in; the exponent symbol) and
`NSListLocales.h` for NSListFormatter, which had only English. Compact
numbers round as ICU does (two significant digits, whole numbers from
10: 12.5 is "12", 999.6 is "1K") and pick the name by the rounded
magnitude, grouping from 10,000. Lists follow ICU's item rules: an item
written in the other direction from the locale's language is isolated
(U+2068 ... U+2069: Latin in Hebrew, Hebrew in English), Spanish "y" and
"o" become "e" and "u" before an i or o sound ("pan e hijo", "x u 8"),
and Hebrew "ו-" drops its hyphen before a Hebrew word.
- Test: tests/swiftlib/lcbehaviour.swift; tests/foundation/formatters.m
  (NSListFormatter).
Target app (total `^MISSING`): 0 -> 0.

## Date.RelativeFormatStyle

`Date.RelativeFormatStyle` ("2 minutes ago", "in 3 days", "yesterday",
`.formatted(.relative(presentation:))`) did not exist, nor
`FormatStyleCapitalizationContext`. It now follows swift-foundation's
algorithm (the code macOS runs): the calendar difference from now in
years, months, weeks, days, hours, minutes and seconds; hours, minutes and
seconds rounded by the next smaller unit (90 seconds back is "2 minutes
ago"); larger units counted from the start or end of the current one. The
text is CLDR's for 39 locales: `tools/gen-relative-locales.py` generates
`RelativeLocales.swift` (numeric patterns per width, unit, direction and
plural category, and named forms such as "last week", "vorgestern" and
Hebrew's wordy counts), one string per locale split on first use.

Calendar's differences in days, hours, minutes and seconds now count the
seconds between two dates to the microsecond: a Date's Double is off by a
few ten-millionths near today, so a minute back from a moment later could
count as 0 minutes and 59 seconds.
- Test: tests/swiftlib/rfbehaviour.swift (482 cases, ten locales; whole
  units from now, so they read the same at any time).
Target app (total `^MISSING`): 0 -> 0.

## Date.FormatString, Date.VerbatimFormatStyle and Date.ParseStrategy

`Date.VerbatimFormatStyle`, `Date.FormatString` (`"\(year:
.defaultDigits)-\(month: .twoDigits)"`), `Date.ParseStrategy` and
`.fixed(format:timeZone:)` did not exist. They now build a date pattern
from typed symbols, as swift-foundation does, and format and parse it
through DateFormatter. The symbols gained the types and options the
interpolations take (year of week, quarters, standalone months, weekdays
and quarters, weeks, day periods, verbatim hours on a named clock, second
fractions, `.omitted`), and `Symbol.TimeZone` its real options
(`specificName(.short)`, `genericName`, `iso8601`, `localizedGMT`,
`identifier`, locations) in place of an invented `specificName(Int)`.

Without a locale, a verbatim format uses CLDR's root locale, as on
macOS: "M11", "Tue", "CE", "Q4". `tools/gen-date-locales.py` writes a
`root` row and gives every row the names only patterns show: eras ("n.
Chr."), quarters ("4. Quartal"), and narrow and six-letter months and
weekdays. NSDateFormatter also gets `Y` (the year of the week: 31
December 1969 is in 1970's first week), reads English month and weekday
names only in English locales, and when not lenient refuses a date that
does not exist ("2024-02-30").
- Test: tests/swiftlib/vbbehaviour.swift.
Target app (total `^MISSING`): 0 -> 0.

## Parsing with Date.FormatStyle

`Date.FormatStyle` had no `parseStrategy` and could not be used as a
strategy (`try Date("Mar 5, 2024", strategy: style)`). It now reads text
with the locale's pattern for its skeleton, as swift-foundation asks ICU
for one; English skeletons now come from a generated en_US table too
(`en_us_skeletons`, with "'at'" between a named date and its time), which
also backs `dateFormatFromTemplate` in English locales. Lenient parsing
learned three more of ICU's allowances: a year written in two digits under
"y" ("3/5/24" is 2024), a month past 12 rolling into the next year, and
any date separator for another ("3-5-2024" for "M/d/y").
`NSDateFormatter.defaultDate` now fills the fields the text leaves out
(it was stored but unused); Swift's strategies set it to ICU's cleared
fields, 1 January 00:00 of the epoch's year in the zone (1969 in New
York), where NSDateFormatter alone keeps 2000-01-01.
- Test: tests/swiftlib/dpbehaviour.swift (104 cases, ten locales).
Target app (total `^MISSING`): 0 -> 0.

## Date.IntervalFormatStyle

`Date.IntervalFormatStyle` (`(a..<b).formatted(.interval)`, "Feb 17 –
28, 2031", "3:46 – 8:59 PM") did not exist. As in swift-foundation, which
asks ICU's interval formatter, the style's date and time styles or fields
make a skeleton, and the largest field in which the two dates differ
(year, month, day, AM/PM, hour, minute, second) picks how the range is
written: the first date alone, both dates joined, both in a skeleton
widened by the differing fields ("17.02. 15:46 – 28.02. 20:59"), or
ICU's interval pattern, whose first part takes the first date and the rest
the second. ICU has no API for those patterns, so
`tools/gen-interval-locales.py` reads them back from formatted ranges for
26 skeletons in 39 locales: dates whose fields all print differently, the
text split into the skeleton pattern's fields and literals, cut at the
first field that repeats (as ICU cuts it), and checked by formatting the
range again. `Range<Date>.formatted()` and `formatted(date:time:)` come
with it.
- Test: tests/swiftlib/ivbehaviour.swift (80 cases, ten locales, on
  other dates than those the patterns were read from).
Target app (total `^MISSING`): 0 -> 0.

## Decimal formatting, NSDecimalNumber and the NSDecimal functions

`Decimal.FormatStyle` formatted through a Double, so a long Decimal lost
its digits ("12,345,678,901,234,570,000"), showed three fraction digits
where Foundation shows six, and had no `.percent`. It now formats from
the Decimal's own digits (as integers already did), and
`Decimal.FormatStyle.Percent` exists. `NSDecimalNumber` was a double in
disguise: it is now an NSDecimal, with its arithmetic from Swift's
Decimal through the C functions Foundation exports and bitten lacked
(`NSDecimalAdd`, `Subtract`, `Multiply`, `Divide`, `Power`,
`MultiplyByPowerOf10`, `Compare`, `Copy`, `Compact`, `IsNotANumber`);
NSNumberFormatter reads an NSDecimalNumber's digits too, so a Decimal
currency amount keeps them. Like Foundation, Decimal division keeps 38
significant digits, cut off (2/3 is 0.666...66), while parsing keeps
whatever fits 128 bits (39 threes), and `doubleValue` multiplies the
mantissa by the power of ten. A negative number that rounds to zero
keeps its sign in NumberFormatter and the format styles ("-0.00",
"-$0.00"), as ICU writes it.
- Test: tests/swiftlib/dcbehaviour.swift.
Target app (total `^MISSING`): 0 -> 0.

## Date.AnchoredRelativeFormatStyle, allowed fields, language directions

`Date.AnchoredRelativeFormatStyle` did not exist; like swift-foundation's,
`format(d)` describes its anchor as seen from `d` ("in 2 hours" when the
anchor is two hours after `d`), through the relative style. That style
gained `allowedFields` (and `init(allowedFields:...)`), with
`Date.ComponentsFormatStyle.Field` (year to second): the text uses only
the allowed units, rounding to the smallest allowed one at least as large
as the largest that differs ("3,600 sec." with seconds only, "46 days"
with days only), as Foundation does. `Locale.Language.characterDirection`
and `lineLayoutDirection`, `Locale.LanguageDirection` and the older
`Locale.characterDirection(forLanguage:)` and
`lineDirection(forLanguage:)` are new; the direction follows ICU, which
reads it from the locale's CLDR data: right to left for Arabic, Hebrew,
Persian, Urdu, Dhivehi, Yiddish, Syriac and the like, and for the script
variants CLDR has data for (Punjabi in Arabic script), while another
variant keeps its language's (Azerbaijani in Arabic script is left to
right).
- Test: tests/swiftlib/anbehaviour.swift (dates around a fixed anchor, so
  the same at any time).
Target app (total `^MISSING`): 0 -> 0.

## Comparators: String.StandardComparator, String.Comparator, ComparableComparator

`String.StandardComparator` (`.lexical`, `.localized`,
`.localizedStandard`), `String.Comparator` and `ComparableComparator`
did not exist, nor `KeyPathComparator(_:comparator:order:)`, which sorts a
key path's values with another comparator (its order set aside for the key
path's own); all now do. Differential cases cover ASCII strings only:
without options, macOS compares decomposed characters (CFString), so "ä"
sorts before "b", which bitten keeps, where swift-foundation on Linux
puts it after "z". (`#Predicate` needs a compiler plugin, and
`AttributedString(markdown:)` has no reference on Linux; both remain
open.)
- Test: tests/swiftlib/cmpbehaviour.swift.
Target app (total `^MISSING`): 0 -> 0.

## Every unit Foundation has

Measurement had fourteen dimensions, some partly: no acceleration,
concentration, dispersion, electric charge, current, potential difference
or resistance, fuel efficiency or illuminance, and among the rest no
imperial volumes, bushels, cubic yards and miles, ares, femtowatts,
nanohertz, or information sizes past terabytes. The unit classes are now
generated from the Linux toolchain's Foundation: all 199 units of its 22
dimensions with their symbols and coefficients, fuel efficiency through
a reciprocal converter (miles per gallon against litres per 100 km), plus
`UnitFrequency.framesPerSecond` (macOS 13) and
`UnitConcentrationMass.millimolesPerLiter(withGramsPerMole:)`.
- Test: tests/swiftlib/unbehaviour.swift (106 conversions).
Target app (total `^MISSING`): 0 -> 0.

## DispatchQueue as a Combine scheduler; throttle

`DispatchQueue` was not a Combine `Scheduler`, so `.receive(on:
DispatchQueue.main)`, `.delay(for:scheduler: someQueue)` and the like did
not compile; only RunLoop and ImmediateScheduler were. Combine now
declares the conformance, as Apple's does: `DispatchQueue.SchedulerTimeType`
over a DispatchTime, its `Stride` in nanoseconds (`.milliseconds(1500)`
equals `.seconds(1.5)`, and literals are seconds), `SchedulerOptions`
(QoS, flags, group), and a repeating schedule that stops when cancelled.
`throttle(for:scheduler:latest:)` did not exist either: it passes the
first value at once, then at the end of each interval in which more came
the latest (or the first) of them, and a value still held when upstream
finishes goes out before the completion.
- Test: tests/swiftlib/combinetime.swift.
Target app (total `^MISSING`): 0 -> 0.

## The rest of Combine's operators

Combine lacked most of its operators beyond the common ones: every
throwing variant (`tryMap`, `tryFilter`, `tryCompactMap`, `tryDrop`,
`tryPrefix`, `tryFirst`, `tryLast`, `tryRemoveDuplicates`, `tryScan`,
`tryReduce`, `tryMin`/`tryMax`, `tryContains`, `tryAllSatisfy`,
`tryCatch`), the reductions (`reduce`, `count`, `min`, `max`, `contains`,
`allSatisfy`, `last(where:)`), `append`/`prepend`, `replaceEmpty`,
`retry`, `timeout`, `subscribe(on:)`, `measureInterval`, `buffer`,
`multicast`, `makeConnectable`, `subscribe(_:)` to a subject, `print`,
`breakpoint`, `assertNoFailure`, `encode`/`decode` with
`TopLevelEncoder`/`TopLevelDecoder` (Foundation's JSON and property-list
coders conform), `Record`, three- and four-way `combineLatest` and `zip`,
`values` (an async sequence asking for one value at a time), and
`Subscribers.Demand`'s arithmetic with plain counts. They now exist under
Combine's type names. `handleEvents` also passes `receiveRequest` (it was
ignored) and no longer reports a cancel after the completion.
- Test: tests/swiftlib/combinemore.swift (each operator against Combine's
  documented results).
Target app (total `^MISSING`): 0 -> 0.

## Navigation, SecureField, TextEditor and the other missing SwiftUI views

A compile probe of everyday SwiftUI found these missing: NavigationStack,
NavigationView, NavigationLink, `navigationDestination` (for a type,
`isPresented:`, `item:`) and NavigationPath; SecureField; TextEditor;
Link; DisclosureGroup; Gauge; ShareLink; AsyncImage; ViewThatFits;
DatePicker; ColorPicker; TableRow with `Table(of:columns:rows:)`;
`.searchable`; ForEach's `onDelete`/`onMove`; and `.redacted`. They now
exist. A navigation stack keeps its root built but hidden while values
are pushed, so the root's `navigationDestination` registrations stay
current, and shows the top value's destination under a back button (a
destination view looks its builder up when built, after the root).
SecureField and TextEditor are the text field's node in a secure mode
(bullets drawn and measured, nothing copied) and a multi-line mode (lines
split on newlines, Return inserting one, clicks and Up/Down mapped by
line). ViewThatFits is a Layout that places the first child whose ideal
size fits the offer. DatePicker is a field with arrows stepping a day (or
a minute), ColorPicker a swatch, ShareLink a button that copies the item
(there is no share sheet), AsyncImage a URLSession load with its phases.
- Test: tests/swiftlib/swiftuimore.swift (the stack's root and pushed and
  presented destinations, a disclosure group open and shut, ViewThatFits
  by width, a text editor's lines, a secure field's bullets, and the rest
  drawn).
Target app (total `^MISSING`): 0 -> 0.

## Markdown: AttributedString(markdown:) and styled Text

`AttributedString(markdown:)` (from a String, Data or URL, with
`MarkdownParsingOptions`) did not exist, nor `PresentationIntent` and the
image URL attribute. Inline syntax (strong, emphasis, code, strikethrough,
links and autolinks resolved against a base URL, images, escapes,
intraword underscores left alone) becomes InlinePresentationIntent, link
and image URL attributes; `.inlineOnly` collapses whitespace,
`.inlineOnlyPreservingWhitespace` keeps it, and `.full` reads blocks
(paragraphs, ATX headers, ordered and unordered lists, quotes, fenced code,
thematic breaks) into presentation intents with identities, soft and hard
line breaks as intents, and the blocks' text run together, as Foundation
does. There is no Markdown parser on Linux to compare with; the test
follows Foundation's documented results.

SwiftUI's Text drew every text in one style: concatenated texts lost
their parts' styles, a string key's Markdown showed its asterisks,
`.strikethrough()` and `.underline()` did nothing, and
`Text(AttributedString)` drew plain characters. A text node now has styled
runs (font, colour, strikethrough, underline), measured and drawn run by
run; concatenation keeps each part's modifiers, a string key's inline
Markdown is read (as SwiftUI does; not in a key with interpolated values,
so a value such as "__init__.py" stays as it is), and an AttributedString's
intents, links and SwiftUI font and colour attributes are drawn. Text in
one style keeps the plain path.
- Test: tests/swiftlib/markdown.swift; tests/swiftlib/swiftuimore.swift
  (Markdown and concatenation draw as the styled text, strikethrough,
  interpolated values, AttributedString).
Target app (total `^MISSING`): 0 -> 0.

## Predicate and #Predicate

`Predicate`, the `#Predicate` macro and `PredicateExpressions` did not
exist. Foundation now declares the macro (expanded by the toolchain's
FoundationMacros plugin) and implements what its expansions call:
`Predicate<each Input>` with `evaluate`, `PredicateBindings`, variables,
key paths and values, and the expressions with their `build_` functions,
following Foundation's public signatures: comparison, equality,
conjunction, disjunction, negation, arithmetic, unary minus, integer and
floating-point division and remainder, conditionals, nil-coalescing,
optional flatMap (`if let`), forced unwraps, nil literals, ranges and
range containment, sequence containment (element, closure,
subsequence), allSatisfy, filter, starts(with:), min and max, index and
range subscripts, dictionary subscripts, casts and type checks,
string comparisons, nested predicate evaluation, `.true`/`.false`,
`init(all:)`/`init(any:)` and `Sequence.filter(_:)`. Archiving an
expression (Codable) throws; it is not supported yet. The Linux plugin
names the type `FoundationEssentials.Predicate`, so a public enum of that
name aliases it; programs built on macOS name `Foundation.Predicate`.
Two pack forms crash this compiler (a pack tuple in a variadic struct, or
captured by a closure), so `init(all:)` rebinds the joined predicates'
variables by key instead.
- Test: tests/swiftlib/predbehaviour.swift (differential, 31 predicates);
  tests/swiftlib/predall.swift (all/any, which Linux lacks).
Target app (total `^MISSING`): 0 -> 0.

## Async bytes, Observations, locale clock and digits

Async sequences of bytes now read as text: `AsyncUnicodeScalarSequence`,
`AsyncCharacterSequence` and `AsyncLineSequence` (`.unicodeScalars`,
`.characters`, `.lines` on any `AsyncSequence` of `UInt8`), with
`URL.resourceBytes` / `URL.lines`, `FileHandle.bytes` and
`URLSession.bytes(from:)` / `bytes(for:)`. Lines break at "\n", "\r",
"\r\n", U+0085, U+2028 and U+2029; ill-formed UTF-8 becomes U+FFFD as
`String(decoding:)` makes it. The Observation overlay gains
`Observations` (with `untilFinished` and typed throws): the closure's value
first, then a new value after each change to what it read, with changes
made in between coalesced into one value. `Locale` gains `hourCycle` (from CLDR's
preferred clock per region), `firstDayOfWeek`, `numberingSystem` and
`availableNumberingSystems` (a CLDR table: Persian and Egyptian Arabic
digits, the native digits Hindi or Thai offer). It also gains
`TimeZone.localizedName(for:locale:)`, which gives names in English from
the zone-name table; for zones without daylight time, the table now also
holds the daylight-style names ("Japan Daylight Time", "GMT+05:30").
`ProcessInfo` gains `isLowPowerModeEnabled`, `thermalState` and the
activity calls. Resource-key arrays are typed as `URLResourceKey`. The
standard library's debug descriptions printed U+0080 to U+009F as
`\u{…}` escapes; the toolchain prints every non-ASCII scalar as itself,
and bitten now does the same.
- Test: tests/swiftlib/locobs.swift (differential: hour cycles, first
  weekdays, numbering systems, English zone names, Observations);
  tests/swiftlib/asyncbytes.swift (against the stdlib's UTF-8 decoding,
  since Linux has no async byte sequences).
Target app (total `^MISSING`): 0 -> 0.

## Locale keywords, regions and codes

`Locale` now keeps its identifier as given ("en-US",
"de_DE@collation=phonebook;currency=CHF"), as the toolchain does, and reads
the parts from it. Keywords (`@calendar=`, `collation`, `currency`,
`numbers`, `hours`, `fw`, `rg`, `measure`, `sd`, or a BCP 47 `-u-`
extension) set `calendar`, `collation`, `currency`, `numberingSystem`,
`hourCycle`, `firstDayOfWeek`, `region` (and with it currency,
measurement and date formats) and `measurementSystem`. New API:
- `variant` and the `Collation`, `Variant` and `Subdivision` types.
- `Locale.Components` with every field, and `Locale(components:)`.
- `identifier(_:)` / `identifier(_:from:)` for ICU, BCP 47 and CLDR forms.
- `canonicalIdentifier` and `canonicalLanguageIdentifier`.
- Windows locale codes in both directions.
- Region containment: `continent`, `containingRegion`, `subRegions`,
  `subcontinent` and `category`, plus `isoRegions(ofCategory:)`.
- Full ISO language, region and currency lists, alpha-3 language codes
  and the `isISO…` checks.
- The named regions, languages and scripts (`Locale.Region.japan`).
- `TimeZone.abbreviationDictionary` and `timeZoneDataVersion`.

The data comes from the toolchain through tools/gen-locale-data.py
(LocaleData.swift). It also gives the currency of every country, where
the old table had about 40. `Calendar.Identifier` prints its CLDR name
("roc", "ethioaa"), as the toolchain does.
- Test: tests/swiftlib/lkbehaviour.swift (differential, 158 cases);
  tests/swiftlib/foundation.swift now expects identifiers kept as given.
Target app (total `^MISSING`): 0 -> 0.

## Calendar names, weekends and date sequences

`Calendar`'s symbols now come from the date-formatter tables for 40
locales, where before it had a short hand-written list:
- era names (short and long);
- month and weekday names, formatted and standalone, from wide to very
  short;
- quarters, formatted and standalone;
- AM/PM.

`NSDateFormatter` read eras and quarters as fixed English, and built
very-short names from first letters. It now reads them from its locale
table, and gains the four standalone very-short and quarter properties.
The table for Saudi Arabia and Thailand held names from their default
Islamic and Buddhist calendars. bitten computes Gregorian dates, so
tools/gen-date-locales.py now generates every row with the Gregorian
calendar.

Weekends follow CLDR's regions: Friday and Saturday in much of the Middle
East, Sunday only in India and Uganda. New weekend API:
`dateIntervalOfWeekend(containing:)` and `nextWeekend(startingAfter:direction:)`,
with their inout forms. Also new are `dates(byMatching:...)` and
`dates(byAdding:...)` as sequences.

`date(byAdding:wrappingComponents: true)` now wraps: each unit cycles
within the next larger one without carrying. Weeks of the month and year
roll as ICU rolls them.
- Test: tests/swiftlib/calsym.swift (798 cases), tests/swiftlib/calseq.swift
  (140 cases), both differential.
Target app (total `^MISSING`): 0 -> 0.

## Quarter, week and fraction fields; HTTP dates

`Date.FormatStyle` gains:
- `quarter(_:)`;
- `week(_:)` (week of the year, or of the month);
- `secondFraction(_:)` (digits of the second, truncated; or milliseconds
  into the day).

Fields that ICU's pattern generator has no place for go after the
pattern, as it writes them. Examples: "Nov 14, 2023 (quarter: Q4)",
"2023 (week: 47)", "November 2023 ├week of month: 3┤". The day of the year
now follows the same rule. Weeks are counted by the style's calendar.

`Date.HTTPFormatStyle` (`.http`) is new: it formats RFC 9110's
IMF-fixdate. It parses that form, RFC 850 and asctime dates exactly,
with the day name checked against the date.
- Test: tests/swiftlib/dffields.swift (differential, 25 cases);
  tests/swiftlib/httpdate.swift (RFC examples; the Linux toolchain has
  no HTTPFormatStyle).
Target app (total `^MISSING`): 0 -> 0.

## Display names

`Locale.localizedString(for...)` is new:
- names of languages, regions, scripts, variants, calendars, collations
  and currencies;
- whole identifiers, "English (United States, Computer)" or Japanese
  "英語（アメリカ合衆国、和暦）", including keywords.

`NSLocale` gains the same as `localizedStringFor…` and
`displayNameForKey:value:` with the `NSLocale.Key` constants;
`localizedStringForLocaleIdentifier:` had returned its argument.

The names come from tools/gen-display-names.py (DisplayNames.swift) for
the 40 locales the date tables cover. A locale without a table uses its
language's, else English. A second locale of a language keeps only what
differs from the first.

Whole names follow ICU:
- A language and script pair may have its own name ("Chinese,
  Simplified"). Some of those take the region inside their bracket:
  German "Chinesisch (vereinfacht, Taiwan)".
- When a part has no name in the language, the whole name is English.

`exemplarCharacterSet` is still missing; the Linux toolchain has no data
for it.
- Test: tests/swiftlib/dnbehaviour.swift (differential, 203 cases).
Target app (total `^MISSING`): 0 -> 0.

## File manager, bookmarks, NSNumber names, iCloud key-value store

New `FileManager` API:
- `subpaths(atPath:)`;
- hard links (`linkItem`), symbolic links between URLs;
- `trashItem` (into ~/.Trash, under an unused name);
- `isDeletableFile` (the parent directory is checked, as the toolchain
  does);
- `componentsToDisplay(forPath:)`;
- `attributesOfFileSystem(forPath:)`.

Items' attributes now include their file system and file numbers.

URL bookmarks (`bookmarkData`, `init(resolvingBookmarkData:...)`) hold the
file's path and identity. Resolving reports the bookmark stale when
another file now has that path.

Smaller additions:
- `String.lengthOfBytes(using:)` / `maximumLengthOfBytes(using:)` and
  `appendingFormat`;
- the `NSLocalizedString` function;
- `ProcessInfo.isOperatingSystemAtLeast`, and `OperatingSystemVersion` as
  Swift names it;
- `UserDefaults.register(defaults:)`;
- `Bundle.urls(forResourcesWithExtension:subdirectory:)`;
- the day, clock and time zone change notification names.

`NSUbiquitousKeyValueStore` keeps its values on this machine, in the
user's defaults. There is no iCloud here.

`NSNumber`'s values now take Apple's Swift names: `int8Value`…`uint64Value`,
and `intValue`/`uintValue` as `Int`/`UInt`. Before, Swift saw the C names,
and `intValue` was an `Int32`. The narrow values now truncate as the
toolchain's do (300 as `int8Value` is 44). An unsigned value above
`Int64.max` is still kept as a signed 64-bit number: CoreFoundation here
has no 128-bit type.
- Test: tests/swiftlib/fmmisc.swift (differential, 23 cases).
Target app (total `^MISSING`): 0 -> 0.

## DateIntervalFormatter

`DateIntervalFormatter` was missing. It is now a `Formatter` with date and
time styles or a template, and `string(from:to:)` / `string(from:)`.

The toolchain's formatter (ICU) builds styled ranges from the letters of
each style's pattern. So tools/gen-interval-locales.py now also reads, for
every locale and style pair, two things from the toolchain's
`DateIntervalFormatter`:
- the pattern one date is written in;
- how each kind of range is written (once, joined, widened, or ICU's
  interval pattern).

The readback uses two dates at once so padding and the clock show. A
template goes through `Date.IntervalFormatStyle`, which now:
- writes the first date alone when the dates differ only in fields it
  does not show;
- joins two dates with the locale's own separator (thin spaces in
  English, "～" in Japanese).

The tables gain the MMMM, yMMMMEd and MMMMEEEEd skeletons. English
`DateFormatter` now joins a medium date and a time with "at" too, as CLDR
does ("Mar 5, 2026 at 2:07 PM"); tests/foundation/formatters.m expects
that now.
- Test: tests/swiftlib/difmt.swift (differential, 64 cases: four
  locales, styles and templates).
Target app (total `^MISSING`): 0 -> 0.

## Person names

New: `PersonNameComponents`, `PersonNameComponentsFormatter` and
`PersonNameComponents.FormatStyle` (`.name(style:)`). Encoding follows
the toolchain: the six parts, without the phonetic name. The Linux
toolchain's formatter cannot be made, so the styles follow Apple's
documentation:
- short is the nickname or given name;
- medium (and the default) is the given and family names;
- long is every part, prefix to suffix;
- abbreviated is the initials.

Names in Han, kana or Hangul go family name first, without spaces.
`personNameComponents(from:)` reads given, middle and family names, with
the usual prefixes and suffixes. A name in those scripts is read family
name first.
- Test: tests/swiftlib/pncomp.swift (the toolchain's encoding; documented
  styles by hand).
Target app (total `^MISSING`): 0 -> 0.

## Exemplar characters

`Locale.exemplarCharacterSet` is new. It gives the characters a language is
written with: CLDR's standard exemplars with their case mappings, as
CoreFoundation asks ICU for them.

The Swift toolchain on Linux has no such API, but the ICU library it
carries (lib_FoundationICU.so) exports ICU's C API with a `swift_`
prefix. tools/gen-exemplar-sets.py builds a small C program against it
to read the sets. It writes one set per language of the available
locales, plus a locale's own where it differs, such as Serbian in Latin
script. That gives 358 sets as code point ranges (ExemplarSets.swift).
- Test: tests/swiftlib/exemplar.swift (letters each language has and
  lacks).
Target app (total `^MISSING`): 0 -> 0.

## Sampling X11 interaction latency

`tools/x11-bench.py` sends keys or wheel steps to a prepared X11 window and
compares pixel samples in memory, optionally cropped to a client-relative
rectangle. Key results separate observed latency from no-change trials;
scroll results include change, capture and injection intervals plus long
quiet gaps. These are X11 observations, not displayed frame times, confirmed
dropped keys or proof of stalls. See `--help` for setup and limitations.
The benchmark needs Python 3 with `python-xlib` and an X server with XTEST.

- Test: `xvfb-run -a python3 tests/display/x11-bench.py` uses a synthetic
  window to check key and scroll responses, no-change trials and ROI bounds.

## CoreGraphics: blend repeated fill pixels once

When a translucent colour covers a flat background, adjacent pixels often
have the same destination bytes and coverage. Reuse the last result within
that scanline rather than repeating the four source-over calculations. A
new background pixel or coverage value uses the original calculation.
- Test: `tests/c/cg.c` compares a single span with single-column draws over
  two backgrounds, including partially covered edges.

## Metal: don't invalidate a saved draw for unread uniform fields

Typing can change one field of a shared uniform buffer without affecting
a pane's background draw. When the vertex shader reads no memory, a
texture-free fragment shader's read-only uniform can be keyed by the
four-byte words it actually reads. The compiler inspects optimized IR
with the entry signature preserved. Only direct, constant-offset numeric
loads within the first 256 bytes qualify. Offset bindings disable narrowing
for the whole stage: another argument could read back into an aliased buffer.
Unknown uses, dynamic indexing, unsupported shaders, and old manifests retain whole-buffer hashing. The
shader-cache directory version changes so existing installations pick up
the new manifest. The existing draw key still includes the target, clear,
bindings, geometry and pipeline state.
- Tests: `tests/metal/read-masks.py` (fixed loads and conservative fallbacks),
  `tests/metal/render.m` and `tests/metal/staged.sh` (change a uniform's
  unused bytes and replay; change a used field or clear colour and redraw).

## libc++: a C++ standard library of bitten's own

`/usr/lib/libc++.1.dylib` is now a Mach-O library built from
`frameworks/libcxx`, replacing the C string and stream functions in `mrun`.
It adds wide streams, all the locale facets, `codecvt`, file streams that
convert encodings, `system_error`, `<regex>` support and array construction.
OpenSCAD 2021.01 went from 243 missing libc++ imports to 0 and exports an STL
from the command line; Blender 2.93 from 285 to 1; ScummVM 2.9 to 0.

- `strtol`, `strtod` and their family set the host's `errno` but not the
  program's, so nothing saw a number overflow. They now set both.
- Tests: `tests/cxx/lib_strings.cpp`, `lib_streams.cpp`, `lib_locale.cpp`,
  compiled on the library's own headers; `tests/c/posix_ext.c` for `errno`.

## OpenGL on the host's EGL

Apps that draw with OpenGL found no framework at all. `src/frameworks/opengl`
adds the `gl` calls (bound to the host's when the first context is made), CGL
and GLU (matrices, projection, quadrics, mipmaps and a tessellator), and
`AppKitOpenGL.m` adds `NSOpenGLPixelFormat`, `NSOpenGLContext` and
`NSOpenGLView`.

- Each context draws into an off-screen EGL surface the size of its view.
  Flushing makes the frame an image, and the view shows it the next time its
  window draws.
- Without `libEGL.so.1` no pixel format matches, as on a Mac whose graphics
  cannot do what the program asked for.
- SDL 1.2 sends `NSApplication` `setAppleMenu:`, which no header declares.
- Tests: `tests/appkit/opengl.m` (both profiles, a frame's pixels in the
  window's bitmap, resizing, sharing, threads, GLU).

## What SDL, Blender and Qt's OpenGL widgets import

- `CVDisplayLink` calls back 60 times a second from a thread with Darwin
  thread-local storage. Stopping waits for the callback under way, and
  releasing a running link ends it: ScummVM otherwise drew into a freed
  window.
- IOKit: the HID manager and ForceFeedback find no devices; notification
  ports report the services there are and then stay silent.
- CoreGraphics: every display mode (one), capture and cursor calls.
  AudioToolbox: `CAClock` on the host's clock; `AUGraph` fails to
  initialise, so programs pick another synthesiser.
- AppKit: the menu, touch, cursor and pasteboard-image selectors those
  programs send (`AppKitFullScreenApps.m`).
- Tests: `tests/c/sdl_frameworks.c`, `tests/appkit/fullscreen_apps.m`.

## Blender 2.93 opens its window; names under empty export-trie edges

- Blender draws with OpenGL and puts the frame on the screen with Metal,
  through `CVOpenGLTextureCache` and a shader it compiles from source. bitten
  has neither, and Blender stopped at "newLibraryWithSource failed". A
  program that imports that cache now gets no Metal device, which sends it
  down its own path for older Macs: `NSOpenGLView`.
- The export trie of some libraries (fontconfig, gmp and GLEW, linked by an
  older ld64) has empty edges leading to nodes with further names below.
  Only a final empty edge was followed, so OpenSCAD missed
  `FcPatternGetString` and others from its own libraries.
- `NSColor` answers `colorSpaceName` and `colorNameComponent`; the colour
  space names Qt compares with exist.
- Tests: `tests/metal/opengl_present.m`, `tests/loader/export_trie.py`,
  `tests/appkit/fullscreen_apps.m`.

## OpenSCAD opens: what Qt 5.9's cocoa plugin and mac style still missed

- `HITheme.m` has the rest of what `QMacStyle` calls: tabs, menus, window
  frames and their widgets, grow boxes, tick marks, and the parts, thumb and
  hit testing of tracks. Drawing a track and finding its parts share one
  geometry.
- The pasteboard types from before uniform type identifiers were unbound, so
  Qt put garbage pointers in an array and crashed.
- Selectors: `initWithFocusedViewRect:`, `bezierPathByReversingPath`,
  `setDepthLimit:`, `sortedArrayUsingFunction:context:` and others.
- Carbon: secure event input, the event queues (always empty), and Apple
  event handlers, which are accepted and not called.
- Tests: `tests/appkit/hitheme.m`, `tests/appkit/fullscreen_apps.m`.

## 2026-12-28: using OpenSCAD, ScummVM and Blender

- Clicking through the three apps rather than only opening them. OpenSCAD's
  Welcome window hung on the first mouse move (Qt 5's tracking owner forwards
  `cursorUpdate:` to itself), and its modal sessions could be starved of
  events when started from a tracking loop.
- ScummVM's SDL backend names its audio device through `AudioQueueSetProperty`;
  audio queues now have properties and listeners.
- `NSWindowController` finds its nib in the bundle of its owner's class, so
  windows that belong to a framework (Sparkle's update alert) load.
- `NSMutableCharacterSet`'s class methods return sets the caller may change.

## 2026-12-28: `std::filesystem`

- `frameworks/libcxx/filesystem.cpp` has every function programs import for
  `<filesystem>`: path decomposition and iteration, directory iterators and
  entries, copying, permissions, times, and `filesystem_error`. It takes over
  the status call that lived with the futures.
- `timed_mutex`, `recursive_timed_mutex` and the `std::bind` placeholders.
- Foundation's C string methods from before encodings had names.
- Blender 4.2.3 stopped on the first of these. It now runs until it says the
  graphics card is not supported: since 4.0 its only backend on macOS is
  Metal, with shaders compiled from source and compute passes.

## Electron: Obsidian opens a vault and edits a note

- Run loops of threads other than the main one were not real: what
  `CFRunLoopAddSource/Timer/Observer` added to them was ignored and `NSRunLoop`
  ran their work on a separate queue. Chromium's compositor thread waited
  forever and no page was drawn. Each loop now has a queue that only its
  thread drains (`dispatch/queue.c`), and its own sources, timers and
  observers (`CFRunLoop.m`).
- Frames arrive as IOSurfaces sent between processes over Mach ports and set
  as a layer's contents. Surfaces live in Mach memory entries; a surface shown
  by a layer counts as in use (Chromium waits for that before it reuses one);
  a change anywhere in a layer tree repaints its view; `geometryFlipped` and
  layer autoresizing work.
- `kCFAbsoluteTimeIntervalSince1970` was missing on main until #690; without
  it every JavaScript date was invalid and Node did not start in the page.
- A duplicated kqueue is the same kqueue (Rust's mio, in Signal), and a forked
  child has none of its parent's and cannot block on their locks.
- `SCDynamicStoreCopyValue` gives the default route, DNS servers and proxies;
  its run loop source calls back on the loop it was added to.
- CoreFoundation allocators of the program's own, fonts made from data
  (web fonts), `CFCharacterSet`, `CFNotificationCenter`, SecTask entitlements,
  a keychain store, spelling, sharing, scrubber and accessibility elements.
- Limits: sandbox calls succeed and enforce nothing; the keychain store is a
  file only its user can read, not encrypted; ANGLE's Metal shader library is
  not understood, so Chromium draws in software.
- Tests: `tests/foundation/{runloop_threads,electron_system}.m`,
  `tests/appkit/{electron,layer_surfaces}.m`, `tests/c/{kqueue,sysconfig,cf}.c`.

## Discord updates itself, starts and takes input

- Discord 0.0.429's DMG holds a small native updater; it downloads the real
  app (Electron 44) and its native modules. Both now run, and the login page
  takes typing and clicks. Signing in was not tried.
- Certificates are really judged (`security/trust.c`): `SecTrustEvaluate` and
  the calls around it check chains, dates, host names and anchors with the
  host's OpenSSL 3 and its root certificates. Revocation is not looked up;
  without OpenSSL 3 nothing is trusted. `/etc/ssl/cert.pem` is the host's
  bundle when the host has none there.
- `dispatch/xpc.c`: XPC objects, and connections to services that do not
  exist, which answer with an error as macOS does.
- StoreKit without a store, AVCaptureDevice without cameras, speech without
  voices, and screen capture that is declined.
- `AudioDeviceCreateIOProcID`: a device that calls the program for samples.
- Keys in Chromium need `LMGetKbdLast` and `-[NSString getCharacters:]`.
- CoreFoundation: `CFBinaryHeap`, `CFArrayApplyFunction`, `CFDateCompare`.
- Links: `URLForApplicationToOpenURL:` answered nil, so Electron opened none.
  It now names `$BITTEN_OPEN`; without that, web and mail links go to
  `xdg-open` when there is a desktop.
- Tests: `tests/appkit/open_links.m`,
  `tests/c/{trust,xpc,audio_ioproc,cf,carbon}.c`,
  `tests/media/capture_store.m`, `tests/quartzcore/layers.m`.

## 2026-12-28: Java's windows: muCommander (Swing) and JabRef (JavaFX) open

- Swing draws through `CAOpenGLLayer`, now in QuartzCore, and its Mac look
  through the private JavaRuntimeSupport, whose controls are drawn by the
  theme (`frameworks/AppKit/JavaRuntimeSupport.m`).
- The fonts every Mac has (Lucida Grande and others) are always listed, under
  their own names; Java gives up when they are missing.
- JavaFX's WebKit reserves about 100 GB of addresses. Anonymous mappings no
  longer count against the machine's memory until they are written.
- `thread_suspend`, `thread_resume` and `thread_get_state` work, through a
  real-time signal (`src/libsystem/thread_state.c`). WebKit's allocator stops
  the program when it cannot suspend a thread. `thread_set_state` and
  suspending a whole task are still not there.
- `pthread_mach_thread_np` and the stack calls returned 0 for a thread that
  had been created and had not run yet.
- CoreText has typesetters and paragraph styles; Foundation has
  `NSPointerArray`; there are print operations, which find no printer.
- OpenGL needs the host's libEGL. Without it Java2D stops with "unable to
  initialize any rendering pipeline".
- Tests: `tests/quartzcore/java_runtime.m`, `tests/c/thread_suspend.c`.

## 2026-12-28: hidden title bars show the whole page

- Electron hides a title bar by answering its own `contentRectForFrameRect:`,
  the whole frame. The content was laid out that tall, but the display still
  kept 28 points for an opaque bar, which covered the top of the page:
  Obsidian's row of tabs could not be reached. The window is now asked, and
  such a window is shown like one with a full-size content view.
- Test: `tests/appkit/hidden_title_bar.m`.

## 2026-12-28: what stopped the last apps of the queue (PR: queue-stops)

- KeePassXC: PCSC (`SCard*`) answers that there are no readers.
- Mumble: ImageIO destinations write PNG, `CGDataConsumer`, and
  `LSCopyApplicationURLsForBundleIdentifier`.
- CMake (Qt 5): combo box cells have the `_buttonCell` Qt reaches for by name
  and draw their own button.
- Transmission: Quartz is an umbrella that exports QuickLookUI;
  `_os_log_create` and `_os_log_internal` exist under their own names, so
  Sparkle 1 no longer calls a null function.
- Joplin (Electron 29): a window's init sends itself no frame methods that a
  subclass may override, since that subclass is not set up yet; the sandbox
  call answers AMFI as an unsandboxed program sees it; the remote
  accessibility flag can be read back.
- Views are told when they join and leave a superview and before they draw;
  `lockFocus` draws outside `drawRect:`. `AppKitDocumented.m` holds the
  documented methods of core classes that were missing. Run loops send
  ordered messages in order and cancel them singly.
- Known: Joplin's GPU process stops on a null string and Chromium goes on in
  software. ImageIO writes no other format than PNG.

## 2026-12-28: dmgx unpacks faster (PR: queue-stops)

- LZFSE: each round of literals or of a match is decoded from one 64-bit
  word instead of a call per field, and chunks stay cached up to 64 MB
  instead of eight of them, so files that take turns between chunks do not
  decode them again. MacVim's image (LZFSE) went from 40 s to 8 s, VLC's
  (bzip2) from 13 s to 5 s, with the same files.

## 2026-12-28: menus copy; the queue takes in more apps (PR: menu-copy)

- `NSMenu` can be copied, with items and submenus of its own. MacVim copies
  its default main menu for each Vim it starts, and crashed after showing
  its window.
- The queue gains Blender 2.93, Obsidian, Signal, Discord and PrusaSlicer.
- The harness follows the displays of programs an app starts (Discord's
  updater hands over to the application), and an entry can say that an app
  "refuses": Blender 4.2 opens a window that only says it cannot run without
  Metal, and used to count as working.

## 2026-12-28: Metal source is compiled while the program runs (PR: metal-source)

- `newLibraryWithSource:` works. `tools/metal/source.py` turns the Metal
  Shading Language into C++ (attributes, address spaces, function constants,
  threadgroup variables, swizzles), and clang compiles that with a standard
  library of our own (`tools/metal/metal_stdlib.h`) into a shared object,
  cached by source, macros and compiler. Errors carry the program's own line
  numbers.
- A new renderer in C (`src/frameworks/metal`) draws with those shaders:
  vertex layouts, instances, strips, points and lines, depth, stencil,
  culling, blending, up to eight targets, layers, scissors, occlusion counts,
  derivatives and discards. Compute has threadgroups, barriers (coroutines),
  atomics and indirect dispatches. Textures have every type, mipmaps, views,
  buffers behind them, and blits.
- Libraries that arrive as AIR (a `.metallib`) keep the older path
  (`metal.c`, `AirDraw.m`). `MetalDevice.m` is cut up by what its classes do.
- `min`, `max` and `clamp` give the operand that is a number when the other
  is a NaN: Blender's colour conversion depends on it.
- Tests: `tests/metal/compute` and `tests/metal/draw`.
- Known: a pixel holds one sample, so multisampled drawing is right but its
  edges are not smoothed. No tessellation, ray tracing, mesh shaders or
  compressed textures.

## 2026-12-28: Blender 4.2 runs (PR: metal-on)

- The Metal device says what the renderer can do: argument buffers and
  read-write textures (tier 2), filtering 32-bit floats, barycentric
  coordinates, asking for the level of detail, and four samples. Blender
  4.2.3 opens on that, draws the default scene and moves the cube. The first
  start compiles about 200 shaders and takes over a minute; later ones take
  seconds.
- Fragment shaders can read what the targets hold (`[[color(n)]]` inputs).
- The compiler takes conversions between packed vectors, fields named like
  swizzles, members that refer to threadgroup arrays, chained assignments to
  swizzles, and names such as `ray_data`. Blender's EEVEE shaders need all of
  them.

## 2026-12-28: the middle mouse button (PR: metal-on)

- The display's middle button arrives as `otherMouseDown:`, `otherMouseDragged:`
  and `otherMouseUp:` with button number 2, and in `pressedMouseButtons`. It
  was reported as the left button, so Blender could not turn its view.
- Test: `tests/appkit/program_events`.

## 2026-12-28: EEVEE renders (PR: metal-eevee)

- The Metal device's name ends in "(AMD)". Blender picks its workarounds by
  the maker in the name; for a name it did not know it cleared the surface
  data between drawing and lighting it, and rendered objects black. F12 now
  gives a lit scene. (For Intel's it warns of limited support.)

## 2026-12-28: progress per library (PR: readme-progress)

- The README's chart counted one app's imports and had said 100% since 8
  December. `tools/library-coverage.py` now counts, per macOS library, what
  every Mach-O file in the compatibility queue's images imports and how much
  of it bitten can bind: 7,546 of 8,901 (84.7%). `--verify` compares that with
  `mrun --check`: nothing counted as done fails to bind.
- qBittorrent's image could not be downloaded (HTTP 403), so it is not in the
  numbers.
- The roadmap says what bitten is for (any program, not chosen ones) and how
  Metal gets to the GPU: a translation layer to Vulkan. Not started.

## 2026-12-28: Metal on the graphics card (PR: metal-default)

- Metal draws through the host's Vulkan driver where there is a graphics card
  that can do what it needs, with shaders translated to SPIR-V from Metal
  source and from compiled libraries. The processor renderer draws elsewhere.
  `BITTEN_METAL` chooses ([DECISIONS.md](DECISIONS.md)).
- Tried on Mesa's driver for the processor alone, with Khronos's validation
  layer. `tests/metal/card.sh` checks and times a real card.
- Known: for a device whose name has no maker Blender knows, such as
  "llvmpipe", its renders are black, as in "EEVEE renders" above.

## 2026-12-29: X11 windows keep the program's order (PR: x11-window-order)

- An X window is made with its window's first frame, which may come after that
  of a window ordered in front of it, and was put on top whatever its place.
  Mumble's first dialog opened behind its main window. A new window now goes
  below those the program ordered in front of it.
- The display is told the key window, and the X focus goes there: a window
  that shows late does not take it, and one made key gets it when another of
  the program's windows has it. Other programs keep theirs.
- When the key window closes, the window last ordered front becomes key, not
  the one created last.
- Known: focusing a window by its title bar or the window manager's keys does
  not make it key. `orderedWindows` still goes by creation, not by order.
- Test: `tests/display/window_order.py` (`make check-window-order`, in `make
  check`), with Xvfb and openbox.

## 2026-12-29: a layer class that relays its display requests (PR: layer-display-requests)

- qBittorrent ended with a segmentation fault once its first dialog was
  accepted. Since #822 `-[CALayer setNeedsDisplayInRect:]` called
  `setNeedsDisplay` through the class. Qt's container layer sends
  `setNeedsDisplay` on to `setNeedsDisplayInRect:` and that to its superclass,
  so the two never returned. Each now does its work without calling the other,
  in CALayer and in CAOpenGLLayer.
- Tests: `tests/quartzcore/display_requests`, and one more part of
  `remote_layers`: a request for a part of a layer still reaches its host.

## 2026-12-29: Base64 as NSData had it before 10.9 (PR: nsdata-base64-encoding)

- ScummVM ended with an uncaught exception once its first dialog was accepted:
  its copy of Sparkle calls `-[NSData initWithBase64Encoding:]`, which was
  missing. So do those of OpenSCAD and VLC. It decodes as
  `initWithBase64EncodedString:options:` does with unknown characters ignored,
  as Apple documents it. `base64Encoding`, its counterpart, is there too.
- `initWithBase64EncodedString:options:` returned data for text that was cut
  off or had no padding, and took line breaks without being asked to ignore
  them. It returns nil for both now, as `Data(base64Encoded:)` already did.
  Property lists and `data:` URLs still read data without its padding.
- Test: `tests/foundation/base64`.
- Known: `base64EncodedStringWithOptions:` ignores the line length options.

## 2026-12-29: what an updater asks of the legacy WebView (PR: webview-mime-types)

- VLC ended on its second start once its question about update checks was
  accepted: `+[WebView MIMETypesShownAsHTML]` was missing, which its copy of
  Sparkle calls as it opens the update window. That window then sets
  `preferencesIdentifier`, `standardFontFamily`, `defaultFontSize` and
  `javaEnabled`, and asks a frame for its `parentFrame`. They were missing too.
- The MIME types are WebKit's own list for macOS, can be replaced, and are
  what `canShowMIMETypeAsHTML:` goes by. Loading does not look at them yet.
- `WebPreferences` with the same identifier are the same object, and the
  standard ones have none. The legacy WebView draws in their font, Times at 16
  unless set; it was Helvetica at 13.
- Test: more of `tests/media/webkit`.
- Known: release notes at an `https:` address stay behind their spinner, since
  web views load only HTML strings and files. The media types macOS adds to
  the list are left out. Preferences are not kept in the user defaults.

## 2026-12-29: URL requests can be archived (PR: request-coding)

- HandBrake ended when it checked for updates by itself: its copy of Sparkle
  hands an NSMutableURLRequest to a downloader service, and requests did not
  conform to NSCoding. NSURLRequest and NSMutableURLRequest now conform to
  NSSecureCoding. All they hold is kept, NSURLProtocol's properties too, in
  keyed archives and NSArchiver's, and over NSXPCConnection.
- The update window then wanted more of the legacy WebView: WebPreferences'
  `autosaves`, `loadsImagesAutomatically`, `allowsAnimatedImages`,
  `allowsAnimatedImageLooping`, `userStyleSheetEnabled` and
  `userStyleSheetLocation`, which are kept and change nothing, and
  `-[WebFrame loadData:MIMEType:textEncodingName:baseURL:]`. Both kinds of web
  view now read data in the encoding they are told, not UTF-8 alone.
- Tests: `tests/foundation/request_archive` and more of `tests/media/webkit`.
- Known: macOS does not document the names it archives a request's values
  under, so a request archived on a Mac comes back with its defaults, and the
  other way round. NSURLResponse and the other URL loading classes still
  cannot be archived. A property that cannot be archived raises.

## 2026-12-29: AAC is decoded (PR: aac-decoding)

- `AudioConverterNew` takes AAC-LC and makes linear PCM of it, in any format,
  rate and order of channels it already wrote. The input callback's packet
  descriptions, `kAudioConverterDecompressionMagicCookie`, and the input and
  output channel layouts work. A damaged packet is `kAudioCodecBadDataError`.
  `AudioFormatGetProperty` answers format info and the format list for AAC
  cookies, and tells HE-AAC by them.
- AVFoundation reads AAC-LC in `.m4a`, `.mp4` and `.mov` files without video,
  and in ADTS streams: assets and tracks, `AVAssetReader` decoded or packet by
  packet, and AVPlayer. An edit, or iTunes' `iTunSMPB` tag, takes the
  encoder's silence off. `AVSampleBufferAudioRenderer` plays compressed sample
  buffers, and conversion leaves out what the trim attachments say to.
- Compared with ffmpeg's decoder on generated tones, clicks and noise, at 11
  rates, from two encoders: the same to a float's rounding (135 dB), but for
  substituted noise, which is made up and has the same energy. An unmodified
  ffmpeg 7.1 for macOS decodes stereo and 5.1 through `aac_at` to the same
  16-bit samples as Linux's own.
- Tests: `tests/c/aac_decoder`, `tests/media/avfoundation_aac`, and more of
  `check-heard`. `tests/c/audio_converter` asks for MP3 where it asked for AAC
  to be refused.
- Known: no MP3, Apple Lossless, AC-3, Opus or HE-AAC; no fragmented files or
  more than one edit; of several sound tracks the first. More than two
  channels played, or read as two, are left and right alone, not mixed, as
  with WAVE. There is still no AudioFile, ExtAudioFile, AVAudioFile or
  AVAudioPlayer; NSSound and system sounds are silent.

## 2026-12-29: AudioFile and ExtAudioFile (PR: audio-files)

- AudioFile reads WAVE files, AAC-LC in MPEG-4 and QuickTime files, and ADTS
  streams, from a URL or through the program's own functions: packets with
  their descriptions, bytes, and the properties of the format, cookie, channel
  layout, packet table, sizes, duration and places in the file. What it is told
  the type is does not matter; the file says. `AudioFileGetGlobalInfo` names
  the types there are.
- ExtAudioFile reads any of them from any frame, in the file's own format as it
  is, or in another: sample type, order in memory, channels by a layout's
  names, and rate. Positions are the file's frames without the encoder's
  silence. A damaged packet is an error after the sound before it, until the
  next seek.
- AVFoundation's own readers of these files are gone; it goes through the same
  ones. The packets a converter's caller seeks past are left out before the
  rate changes (`ca_converter_skip`), so a seek lands on the frame asked for.
- Sound at any place in a file is the same to the bit as when it is read from
  the start. Whole files, with one to six channels, match ffmpeg's decoder to
  136 dB. 100,000 damaged files read under sanitizers without a fault.
- Test: `tests/media/audio_file`; `tests/media/aac_files.h` has what makes the
  files, which was in `avfoundation_aac`.
- Known: files are not written (`AudioFileCreateWithURL`, `ExtAudioFileWrite`
  and the like are missing). No AIFF, CAF, MP3 or RF64; the information
  dictionary has the duration alone; of several sound tracks the first. When
  the last packets are fewer than asked for they come without an error, and
  the end of the file is the error of the read after them. Apple's
  documentation can be read either way, and this was not compared with a Mac.

## 2026-12-29: AVAudioFile and AVAudioPlayer (PR: av-audio-player)

- `AVAudioFile` reads the files ExtAudioFile does into buffers of its
  processing format, from any frame. At the end a read is NO without an error.
- `AVAudioPlayer` plays them from a URL or from memory: play, pause, stop,
  another place, loops without a gap, volume with fades, balance, speed,
  meters, a start at a time of the device's clock, and the delegate's calls,
  which come once the device has played the last frame. Its output runs at the
  file's rate, so what is heard at the usual speed is the file's own samples.
  More than two channels are mixed into two by their names, the middle and the
  sides 3 dB down.
- `AVAudioFormat` describes any stream: compressed ones were refused, and 24-bit
  integers taken for 32-bit ones. It has channel layouts and settings.
  `AVAudioFramePosition` is an integer in our headers, as on a Mac.
- Tests: `tests/media/audio_player`, and `check-heard`, where a sound server of
  our own hears loops, a pause, a seek, balance, volume, half speed and six
  channels to the sample. Through a real PulseAudio every frame of a WAVE file
  arrives at a pipe sink. A null sink's monitor misses the start, of `pacat`'s
  sound too, so it is not the place to record from.
- Known: another speed changes the pitch. `AVAudioFile` does not write.
  `currentTime` is what was handed to the device, up to 90 ms before it is
  heard. AVPlayer and AVAssetReader still leave out the channels after two.

## 2026-12-29: AVAudioEngine is heard (PR: audio-engine)

- The engine called its source nodes by a timer and dropped what they gave. Now
  the output unit pulls a graph of nodes (see DECISIONS.md): `AVAudioPlayerNode`,
  `AVAudioSourceNode`, mixers with volume, balance and a level for each way into them, one
  node to several, and what goes to the output node is heard. Rates and
  channels are converted where a connection asks for it.
- Player nodes play buffers of any PCM and files or segments of them, in order
  or at times by samples or the host's clock, with loops, interruptions and
  completion handlers of all three kinds; `playAtTime:`, pause and stop, and
  the times of node and player into each other. `AVAudioTime` is new.
- Nodes may be attached, connected and cut off while it plays. Once a call that
  does so, or `pause` or `stop`, has returned, no block is running for what is gone.
  Pausing the engine loses no frame.
- Taps give buffers of the size and the format asked for, on a thread of their own.
- Rendering by hand (`renderOffline:toBuffer:error:` and `manualRenderingBlock`)
  goes through the same code, and takes its input from a block.
- AudioConverter has a filter for rates, which `kAudioConverterSampleRateConverterQuality`
  from high on, or a complexity that is not linear, turns on: a tone of 10 kHz from
  44.1 to 48 kHz is within -116 dB, which was -12 dB. The engine uses it. Without
  those properties the converter is as it was.
- Tests: `tests/media/audio_engine`, sample by sample by hand, and from several
  threads by the clock; `check-heard` listens to it as to the other players.
- Known: no effects. `AVAudioUnitReverb`, `EQ`, `TimePitch`, samplers and the like are not
  there, and a program that uses one ends with a message that names the class;
  `AVAudioUnit` finds no component. No microphone: the input node has a format without
  channels, and an engine that is to play or tap it does not start and says why. No
  voice processing, `AVAudioSinkNode`, `AVAudioEnvironmentNode`, `AVAudioConverter`,
  MIDI or sequencer. By hand, a tap on an input node that is
  connected to nothing hears nothing. The device never changes, so
  `AVAudioEngineConfigurationChangeNotification` is not sent. Not compared with a
  Mac: how loud one channel is in two, how stereo becomes mono, and what a player does
  when its engine is stopped (it is paused) are our choice.

## 2026-12-29: AVAudioConverter (PR: av-audio-converter)

- `AVAudioConverter` and `AVAudioCompressedBuffer` are new, over the AudioConverter that
  everything else uses: PCM into any other PCM (kind, order, rate, channels), PCM into
  AAC-LC, and AAC-LC and MP3 into PCM. For other formats there is no converter (nil).
- The input block may give any amount, have nothing for now, or be at the end. What is
  not used up of a buffer is kept for the next call, in a copy, since the program may
  fill its buffer again. The end stays the end until `reset`. A damaged packet is an
  error, with what came before it in the buffer, and the next call goes on after it.
- AudioConverter itself learned what that needed, so C programs have it too: how it
  starts (`kAudioConverterPrimeMethod`: with what comes before, as before, or without
  waiting) and what a change of rate needs around a frame (`kAudioConverterPrimeInfo`),
  mixing into fewer channels, noise for fewer bits, the order of the channels from the
  layouts of both sides for PCM too, the map that is in force, and an encoder's sampling
  rates and layout. An encoder tells the bit rate it uses instead of the one it was asked for.
- `copy` of a PCM buffer is another buffer; it was the same one.
- Tests: `tests/media/audio_converter`: all sixteen-bit values through all kinds, rates
  in random pieces, priming, statuses, channels, AAC and MP3.
- Known: one filter for all qualities and algorithms, so minimum phase is linear phase.
  `primeInfo` can be read and not set, and `bitRateStrategy` is only remembered. After
  the end a part of a buffer comes with `HaveData` and nothing with `EndOfStream`, as
  the header says. An input buffer without frames counts as nothing for now, and one
  given together with `EndOfStream` is not looked at: our choice. Not compared with a Mac.

## 2026-12-29: AVAudioEngine records (PR: engine-microphone)

- `inputNode` gives what the default microphone hears, over the output unit's input side,
  which `AVCaptureSession` uses too: to taps, to other nodes, or both. Its
  format is the device's rate in stereo. The microphone is only open while the engine
  runs and the node is connected or has a tap. An engine that only records opens no output.
- Without a microphone the format has no rate and no channels, and `start` fails when the
  node is used. If the source goes away, there is silence from then on.
- `recordPermission`, `authorizationStatusForMediaType:` and their requests tell what the
  sound server says: denied after it refused, and a request asks it. They always said yes.
- An output unit that records can be stopped while the source gives nothing; it hung.
  The time it tells its input callback is that of the first frame, not of the last.
- A node's volume and pan may be set by one thread while another connects it.
- Tests: `tests/media/engine_input` and `check-heard`: a tap and the way to the speaker frame by
  frame, a source that stops, one that goes away, a server that refuses, no source.
- Known: when the speaker's clock is slower than the microphone's, 0.26 s are lost each
  time that 0.3 s have piled up; when it is faster, there is a short silence. A tap loses
  nothing. The default microphone when the node is made is the one that stays.
  No voice processing and no `AVAudioSinkNode`. Before a program recorded or asked, the
  permission is "granted", never "undetermined". A server that refuses is seen as silence by an engine
  that did not ask. `AudioQueueNewInput` still finds no device. Not compared with a Mac.

## 2026-12-29: Java draws characters its font lacks (PR: java-fallback-font)

- `JRSFontCreateFallbackFontForCharacters` takes a font, characters and their
  count, and gives the font that has them; Java then asks that font for the
  glyphs. Ours had a fourth parameter for the glyphs, so it took the count for
  their address and wrote to address 1. Java calls it for every character that
  is not in its font: the check mark in a Swing pop-up list ended muCommander.
  The three arguments were read from the calls in the runtimes of Java 25,
  JabRef's and DBeaver's; the calls to the other `JRSFont` functions agree with
  ours.
- When no font has the character the answer is the font itself, whose glyph is
  the missing one. What macOS gives then is not known; Java treats both alike.
- Test: `tests/quartzcore/java_runtime`.

## 2026-12-29: AudioQueue plays what AudioFile reads (PR: audio-queue-formats)

- A queue plays AAC-LC, and PCM of 8 and 24 bits, big-endian or in 64-bit
  floats, through an AudioConverter. All of it went to the sound server as 16 or
  32-bit samples before, and was noise. Other formats are refused with `fmt?`.
  16-bit integers, 32-bit integers and floats still go out as they are.
- Packets come with descriptions, of the buffer or beside it, and can lose
  frames at either end (`AudioQueueEnqueueBufferWithParameters`), which leaves
  out an encoder's silence. A damaged packet is silent and reported
  (`ConverterError`); the rest plays on.
- Stopping not at once plays what is queued and then says that the queue does
  not run; it was dropped before. Stopping at once and `AudioQueueReset` give
  the buffers back. Pause takes hold within a buffer. After `AudioQueueDispose`
  no callback is called, so it waits when it is to play the rest.
- Also new: `AudioQueuePrime`, `AudioQueueGetCurrentTime`, `MagicCookie`.
- Tests: `tests/media/audio_queue`, and `check-heard` with files of 8, 16 and
  24 bits, and AAC. Through a real PulseAudio into a pipe sink, every frame of a
  24-bit file arrives.
- Known: a start time and the parameters of a buffer are taken and have no
  effect. Callbacks come on the queue's own thread, not in the run loop asked
  for. AAC of more than two channels plays left and right alone. No recording.

## 2026-12-29: System sounds are heard (PR: system-sounds)

- `AudioServicesCreateSystemSoundID` decodes a file ExtAudioFile reads, of up to
  30 seconds as on a Mac, and playing it goes through an output unit at the
  file's rate, any number of times at once. Before, no sound was made, and it
  was over at once.
- What was added with `AudioServicesAddSystemSoundCompletion` is called once the
  device has played the last frame, unless it was removed by then. Also new: the
  calls that take a block, which is called on a queue of its own whether
  anything was played or not, and the two properties, which change nothing.
  Disposing of a sound stops it, and its functions are not called after that.
- The user's alert (`kSystemSoundID_UserPreferredAlert`) is a quarter of a second
  of our own making: there are no sound files of Apple's here.
- `ca_stereo_gains` mixes any channels into two; AVAudioPlayer's own mix is gone.
- Tests: `tests/media/system_sound`, and `check-heard` for WAVE, AAC, six channels
  and the alert. Through a real PulseAudio into a pipe sink, every frame of 16
  and 24-bit files arrives.
- Known: a sound ends with the program, even if it is to outlive it
  (`kAudioServicesPropertyCompletePlaybackIfAppDies`). No AIFF or CAF.

## 2026-12-29: NSSound plays (PR: nssound)

- `NSSound` plays what AVAudioPlayer does, from a file, a URL, data or a
  pasteboard: pause, resume, loops, volume, another place, duration. Playing
  said YES before and was over at once, without a sound. AVFAudio is loaded with
  the first sound, not with AppKit.
- The delegate hears of the end when the last frame was played, and with NO when
  the sound is stopped, as Apple's header has it. A sound that is let go of
  stops; one with a name is kept.
- `soundNamed:` looks where a Mac does: names that were given, the main bundle,
  then the `Library/Sounds` folders. It is nil when there is nothing, where any
  name gave a sound before. The 14 names that come with macOS are always there:
  without a file they are the alert of our own, which `NSBeep` plays too.
- AIFF, CAF, MP3 and others that a Mac plays still make an `NSSound`, whose
  `play` is NO. What is no sound at all makes none.
- An `AVAudioPlayer` no longer says that it plays when it has come to its end
  and the main thread is busy waiting for that.
- Tests: `tests/appkit/sound`, and NSSound in `check-heard`.
- Known: what a Mac does when `play` is sent to a paused sound was not compared;
  here it goes on. No `channelMapping`. `readObjectsForClasses:` of a pasteboard
  knows only strings, URLs and items, so sounds come from `initWithPasteboard:`.

## 2026-12-29: Events may be posted from any thread (PR: event-queue-lock)

- `postEvent:atStart:` put its event into the queue without a lock, while the
  main thread took others out. An insertion and a removal at once left the queue
  counting an event it did not hold, and the main thread then used whatever was
  in its place. The queue, and the count of loops that wait for events, are now
  used under a lock, which is not held while an event is handled.
- Java's toolkit posts from its own thread to run things on the main one.
  muCommander crashed at start about once in 80 to 160 starts, with four
  starting at a time. With the insertion slowed down it crashed 23 times in 24,
  and with the lock not once in 24.
- Test: `tests/appkit/event_posting`, which crashes without the lock.

## 2026-12-29: Windows update after events only (PR: update-windows-after-events)

- `updateWindows`, which also validates toolbars, runs when the application
  has handled events, in the run loop and in modal sessions, and when
  `setWindowsNeedUpdate:` asks. It ran each time a modal session looked for
  events, found or not. A program whose validation asks for a redraw then drew
  and validated without end: Transmission's first dialog took 107 to 112% of a
  processor while idle, and now 1%.
- Windows still post `NSWindowDidUpdateNotification` after each frame they draw.
- Test: `tests/appkit/window_updates`.

## 2026-12-29: AIFF and CAF files are read (PR: aiff-caf)

- `sound_file.c` finds linear PCM in AIFF, AIFF-C and CAF files, so AudioFile,
  ExtAudioFile, AVAudioFile, AVAudioPlayer, AVFoundation, NSSound and system
  sounds all read them.
- AIFF: signed integers of 8 to 32 bits. AIFF-C: the same (`NONE`, `twos`),
  low byte first (`sowt`), `raw ` of 8 bits, `in24`, `in32`, `42ni`, `23ni`,
  and floats (`fl32`, `fl64`, in either case). CAF: signed integers of 8 to 32
  bits and floats of 32 and 64, in either order. Samples of a size between
  bytes, or of 24 bits in four bytes, are at the top of their bytes, and the
  format says so (`kAudioFormatFlagIsAlignedHigh`).
- Chunks come in any order. A file that was cut off, or whose size was never
  written, has the frames that are there. Channel layouts are read from both; one
  that describes each channel becomes the tag or the bitmap that says the same.
- Checked against ffmpeg's files and decoder.
- `AVAssetReader` gives samples of 12 or 20 bits as 16 or 24 when it is not told
  a depth.
- Test: `tests/media/pcm_files`.
- Known: compressed sound in these files is refused with `fmt?`, AAC-LC in CAF
  too, and so are integers of fewer than 8 bits. A CAF packet table that leaves
  out frames of PCM is not looked at, and markers, loops and texts are not read.
  Rates are kept as fractions, but sound servers take whole ones. Files are not
  written.

## 2026-12-29: What plays AIFF and CAF files is listened to (PR: aiff-caf-heard)

- `check-heard` plays 16 and 24-bit AIFF, AIFF-C and CAF files of either byte
  order through AVAudioPlayer, an AudioQueue, NSSound and system sounds, and
  each frame arrives. Its checks of NSSound and system sounds were written
  before but never run; they are now, for WAVE, AAC, six channels, the alert,
  loops, volume, another place and a pause.
- `NSSound.soundUnfilteredTypes`, `AVURLAsset.audiovisualTypes` and its MIME
  types name AIFF, AIFF-C and CAF. Uniform types know their extensions, and
  Swift has `UTType.aiff`. CoreServices' table, which is generated, had missed
  `com.apple.internet-location` too.

## 2026-12-29: AudioFile writes WAVE files (PR: sound-write)

- `AudioFileCreateWithURL`, `AudioFileInitializeWithCallbacks`,
  `AudioFileWritePackets`, `AudioFileWriteBytes` and `AudioFileOptimize` make
  WAVE files of linear PCM: 8, 16, 24 and 32-bit integers and 32 and 64-bit
  floats, for any number of channels. A file opened for writing goes on where it
  ended. `sound_write.c` makes the start of a file; what AudioFile then knows of
  it is read back from there by `sound_file.c`.
- The samples start at 4096, after a `FLLR` chunk as a Mac writes it, unless
  `kAudioFileFlags_DontPageAlignAudioData` says otherwise. More than two
  channels, or a layout, make the format extensible; an order of channels that
  WAVE cannot say is refused.
- Sizes are said after each write, so a program that dies leaves a file that can
  be read. `kAudioFilePropertyDeferSizeUpdates` puts it off to the end.
- A file that is there is erased only when the program says so, and only once
  its type and format are known to be good. Samples before another chunk can be
  changed, but there can be no more of them. At 4 GB, which is as much as the
  sizes can say, writes fail and what is there stays good.
- Tests: `tests/media/sound_written`; `check-sound-files` has Python's `wave`
  module decode the files, and ffmpeg where there is one.
- Known: not compared with a Mac: whether size updates are put off unless the
  program says so there, and which error a file that exists gives (`prm?` here).
  The info dictionary and other chunks are not written.

## 2026-12-29: ExtAudioFile and AVAudioFile write (PR: ext-write)

- `ExtAudioFileCreateWithURL`, `ExtAudioFileWrite`, `ExtAudioFileWriteAsync` and
  `ExtAudioFileWrapAudioFileID` for writing: samples in the program's format,
  channels and rate become the file's. A channel layout of the program's finds
  its channels in the file's by name. What is given in pieces comes out as if it
  were given at once.
- `AVAudioFile` has `initForWriting:settings:`, with a common format too, and
  `writeFromBuffer:`. The type goes by the extension or `AVAudioFileTypeKey`.
  Settings of a format whose channels are apart, as an engine's are, make a file
  that has them together. A file that is there is written over, but not for
  settings that make none.
- `AudioConverter` waits when its input fails: before, it took that for the end
  and made up the frame between the last sample and one that was still to come.
  Samples pass through 64-bit floats and not 32, so integers of 32 bits and
  floats of 64 come out as they went in, when files are read too.
- Known: `ExtAudioFileWriteAsync` writes at once, on the program's thread. Rates
  still change by a straight line between samples. AAC cannot be written to
  files.

## 2026-12-29: Views that host a layer aren't asked to draw (PR: hosted-layers)

- A view given a layer before `wantsLayer` is set hosts it, as in AppKit: the
  layer is the program's, and `drawRect:` is not called for it. It used to be
  called each time anything in the layer's tree changed. Java's views take the
  call for the window being uncovered and draw their OpenGL layer again, which
  changed the tree again: muCommander and JabRef used two cores and more at rest.
- `layerContentsRedrawPolicy` has AppKit's defaults: never for a hosted layer or
  none, during view resizes for one AppKit made. A view that hosts a layer and
  has another policy goes on drawing. So does a view given its layer after
  `wantsLayer`, which is layer-backed.
- A visible view shows its layer when it starts to host it.
- Test: `tests/appkit/hosted_layers`.
- Known: views that draw are still asked for every frame that touches them, not
  only when they need display, so one that changes a layer of its own from
  `drawRect:` without hosting it can still loop. The policy `never` does not stop
  a layer-backed view from drawing.

## 2026-12-29: The app runner goes past the opening dialog (PR: harness-steps)

- `tools/dmg-compat` counted a program as working once a window had content and
  stayed up. qBittorrent and ScummVM did that and crashed on the first click. A
  queue entry now has its next steps in `then`: a click or typing for a window
  known by its title (and size), and the window that should open or close for it.
  They are test data; the runner knows no program. A `gui` entry without steps
  says why (`starts_only`: Signal waits for a phone).
- A crash is also one that the output tells of ("uncaught exception", "reason:",
  bitten's own report) while the process lives on, as VLC's does. What comes after
  the runner has begun to stop the program does not count.
- Input goes in over the browser display's own protocol. Keys belong to the
  program's key window whatever window they are sent for, so they are held back
  while any other window could have the keyboard: Return would install an update
  that is on offer. No step installs one or signs in.
- On the build before #828 qBittorrent ends in "SIGSEGV after step 1", 3 of 3; on
  the one after it, its main window opens, 3 of 3.
- The version in the summary is that of the `mrun` that ran, not of the runner.
- qBittorrent comes from the project's GitHub release: SourceForge answers 403.
- All 30 entries pass, but muCommander not on every start: now and then two of its
  threads collide (a Java ConcurrentModificationException) and it stays at its
  splash window, which counted as working before.
- Known: a step with neither `opens` nor `closes` is content with any change in its
  window. A program that catches its own crash without a word is not noticed.

## 2026-12-29: Saved passwords are encrypted, and the older calls keep them (PR: keychain-seal)

- The login keychain was `~/Library/Keychains/bitten.plist`, in the clear. With a
  Secret Service on the session bus it is now `bitten.keychain`, sealed with
  AES-256-GCM (our own CommonCrypto) under a key that the service keeps. Without one
  it stays as it was and says so (see DECISIONS.md, and README for users).
- Passwords added with `SecKeychainAddGenericPassword` and
  `SecKeychainAddInternetPassword` were gone when the program ended. They are now
  items of the same store: either family finds, changes and deletes the other's. An
  item's object is the same one from every call, and reads what is stored now.
- Passwords for a keychain that the program made went into the login one. They stay
  in their own, which still lasts as long as the program.
- The move: the sealed file is written, read back and compared before the old one
  goes; what an interrupted move or an older bitten leaves beside it is merged, the
  later change of the same item staying. Files are written whole, synced and renamed
  under the lock that older versions use too. Without the lock nothing is done.
- Errors: -25308 when the keyring is locked and may not ask
  (`kSecUseAuthenticationUIFail`, `SecKeychainSetUserInteractionAllowed`, new), not
  found for `kSecUseAuthenticationUISkip`, -128 when the user refuses, -25291 without
  the service, -25293 without the key, -26275 for a damaged file, which was taken for
  an empty one and overwritten. An update that would make two items the same is
  -25299; "not synchronized" and nothing said are the same item.
- GNOME Keyring 46 can crash when a program's first request is `OpenSession` with
  "plain", so the search comes first; and another program's new key is found a moment
  before it can be read, so that is tried again.
- Tests: `tests/foundation/keychain_items`; `check-keychain-store` runs it again and
  again under a real GNOME Keyring on a bus of its own: the move, an interrupted one,
  programs that add at once and are killed, locked, refused and accepted in the
  keyring's window, stopped, key deleted, file damaged. `tests/run.sh` has a home of
  its own and no display now. KWallet 5 was tried by hand.
- Known: the keyring is asked at every request, and its window holds up the thread
  that asks. No access lists: any program of the user's can read every item.
  `SecKeychainAddCallback` still tells of nothing.

## 2026-12-29: Opaque pixels are copied and filled in runs (PR: opaque-runs)

- An image's opaque pixels, drawn with whole coverage and alpha 1, are copied
  in runs; partly clear ones are blended in whole numbers. Opaque fills write runs
  of the colour. The frames for viewers and the X11 copy treat opaque runs alike,
  and cutting a see-through window out skips over them.
- Not a byte differs from before: colours brighter than their alpha still stop at
  255, and the unused byte of a bitmap without alpha is left as it is. Pixels with
  part of a clip, of a shape or of a group's alpha are blended as before.
- CMake, a letter typed: 21.0 to 7.8 ms of processor, 14.9 to 8.3 ms until it
  shows. Wireshark, a resize: 51.4 to 33.8 ms of processor, 51.9 to 44.7 ms until
  it is done, the first change as late as before (Xvfb, five runs each).
- Tests: `tests/c/cgopaque` against sums in fractions, and
  `tests/display/x11_pixels.py` (`make check-x11-pixels`, in `make check`) reads
  opaque, cut out and blended windows back from the X server. Both pass before the
  change too.
- Known: scaled images still spend most of their time on sampling, large fills on
  coverage. Wayland's copy is as it was.

## 2026-12-29: A view told to display draws itself, and rectangles fill faster (PR: view-display)

- `-[NSView display]` draws the view, what is behind it and what is in front of it,
  at once. It drew the whole window, so an animated button drew a long text beside
  it with each step. A window's `display` and that of a view without a superview
  still draw everything, and what else was waiting to be drawn is drawn along.
- A path that is one upright rectangle is filled without scanning its outline, and
  is not kept in the cache of fills. Clips within clips are multiplied only where
  the outer one is partial. Not a byte differs.
- DBeaver, idle with its first dialogs up (Xvfb): from about 60% of a core to 7%.
  While it lets snow fall, from 20 December to 1 January, from 105-110% to 78-102%,
  and the snow moves at the 60 frames a second it asks for, not 25.
- Drawing is not held to the display's refresh, though macOS does that (Technical
  Note TN2133, "Coalesced Updates"). DBeaver was not drawing too often: its two
  windows had 25 and 13 frames a second, each at too high a price.
- Tests: `tests/appkit/view_display`; `tests/c/cgrects` compares rectangles with the
  same outline scanned, and clips in clips with their product. It passes before the
  change too.
- Known: a view that does not clip is still asked to draw for a frame that is
  beside it, and `drawRect:` gets the view's bounds, not the part to be drawn.

## 2026-12-29: A pop-up button opens its menu (PR: popup-open)

- A click on an `NSPopUpButton` sent its action at once and showed no menu, so
  nothing could be chosen. The menu now opens on the press (and with
  `performClick:`), over the button, or below one that pulls down. A choice selects
  the item, is written to what the button is bound to, and sends the item's own
  action or else the button's. `NSPopUpButtonWillPopUpNotification` goes out first.
- The first item of a pull-down button is its label: it stays, and is not in the menu.
- A pop-up cell in a table gives the row its value when an item is chosen. It gave
  the old one as the menu opened.
- Test: `tests/appkit/popup_menu`. Seen in Transmission, whose sound pop-ups were
  blank and stayed shut.
- Known: the menu may be narrower than its button, and an item cannot be chosen by
  dragging to it with the button held, as in the other menus here.

## 2026-12-29: AIFF, AIFF-C and CAF files are written (PR: aiff-caf-write)

- AudioFile, ExtAudioFile and AVAudioFile make these too, of linear PCM. AIFF:
  integers of 8 to 32 bits. AIFF-C: the same, 16 bits with the low byte first
  (`sowt`), and floats of 32 and 64. CAF: all of them in either order, at any
  rate, and past 4 GB. The samples start at 4096 as in WAVE files.
- `AVAudioFile` makes an `.aif` file of floats as AIFF-C, which can hold them, and
  gives samples the order that a type has.
- Layouts of channels are written by their tag or bitmap. A CAF file of more than
  two channels has to have one, so without it says that it is not known.
- `check-sound-files` has Python's `aifc` module decode AIFF files too.
- Known: 24 and 32-bit integers with the low byte first are not written to
  AIFF-C, and samples without a sign neither to it nor to AIFF. Markers, loops
  and texts are not written.

## 2026-12-29: AAC is written to MPEG-4 files (PR: m4a-write)

- AudioFile, ExtAudioFile and AVAudioFile make `.m4a`, `.m4b` and `.mp4` files of
  AAC-LC, with the encoder that AudioConverter has: 8 to 96 kHz, one to six
  channels or eight. `sound_movie.c` writes the file.
- AudioFile takes packets with their descriptions, one after another, a magic
  cookie, and a packet table that says which frames are the encoder's own.
  Without a cookie the file describes the stream by its format.
- ExtAudioFile encodes what the program gives in its own format, rate and order
  of channels, and says in an edit list which frames were given, so a reader
  gets as many as were written. A layout with AAC's speakers in another order is
  taken as the program's.
- AVAudioFile has the settings for bits per second, in all or for each channel,
  and for the quality of a variable rate.
- The tables are written in the end (see DECISIONS.md). Files past 4 GB and past
  the frames that 32 bits count have wider numbers.
- An MPEG-4 file without any packets can be opened: it is one of no length.
- Tests: `tests/media/aac_written`; `check-sound-files` takes the files apart in
  Python, and has ffmpeg decode them where there is one. `sound_written` asked
  for PCM in `.m4a` and for AAC there as things that no file has: the first is
  now refused for its format and not its type, and the second is asked of WAVE.
- Known: files that are there cannot be changed or made longer, and packets
  cannot be written over. The tables come after the sound, for `AudioFileOptimize`
  too. The program's format cannot change once frames were given. No AAC in CAF
  files or ADTS streams, no HE-AAC, no texts or pictures. Not compared with a Mac.

## 2026-12-29: AVAssetWriter writes .m4a files (PR: writer-m4a)

- `AVAssetWriter` makes `.m4a` files of one input of sound, encoded as AAC-LC
  through ExtAudioFile: the rates and channels that has, from linear PCM in any
  form, with the settings for bits per second that AVAudioFile takes.
- The file is as long as the session. Samples before its start and after its end
  are left out to the frame, trimmed ones too, also when the end is said after
  they were given. Where the times leave a gap there is silence (see
  DECISIONS.md); a gap of more than a day is an error.
- A writer that fails keeps what it had encoded as a whole file and says why:
  `AVErrorDiskFull`, or the CoreAudio error under its own. One that is cancelled,
  or was given nothing in its session, leaves no file.
- `canApplyOutputSettings:` is NO for pictures and PCM in `.m4a`, which macOS
  does not put there, and for AAC of a rate or channels that it does not have.
  Apple Lossless and samples that are to be passed on as they are still fail
  when writing starts.
- The AAC encoder is quick about silence, with the same packets as before: an
  hour of it takes seconds and not more than a minute.
- Tests: `tests/media/asset_writer_aac`; `check-sound-files` takes its files apart
  too, and has ffmpeg decode them where there is one. WAVE files are the same as
  before to the byte.
- Known: AAC packets are not passed on as they are. No sound in `.mp4` or `.mov`,
  no texts or pictures, no fragments, and the tables come last whatever
  `shouldOptimizeForNetworkUse` says. Not compared with a Mac.

## 2026-12-29: MPEG-4 files whose sound starts late are read (PR: late-sound)

- A track may have an edit of nothing before the one that is heard, as macOS
  writes for sound that starts after its session. Such files were refused; now
  AVFoundation counts the silence in the asset's duration, `timeRange` of the
  track starts after it, and samples from a reader and the player have their
  time in the file. Reading PCM gives no samples for the silence, only later times.
- AudioFile, ExtAudioFile and what is built on them (AVAudioFile, AVAudioPlayer,
  NSSound) open these files too, and have the sound without the silence before it.
- Files with more edits than that, or with nothing else, are still refused.
- Test: `tests/media/avfoundation_aac`. Not compared with a Mac.

## 2026-12-29: AVAssetWriter passes AAC through (PR: aac-passthrough)

- An input without output settings puts the AAC-LC packets that it is given into
  an `.m4a` or `.mp4` file as they are, through AudioFile. As on macOS the format
  has to be known before, from `sourceFormatHint`: `addInput:` raises without it,
  and for PCM. Until now such an input was taken and failed when writing started.
- `.mp4` files of sound alone are encoded as `.m4a` files are.
- All packets are kept, and the file's edit says what is heard: the session, less
  what the samples' attachments trim. Sound that starts after the session has an
  empty edit before it, which AudioFile writes for AVFoundation alone.
- Refused, with the CoreAudio error under `AVErrorUnknown`: HE-AAC and what else
  is not AAC-LC in packets of 1024 frames, another rate, number of channels or
  stream than the hint's, and pieces of an ADTS stream (`fmt?`); packets whose sizes
  are missing, zero or more than there is (-50); times that leave a gap or
  overlap by more than rounding, or a tenth of a second in real time (-40); trimmed
  frames in the middle (`op??`). What came before is a file.
- On a full disk, when the last packets make room for the tables, what was not to
  be heard at the end still is not.
- Tests: `tests/media/asset_writer_passthrough`; `check-sound-files` compares its
  copies with their source packet by packet, and by ffmpeg where there is one.
  `asset_writer_aac` had expected an input without settings or hint to be taken.
- Known: a gap ends the file, also one that the clocks of a long recording in real
  time add up to. No pictures or second sound beside it, no HE-AAC, no fragments,
  and the tables come last. Not compared with a Mac.

## 2026-12-29: MP3 is decoded (PR: mp3-decode)

- MPEG audio Layer III by a decoder of our own (`coreaudio/mp3_decode.c`) behind
  AudioConverter: MPEG-1, MPEG-2 and 2.5, so 8 to 48 kHz, mono, stereo, sum and
  difference and intensity stereo, all block types, fixed, variable and free bit
  rates. AudioFile reads `.mp3` files, and through them ExtAudioFile, AVAudioFile,
  AVAudioPlayer, AVAssetReader, AVPlayer, NSSound and system sounds do;
  AudioQueue plays the packets.
- ID3v2, ID3v1 and APE tags are passed over. What the encoder's note says it put
  around the sound is trimmed; without a note nothing is. Damaged packets are
  silence, a last packet that is cut off is left out, and what is not a packet
  between two others is skipped.
- Tests: `tests/c/mp3_decoder` and `tests/media/mp3_files`, whose expected samples
  are other decoders'; `check-heard` listens to an MP3 file through each player.
  `tests/c/audio_converter`, `audio_file` and `audio_queue` had expected MP3 to be
  refused or every compressed file to have a cookie.
- Known: tags are not given as metadata, there is no encoder, and Layers I and II and
  MP3 inside WAVE, CAF or MPEG-4 files are refused. Where intensity stereo and short
  blocks come together, other decoders differ from each other on made-up packets, so
  they do not settle it. Not compared with a Mac.

## 2026-12-29: AAC that is passed through keeps its gaps and drift (PR: aac-apart)

- Packets that `AVAssetWriter` passes through may leave gaps, and their times may
  come from another clock than the sound: both ended the file before, in real
  time after about half an hour. The packets are the same as before, and the
  file's `stts` table says when each is (see DECISIONS.md).
- AVFoundation reads such files, also those of other programs, which were refused:
  the asset's duration has the gaps in it, packets have their times to the frame,
  and decoded sound comes in pieces with theirs. A player is silent in a gap.
  Files whose packets overlap by more than two of them are still refused.
- Refused by the writer as before (-40): packets that overlap by more than drift
  and rounding, and a gap of more than 2^31 frames (12 hours at 48 kHz), which many
  readers take for a negative number.
- A single time for several packets counts for all of them if it says that each
  lasts longer than it does.
- Tests: `asset_writer_passthrough` (`drift N` runs its clocks for N packets),
  `avfoundation_aac`; `check-sound-files` takes files with gaps and drift apart in
  Python and, where there is one, has ffmpeg find each packet and the sound at its
  time; `check-heard` listens to a gap. `asset_writer_passthrough` had expected gaps
  to be refused.
- Known: AudioFile, ExtAudioFile, AVAudioPlayer and NSSound give the sound without
  its gaps. In real time a gap of less than a tenth of a second is made up for by a
  frame for each packet, and until then what follows is early. Trimmed frames in
  the middle still end the file. Not compared with a Mac.

## 2026-12-30: Sound stops even if the speaker is stuck (PR: capy/sound-stop)

- AudioQueue and output units no longer wait forever in a PulseAudio write.
  A stopped microphone no longer leaves a thread waiting for its next sample.
  A unit disposed of by its own callback lives until its thread has finished.
- `check-heard` covers a server that never answers, loses its connection, stops
  taking sound or never confirms a drain, and that a slow answer, a long pause
  or a restart from the queue's own callback loses nothing. `check-pulseaudio` repeats playback
  with a real server and a pipe for a speaker, when PulseAudio is installed.
  Both check the samples after stopping, restarting and resuming the speaker.
- `media` checks the engine's rate by the clock, not the startup delay of the
  host's sound device. When listening to the microphone through the engine,
  silence after the last frame no longer counts as a gap inside the recording.

## 2026-12-30: Families that stopped programs at launch (PR: first-launch)

- Eighteen of twenty programs nobody had tried here closed at launch. What stopped
  them was completed by the family it belongs to, not by the name that was missing:
  - Loader: a program that links only CoreFoundation gets what Foundation has of it,
    once, under dyld's lock, before its own libraries start; a name that does not
    exist loads nothing. Relative library paths are looked for along run paths, and
    Swift names macOS has moved are found for programs that name the old library.
  - Foundation and CoreFoundation: calendars, time zones, character sets, bundles,
    bags, bit vectors, trees, sorting, dates; numbers and dates last once something
    refers to them weakly; processes are known by their Mac program; protocols are
    found by name. `-allObjects` works on an array, because Electron's open
    source sends it to one (`shell/browser/ui/file_dialog_mac.mm`) and works on a Mac.
  - Dispatch: I/O channels, and data objects that are NSData.
  - AppKit: promised pasteboard data and files, menu item and window members, title
    bar buttons in views of their own, controllers in the responder chain, documents
    that know their windows, and an application that tells when it is active, hidden
    or can be seen.
  - CoreText's font manager; CoreVideo's display links and colour spaces; Metal
    textures over an IOSurface and more shader arithmetic; WebKit's settings and
    stores (there is no web engine); FinderSync; StoreKit for a machine without a store.
  - libc: the file system table and what sysctl says of the processor.
- `tools/api-audit.py` reads programs, says which names they use and bitten lacks, and
  ranks them by how many programs do; `mrun --list-objc` lists bitten's side.
- Tests: `check-provider-loading`, `check-corefoundation-alone`,
  `check-moved-swift-names`, `check-dlopen`, and one or more for each family in
  `tests/`. LocalSend received a file and sent one, to a script on the same machine.
- Known: every calendar counts as the Gregorian one. A run loop in an empty mode
  times out where a Mac says it finished. CoreVideo's OpenGL calls and StoreKit's
  SwiftUI views are missing. Metal on a graphics card was only run with a software
  driver. The negative sign of a flipped view's backing points is known from
  Flutter's source only. Not compared with a Mac.

## 2026-12-30: AVPlayer starts on a sample and does not repeat itself (PR: sound-start)

- The first sound was taken from the time a moment after the clock had started,
  so between two samples: everything after it was interpolated, and a busy
  processor lost the start. It is the time at which the clock starts.
- The output is given sound 90 ms before it is heard. The renderer allowed 100 ms
  in both directions, so a speaker that took its first sound quickly made it jump back
  10 ms later and play a tenth of a second twice. Ahead, the 90 ms now come on top.
- `check-heard` wants MP3 by AVPlayer exact, as it does by the other players (it
  allowed 0.02, for half a sample).

## 2026-12-30: More families that stopped programs (PR: first-launch-2)

- Files and system: every documented file and volume property, one implementation
  for Objective-C and Swift; `exchangedata`, `mkfifoat`, `vm_copy`, the `err(3)`
  family, quality of service, the system version's file; libxml2, libxslt, libexslt
  and SQLite bound whole to the host's (the images install them).
- Memory comes from the zone a program puts first, so Firefox's own allocator
  serves all of its memory.
- Mach: rights made in another process through its task port, and no-senders
  notifications.
- Security: revocation by OCSP and CRL for programs that ask for it, which had been
  accepted and ignored; missing issuers are fetched; trust settings; certificates of the user's own from
  the file `SSL_CERT_FILE` names; access lists of passwords and private keys.
- AuthenticationServices: web sign-in, security keys, single sign-on, Sign in with
  Apple and saved passwords, answered as on a Mac that has none of them set up.
- AppKit: focus rings, scroller parts, window restoration, the save panel's name
  field and its question before a file is replaced; windows move when the program
  moves them, below the menu bar; layers that ask to be displayed are drawn; a
  shortcut that a view took and passes on later reaches the menu.
- CoreGraphics' shadows; CoreText's variable fonts; Launch Services by file
  reference; a file's metadata; locale identifiers; log signposts and locks in Swift.
- Firefox, LibreOffice, LocalSend, Sublime Text, draw.io and Visual Studio Code did
  their main job, quit, and did it again after a restart.
- Known: scroll views show no scroll bars. No offer to reopen windows after a crash.
  CFF2 fonts do not vary, and an adjusted variable font is drawn as shapes in a PDF.
  Linux schedules all quality-of-service classes alike. No program is found for a
  file type, and metadata has no search index. draw.io's Metal library does not
  compile, and it goes on without. How strong a layer's shadow blurs is assumed.
  Windows that programs move were tried on X11 only. Not compared with a Mac.

## 2026-12-30: Scroll bars (PR: scroll-bars)

- No scroll view had ever shown one: NSScrollView made two scrollers and kept
  their values, but never put them in the view or gave them a frame.
- NSScrollView places its scrollers in both styles, beside the content or over
  it, with insets, borders, a table's header and corner view, and right to left.
  Legacy ones hide when there is nothing to scroll, if told to. Overlay ones
  show when the view is first seen, while the user scrolls, while the pointer is
  on them and for `flashScrollers`, then fade. Which style: docs/DECISIONS.md.
- A document that changes size moves the scrollers with it, and a view past its
  new end comes back.
- The knob, the track (a page, or with Option the spot), the wheel, and Page Up,
  Page Down, Home and End scroll one content. The paging keys had done nothing.
  Moving the mouse on a held track no longer pages for each movement.
- SwiftUI's ScrollView, List and Form have the same scrollers;
  `scrollIndicators`, `showsIndicators`, `scrollIndicatorsFlash` and
  `contentMargins(for: .scrollIndicators)` do what they say.
- Constraints between a document and its clip view hold for the document at rest.
  The layout pass had moved a pinned document along with the scroll, so it never
  moved on the screen (VLC's preferences).
- A press on the scroller of the open panel's list is the scroller's, not the row's.
- Tests: `appkit/scroll_bars` (with SCROLL_BARS_PICTURES set to a folder it leaves
  pictures) and `swiftlib/scrollbars`.
- Known: content insets still shrink the clip view instead of letting the content
  go on under what is above it. Accessory views beside a scroller do not make a
  scroll view fall back to legacy bars. SwiftUI's `scrollTo` does nothing.
  `-autoscroll:` does nothing. Not compared with a Mac.

## 2026-12-30: What programs need, read from their files (PR: app-scan)

- `tools/app-scan.py scan FOLDER` reads every Mach-O file of an unpacked
  program without running it and lists what it asks macOS for that this build
  of bitten lacks: imports, Swift names, Objective-C methods, and methods sent
  to one class of macOS by name that another class would have hidden. Weak
  imports, methods asked for with `respondsToSelector:` and code only for a
  macOS newer than 15 are told apart. `rank` counts programs per name.
- It reads what the loader binds. `tools/library-coverage.py` reads the symbol
  table, from which many shipped programs have stripped their Swift names, so
  its count misses those.
- It cannot see names built at run time, code inside archives, or anything
  that is there but behaves wrongly.
- Test: `make check-app-scan`, a made-up program in both forms of fixups.

## 2026-12-30: Small gaps in Foundation (PR: foundation-gaps)

- Strings: every encoding iconv has, in Objective-C, CoreFoundation and Swift;
  lossy and partial conversion; the encoding of a file or some data recognized;
  transforms; comparing and searching by number, accent, width and regular
  expression; completing paths; formats checked before use.
- Property lists in OpenStep's text format are read everywhere, and by one parser
  with `.strings` files. A list asked for as mutable is mutable all the way down;
  only its outermost container had been.
- Numbers: `NSDecimalNumberHandler` and the exceptions decimal arithmetic raises;
  decimals exact to 38 digits; `NSNumberFormatter` with both its behaviours, the old
  formats of `setFormat:` included; a formatter's copy has all of its settings.
- Whole numbers past the largest signed one keep their digits in `NSNumber`,
  CoreFoundation, JSON, both kinds of property list and Swift's coders. They had
  turned negative or been rounded.
- Dates: `NSDateInterval` and its formatter; `%` formats of before Mac OS X 10.4;
  dates found in text by `NSDataDetector` and `+dateWithNaturalLanguageString:`; more
  of `NSDateComponentsFormatter`; the notifications of a new day and of a clock that
  was set.
- URLs keep what they are relative to, in Objective-C, Swift, archives and property
  lists, and what is made of them keeps it too. A file URL asks the disk whether it
  names a directory, unless it is told. A Swift property list now holds a URL as a
  Mac's does, not as a string.
- Files: `NSFileWrapper`; a file manager's delegate, relationships, unmounting, type
  and creator codes; copies keep the date of the last change; app group folders,
  made for a program that is entitled to them. `NSProgress` can be current, and takes
  in what is made meanwhile.
- Collections: what is left of arrays, dictionaries, sets and ordered sets;
  `NSCountedSet`; the difference between two ordered collections, and moves in it.
  What they hold is printed as on a Mac: indented, and quoted unless it is only
  letters and digits. `NSHashTable`, `NSMapTable` and `NSPointerArray` take pointers
  that are not objects, and functions of the program's own, from C too.
- Archives: keyed archives are binary unless told otherwise, as on a Mac. Classes can
  go by other names, objects by stand-ins, and an object referred to only
  conditionally stays out if nothing else holds it. Errors know what is under them,
  and ask their domain's provider for what they do not say.
- Data: compressed with all four algorithms (LZMA is the host's liblzma), and LZFSE
  data now gets smaller, as LZVN blocks: it had been stored as it was. Data that may
  be discarded, and a cache that then forgets it.
- Observing: a key that depends on others changes with them; members of a list or set
  that come and go are told of one by one, also through `mutableArrayValueForKey:`
  and its like. Setting a number to nil by its key raises, unless the class says
  otherwise: it had become 0.
- A program's own kind of array, dictionary or set can be given to CoreFoundation,
  which asks it for what it holds. It had been read as if it were one of ours.
- Messages to a chosen thread; an invocation as an operation or from a timer; memory
  zones.
- Character sets cover all of Unicode, in Objective-C, C and Swift. They had held
  the first plane and guessed at it: a set of one emoji matched halves of others, and
  capital letters ended with Latin-1. The ready-made sets are the general categories
  Apple names, from the host's ICU; strings and scanners go by whole characters.
- `CFUserNotification` whole: fields, check boxes, menus, updates, run loop sources. A
  note and a caution had each other's style.
- CoreFoundation: every match of a string, character clusters, XML entities, where a
  URL's parts are in its bytes, attributes over a range, access lists and owners' UUIDs
  in `CFFileSecurity`, property lists to and from streams.
- Scripting: objects have class descriptions, from the app's scripting definition or
  older script suites, which `NSScriptSuiteRegistry` holds. Scripts a user supplies run
  when they are shell scripts or programs (`NSUserUnixTask`).
- Apple events and object specifiers written as text (`AEBuildAppleEvent`,
  `CreateObjSpecifier`). Apple's page on that text was not to be found, so it follows
  the known notation.
- `NSLinguisticTagger` and `NSOrthography`: words, sentences, paragraphs, scripts and
  languages. Detected text can be a postal address (American, Canadian, British) or a
  flight, and a text checking result of any kind can be made.
- Attributed strings from Markdown in Objective-C, tables too, over the parser Swift's
  `AttributedString` has. A block is an `NSPresentationIntent` and inline styles are a
  number, where an `NSAttributedString` made in Swift held Swift values before.
- People's names for Objective-C (`NSPersonNameComponents` and its formatter).
- `NSMachPort`, `NSPortMessage` and `NSMachBootstrapServer`. A port gets its Mach right
  only when somebody needs it, since most keep a run loop alive and no more.
- An item provider gives an item as the class the handler names. It gave the bytes.
- The transformer named `NSSecureUnarchiveFromData` gave back an object of any class; now
  the outermost object is of a listed class or there is none. What is within it is checked
  since secure-unarchive, below.
- A damaged binary property list could have the reader read or write past its ends (a
  number of 32 KB, a string of 2^63 characters) or never finish (lists named twice over at
  every level). Its arithmetic is now in `NSBinaryListReader.h`, which compares every
  length with what is left; `tests/foundation/plist_damaged.c` tries it natively under the
  sanitizers.
- Undo's own information and counts, converting `NSMeasurement`, an operation queue's
  progress, the type of an XPC argument. `auditToken` of an XPC connection is not in
  Apple's documentation; programs that check their callers read it all the same.
- Why a program closes on an exception is written before the program's own handler runs,
  which may end the process.
- Known: `NSLinguisticTagger` has no model of any language, so it does not offer lexical
  classes, names or lemmas; asked all the same, it calls each word some other word.
- Known: no program here hosts app extensions, so there is `NSExtensionItem`, which is
  only data, and no `NSExtensionContext`. `NSBundleResourceRequest` is not of macOS.
  Socket and message ports (`NSSocketPort`, `NSMessagePort`) are missing.
- Known: there is no AppleScript, so OSAKit has no language, and it, `NSAppleScript` and
  `NSUserAppleScriptTask` say that the component cannot be opened. An alert of
  `CFUserNotification` is shown by the program itself and goes when that ends.
- Known: there is no iCloud and no file provider, so a file manager answers as it
  does for a user who is signed in to none. `NSFileWrapper`'s serialized form is our
  own, since Apple's is not described; it refuses data made on a Mac. A counted set's archive is ours too.
- Known: dates in text are read in English only. Which encoding some data is in is
  judged by rules of our own, so short or mixed text can be judged otherwise than on
  a Mac.

## 2026-12-30: Who may open the display's page (PR: display-origin)

- The browser page's server took a WebSocket from any page open in the user's
  browser, which could then see a program's windows and type in them. It now
  refuses another page's `Origin`, and any `Host` but localhost unless the
  address has the token printed at the start.
- A connection that is not from loopback needs the token even if it says
  `Host: localhost`. A container cannot tell where a connection is from, so its
  image turns that part off (`BITTEN_DISPLAY_FORWARDED`).
- No page can show this one in a frame, where the user's own clicks and keys, meant
  for the other page, would have reached the program.
- Test: `tests/c/display_access.c`.

## 2026-12-30: Classes are checked before objects are made (PR: secure-unarchive)

- An archive names the class of every object in it, and `NSKeyedUnarchiver` made the
  object first and compared classes afterwards, only for the outermost one. So a file
  could run any class's `initWithCoder:`. With secure coding on, a class is now looked
  at before anything is made of it, at every depth, after the class maps, the class
  hints, `classForKeyedUnarchiver` and the delegate have had their say.
- It must be listed, or descend from one that is, and support secure coding. One with an
  `initWithCoder:` of its own must say so itself.
- What an object decodes without a list, and what a collection holds, is held to the list
  the object itself was decoded with. There, strings, numbers, dates, data, arrays and
  dictionaries may come unlisted.
- A refusal is an error, after which that unarchiver decodes nothing more, or an
  exception if `decodingFailurePolicy` says so. The error names the class.
- `initForReadingWithData:`, `unarchiveObjectWithData:` and
  `unarchiveTopLevelObjectWithData:error:` go without secure coding, as on a Mac. It
  can't be turned off once asked for, nor by an object that is being decoded.
- Mutable strings and data are archived as mutable, as on a Mac. They had come back as
  ordinary ones.
- A class in Swift goes to Objective-C as the class object. It had gone as a boxed value,
  so the lists of classes Swift programs give arrived empty, which had meant that
  anything was allowed. A class object no longer passes for an instance of its class
  either, and `decodeObject(of:forKey:)` takes a list of classes.
- Asking for mutable containers copied a container once for every place that names it, so
  a binary property list of under 200 bytes never finished. Each is copied once.
- Tests: `tests/foundation/secure_unarchive.m`, `tests/foundation/plist_damaged.m`,
  `tests/swiftlib/classlists.swift`.

## 2026-12-30: AppKit's pictures, colours, and opening apps and files (PR: appkit-small)

- `NSWorkspace` finds applications: those a program brings with it (login items, helpers),
  the one it is inside of, and those in the Applications folders. They are found by name,
  identifier, file type and link type, from what their `Info.plist` says they open, and
  Launch Services' functions answer from the same place.
- An application it finds is started as a process of its own, with an
  `NSRunningApplication`, the launch and quit notifications, and the files and links it was
  given. Until now a program heard that an application had opened when none had. One that
  is not there is now an error, and so is a file that nothing opens.
- A link or file the program itself takes comes back to it. `$BITTEN_OPEN` still gets
  every link and file when it is set, and web and mail links still go to the desktop's browser.
- An application that already runs can't be told of new files, so another is started with
  them; a Mac would hand them to the first. There is no Finder, no desktop picture, no
  disk to eject and no default application to set: these answer nothing or an error.
- A program sees every application of this user's that bitten runs, not only what it
  started. Two that start each other unless the other runs would otherwise never have
  stopped. Applications that answer each other's links end at the ninth in a row.
- A link to an application starts it only from an Applications folder or the program's own
  bundle (see `docs/DECISIONS.md`).
- Several programs can use the browser page: one that finds port 7681 taken takes a
  free port and prints its address.
- GIF files are read with every frame, and image views play them. Bitmaps take 1 to 16-bit,
  floating-point, planar and CMYK samples, and TIFF is written packed. PDF pictures are drawn
  by the PDF engine: 76 of 134 found in local apps had come out blank. EPS pictures give
  their size and data, but nothing here runs PostScript to draw them. Bitmaps are saved as
  TIFF, PNG or JPEG only.
- 54 of the images AppKit names are drawn, by us. Gradients, colours from hue and grey colour
  spaces are complete. `getComponents:` wrote four numbers for a grey, where there is room for two.
- SwiftBar crashed because `SortOrder` was not frozen: programs pass the case itself, and
  we read it as an address. Cyberduck crashed because an attributed string's initialiser
  returned another object than `+alloc` had: its Java bridge keeps the first. `+alloc` now
  sends `+allocWithZone:`, too, for every class.
- Writing a binary property list compared each value with all before it, so an archive of
  10,000 strings took 20 seconds. It takes a tenth of one.
- An archive nested deeper than the stack goes is refused. It used to crash the program. A list
  under two keys is held to the classes each key allows.
- Tests: `tests/appkit/workspace_apps.m`, `gif_frames.m`, `image_reps.m`, `tiff_images.m`,
  `named_images.m`, `path_and_hue.m`, `tests/foundation/secure_unarchive.m`.
