# Where to pick up

The target Mac application runs end to end on Linux. Its window shows the
workspace with live terminal panes (Metal, drawn into the window), tabs,
splits, pane zoom, the command palette, menus and context menus, Settings
with every page, search and sub-pages, and window resize, zoom and
minimise in the browser display. Typing, shortcuts (menu, view and SwiftUI
button shortcuts), copy and paste, and dark mode work. Opening and closing
windows no longer leaks.

## What stands in the way

1. **Speed.** Idle with the main window up: about 1.5% CPU. A pane's
   cursor-blink frame copies its unchanged cell backgrounds (a pass's first
   draw after a clear is kept with its inputs) and shades only the glyphs and
   the cursor; paused display links no longer wake the process. Nine Settings page switches cost about 1.7–2.1 s of CPU, the
   idle terminals' share included (`tools/settings-bench.py` measures it,
   but runs vary widely with the app's own background work: compare
   interleaved runs or profile shares;
   22 s for eight at the start of the speed work). What is left there is the app's
   own view bodies on each rebuild (a host still rebuilds its whole tree;
   incremental re-evaluation is the next large step), CoreGraphics
   rasterizing and retain/release. The Shortcuts page is the heaviest
   (about 0.7–0.85 s of CPU a visit, two builds on the first; scroll views
   now draw only the rows they show). Themes is about 0.2 s, the
   Terminal page about 0.3 s on a first visit. The first window frame
   comes 0.8–0.95 s after launch.
   - Measure costs from the process's CPU time (utime+stime in
     /proc/PID/stat around the action) or an unflagged perf profile:
     `BITTEN_REBUILD_DEBUG`'s own times run several times too high (its
     output formats long SwiftUI type names inside the timed sections).
   - A page's first build is followed by a second one: after the first
     placement the app stores what it measured in `@State` (on the
     Shortcuts page about 200 `Int` values from its appear actions, a
     `CGSize` and a `CGFloat` from geometry changes). Those actions now run
     right after the placement and the host rebuilds before it draws, so
     no stale frame is drawn, but the whole host still rebuilds.
     Rebuilding only changed subtrees would not save much here: the
     changed state is in nearly every row, so every row and the grid
     around them would be rebuilt anyway. It would pay off for changes
     confined to a small part of a page (a toggle, a hover). It needs a
     view's dependencies tracked per place in the tree, not per host:
     - state writes would mark the place they belong to;
     - Observation registrations would be kept and cancelled per place;
     - appear and disappear keys would be recorded per subtree;
     - environments would keep their identity when nothing in them
       changed. `EnvironmentValues` is two dictionaries copied on write,
       so a rebuild makes new storage even when every value is the same;
       interning a child environment by (parent, key, value) would keep
       it, but only for values that can be compared. Measured over two
       Shortcuts visits (14,000 writes): the most frequent are bitten's own
       `_CustomButtonStyle` (3,175) and `AnyShapeStyle` (2,318) wrappers
       and `_FocusTarget` (807), none `Equatable`; the app's models
       (`Settings`, `ShortcutStore`...) are classes; the rest (`Bool`,
       `Optional<Int>`, `Font`, `_ButtonAppearance`...) are `Equatable`.
       So interning needs identity for class references, equality for
       bitten's style wrappers (the wrapped style's type and bytes) and an
       id for focus targets. SwiftUI would re-evaluate only
     the bodies that read them. Reusing the nodes of views whose value,
     environment and dependencies are unchanged would halve a visit's cost.
   - `BITTEN_PERF_MAP=1` writes /tmp/perf-<pid>.map with the Mach-O
     images' symbols for naming `perf script` addresses. SwiftUI stacks
     are deep: raise `/proc/sys/kernel/perf_event_max_stack` (127) and
     record with `--call-graph fp,1024`. Frames in the app's own code
     break the chain, so inclusive shares above them are understated.
   - `BITTEN_REBUILD_DEBUG` logs each host's builds, placements and draws
     with their times, why each was invalidated, and what changed: a
     `@State` or focus value (by type), an `ObservableObject`'s
     objectWillChange, or an observed read in a body or a placement;
     `BITTEN_OBSERVATION_DEBUG` the @Observable and @Published writes that fire;
     `BITTEN_DISPLAYLINK_DEBUG` ticks sent and skipped per display link;
     `BITTEN_DISPLAY_DEBUG` who asked for each full redraw.
   - Wall-clock CPU of a scripted run varies by 10% or more when other
     builds share the machine; compare profile shares for small changes.
   Wait 8 s or more before judging that an animated change didn't happen.
2. **The Terminal settings typography row.** With the window at the
   app's 740-point default, the row is 507 points wide. The size, weight
   and line height columns take what their content needs: 130, 117 and
   127 points. Three 1-point separators and 12-point gaps take 75 more.
   That leaves the font style column, flexible from 0 to 180, with 58
   points. Its picker's label then gets about 25, and "Regular" shows as
   "…". The size column is a 19-point icon, a 41-point field and two
   24-point stepper buttons. If macOS's fonts or button widths are
   narrower, the style column grows by the difference. The window can be
   widened to 900, and the column grows with it up to 180.
