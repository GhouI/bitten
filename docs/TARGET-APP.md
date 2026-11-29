# The target app: what runs

The yardstick is a terminal app distributed as a disk image. `App.dmg`,
`App` and `appcli` below stand for the image, the window executable and the
bundled server/CLI. bitten loads their x86-64 slices. Nothing from the
image is distributed here.

| Program | Missing required imports | Unbound weak imports | What works |
| --- | ---: | ---: | --- |
| `appcli` (Go, cgo, SQLite) | 0 | 0 | Starts the server, creates terminal sessions and sends and captures shell input and output |
| `App` (SwiftUI, AppKit, Metal) | 0 | 80 | Runs end to end: the workspace with live terminal panes, tabs, splits, the command palette, menus and Settings (every page, search, sheets); installs and starts the server as a LaunchAgent and connects to it |

These are `mrun --check` counts for the two executables, not counts of
working features. The loader can leave a weak import unbound. An
Objective-C method sent by name, a Swift cast and a window that never
draws an image don't show up as missing imports.

## The server and CLI

The server uses a Unix socket and keeps session state in SQLite. The CLI
can start a session, send a command and read its output with
`appcli capture`. The shell runs on a pty. In the container, bitten's
`/usr/bin/login` handles the macOS login invocation.

[The terminal viewer](../examples/mac-terminal/terminal.py) uses the same
unmodified CLI: it polls capture for the screen and sends keystrokes with
`appcli send`. This is a way to use the terminal engine without starting
the GUI. The viewer on port 7680 is separate from the browser display on
port 7681, which shows the app's own windows.

The local server path does not need certificate trust evaluation.
`SecTrustEvaluateWithError` does not verify certificate chains yet, so
external connections that depend on it fail with the default settings.
The [container end-to-end check](../tests/e2e/target-app.sh) exercises a
local session, not remote login or every CLI subcommand.

## The app's own window

SwiftUI draws the workspace and its controls through AppKit, in the browser
display (or X11). The software Metal device compiles the app's shaders
(`tools/metal-compile.py`, with clang, in the runtime image too) and renders
each terminal pane; the frame becomes the pane layer's `contents`, drawn on
whole device pixels. Keyboard input reaches the shell, and tabs, splits,
pane zoom, the command palette, context menus, popovers, sheets and every
Settings page work.

[NEXT.md](NEXT.md) lists what is still in the way (mostly speed: each
SwiftUI host rebuilds its whole tree on a change) and the tools for
measuring and debugging it.