3. **Paste timing.** A paste once arrived in bash as literal `[200~…~`.
   That is consistent with the escape byte reaching readline more than its
   key-sequence timeout before the rest. It pastes correctly now that
   frames are faster; watch for it under load.

Settled most recently: URL(string:) checks each part as RFC 3986 allows, with URL path building, ISO 8601 styles and String line ranges and transforms all differential-tested against swift-foundation (whose Linux default locale, en_001, differs from en_US: generated cases name their locale); OSLog(subsystem:category:), NSFontManager family members and Combine key-value publishers work. Before that: key-value observing notifies from setters (Swift `@objc dynamic` too) and follows key paths; an NSOperationQueue race that crashed launch-time update checks is fixed; a pending SwiftUI change shows in the next frame (the `-Onone` build passes again); text lines and outlines are laid out once. Before that, drawing got cheaper. Clips clear and scan only where
they can cover, repeated path fills reuse their coverage, and a terminal
pane's unchanged background pass is copied, so idle is about 2% CPU. JSON
and property-list coders, IndexSet and CharacterSet are differential-tested
against swift-foundation (encoding, errors, strategies, parsing). Before that:
a SwiftUI view that leaves the tree loses its `@State` (and other plain
state), so one that comes back starts afresh; Auto Layout passes no longer
walk every view; SwiftUI's secondary and tertiary text draws grey
(Text.foregroundStyle kept only colours); `.contextMenu` shows its menu
on a right click and a `Menu` pops up instead of running its first item;
tool tips (AppKit's and `.help`); `defaultScrollAnchor`; selectable text
(`textSelection`); a slider no longer keeps itself alive. Foundation's
FormatStyle, String(format:), URLComponents, URL paths, string search and
comparison, error descriptions and UUID/JSON dates have differential tests
against swift-foundation. A launch hang (an uninitialized lock in Combine,
which left automatic updates switched off in the app's preferences) is
fixed.

Settled before that: text editing in the app's fields (they are
its NSTextView field editor): word moves, Shift-selection, Option-Delete,
Tab and Shift-Tab through the key-view loop, undo and redo with coalesced
typing, triple-click and a context menu. SwiftUI TextField keeps its
editing state across rebuilds. switching to dark mode while the app
runs (enums now print their case, and the app's style caches are keyed by
such descriptions); the lines left after resizing the main
window were partial repaints with fractional dirty rects (now whole
pixels). The window's backdrop fills it (several views in one background
are layered). Settings pages are freed when Settings closes. Sheets are windows (Add Remote Host, the
theme editor). Settings ▸ Themes ▸ New no longer crashes. That crash was
GridRow's stored fields: a frozen type's field list matters, not just
its bytes, because programs read field offsets from metadata. Grids span
and align cells. In a text field in a sheet, the first Escape reverts the
field (the app's delegate does this) and the second closes the sheet, as
on macOS.

## Finding problems

- `tools/app-scan.py scan FOLDER` lists the imports and methods an unpacked
  program uses that bitten lacks, without running it.
- `tools/selector-audit.py PROGRAM DUMP` lists the selectors a program
  sends that no loaded class implements (run it with
  `BITTEN_ALLOC_STATS=600 BITTEN_SELECTOR_DUMP=path`, then `kill -USR1`).
  What is left for the target app is selectors it only compares (text
  commands), sends after `#available(macOS 26/27)` checks or
  respondsToSelector: (corner and tint APIs, setRole:, image
  visibility), or sends to TextKit 2 objects it never gets
  (textLayoutManager is nil).

- `BITTEN_EVENT_DEBUG` routes, `BITTEN_HIT_DEBUG` SwiftUI hits,
  `BITTEN_VIEW_TREE` / `BITTEN_SWIFTUI_TREE` trees, `BITTEN_DRAW_PROFILE`
  paint time, `BITTEN_METHODS=Class` a class's methods and ivars.
- `BITTEN_ALLOC_STATS=N` live instances per class every N seconds (leaks;
  `BITTEN_ALLOC_TOP=N` lists more than the top 30 classes, and diffing two
  reports taken with `kill -USR1` around a repeated action shows what it
  leaves behind; signal the mrun process, not `setsid` or `timeout`),
  `BITTEN_MONITOR_DEBUG` event monitors, `BITTEN_WINDOW_DEBUG` window
  frames, creation and freeing, `BITTEN_SYMBOL_DEBUG` symbol images.
- `BITTEN_CRASH_REPORT=stderr` gives a backtrace on a fatal error.
- Memory: the SIGUSR1 report also gives malloc's bytes in use and held.
  In use growing means something leaks; only held growing is the
  allocator keeping freed memory. Under `LD_PRELOAD=build/redzone.so`
  the report adds live malloc bytes by allocation site, so diff two of
  them. `BITTEN_FIND_REFS` takes object or block addresses (`0x…`,
  comma separated), or `BITTEN_FIND_REFS_FILE` names a file of them read
  at each signal. `BITTEN_IMAGE_DEBUG` logs NSImages rendered to
  bitmaps; `BITTEN_CACHE_DEBUG` logs NSCache lookups with their keys.
- `BITTEN_ALLOC_STATS=N` also prints at once on `kill -USR1 <mrun pid>`:
  take one report, repeat an action a few times, take another, and diff
  them.
- Leaks: `BITTEN_FIND_REFS=Class` then `kill -USR2 <mrun pid>` lists what
  points at each live instance (object class and offset, or the mapping),
  a few levels up (`BITTEN_FIND_REFS_DEPTH`, 3), for the first
  `BITTEN_FIND_REFS_MAX` instances (40); `(weak)` marks `__weak` slots. Under
  `LD_PRELOAD=build/redzone.so` (built with `-fno-omit-frame-pointer`),
  malloc blocks are named by their call sites and freed memory is
  skipped. A cycle shows as holders inside the object's own tree (a
  closure in a node capturing the host). When nothing outside holds an
  object with a retain count above one, `BITTEN_TRACE_RETAINS=Class` with
  the same signal prints the call stacks whose retains and releases don't
  balance. `BITTEN_HEAP_QUARANTINE=3` makes a retain of a freed
  Objective-C object stop and name its class.
- Heap corruption ("corrupted size vs. prev_size" and friends):
  `cc -O1 -g -shared -fPIC -o build/redzone.so tools/redzone.c -ldl`, then
  run with `LD_PRELOAD=build/redzone.so`. It names the overrun block, its
  size and who allocated and freed it (`REDZONE_SCAN=N` checks every live
  block each N frees). Valgrind doesn't get far with the target app.
- Drive the browser display with Playwright (one connection per run).
  Before testing, check no stale `mrun` holds the display port.

## How to build, test and check

```
make -j                                  # mrun, frameworks, standard library and overlays
make check                               # Mach-O tests
make SWIFT_FLAGS=-Onone BUILD=build-onone check
build/mrun --check "<app>/Contents/MacOS/<executable>"
docker build --target test .
docker build -t bitten .
APP_DMG=/path/App.dmg APPCLI=appcli tests/e2e/target-app.sh
```

Substitute the actual CLI name for `appcli`. The end-to-end check drives
the bundled server and CLI through bitten's viewer, not the app's own GUI.
For the latter, launch the window with a separate `HOME`, `XDG_RUNTIME_DIR`
and `TMPDIR`; use a separate `BITTEN_DISPLAY_PORT` for the browser page.

Build the full tree with gcc, make, clang, `ld64.lld` and the Linux Swift
toolchain (on `PATH` or in `/opt/swift/usr/bin`). Go tests also need Go.
`tests/swift/` exercises the runtime without a standard library;
`tests/swiftlib/` compiles against bitten's `Swift.swiftmodule`.
A companion `NAME.lib.swift` builds as a separate resilient module and
`NAME.flags` supplies test-specific compiler flags.

- Use a branch and PR for each small step; add an entry to `docs/LOG.md`.
  Leave the merge to the maintainer.
- Run `make check` and the `-Onone` build for Swift work. Unoptimised
  code exercises runtime paths the optimiser can remove.
- For loader, path or image changes, run the container end-to-end check
  and the Docker test stage.
- Keep app binaries, extracted resources and captures outside the repo.
  See [DECISIONS.md](DECISIONS.md) for how interfaces are implemented.

## How the standard library is made

Declaring the same public API as Apple's stdlib in a module named `Swift`
makes the compiler emit the same symbol names, so programs bind to it.
Points that are easy to get wrong:

- `@frozen` types and anything inlinable code touches must keep Apple's
  layout exactly (programs inline against it).
- Requirement order in protocols does not matter (Apple's protocols are
  resilient: programs use dispatch thunks and descriptors), so protocols
  can grow over several PRs.
- Members Apple declares over `~Copyable` generics but with
  `@_preInverseGenerics` keep their old mangling: declare those as plain
  generics (see `stdlib/Pointers.swift`).
- The compiler requires some declarations to exist before it accepts
  certain code: pointer conversions need every pointer type plus five
  `_convert...Argument` functions; C imports and `@_cdecl` need the C type
  aliases; array literals need the uninitialized-array intrinsics. The
  open-source compiler (`lib/AST/ASTContext.cpp`, `lib/Sema/`) says what.
- Find what a program needs with
  `mrun --check <bin> | awk -F'\t' '$1=="MISSING" && $3 ~ /libswiftCore\.dylib/ {print $4}'`
  and `swift-demangle`.
