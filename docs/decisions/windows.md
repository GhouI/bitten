# Windows, events and programs

### Draw once, show in a browser or on X11
AppKit presents a bitmap and reads events through one interface
(`src/frameworks/display`). The browser is `mrun`'s default because it needs no display
server. It listens on loopback, port 7681, unless `BITTEN_DISPLAY_PUBLIC` is set, as the
container image does. `BITTEN_DISPLAY=x11` gives a host window for each Mac window
(through Xwayland on Wayland) and falls back to the browser. `docker/bitten` picks X11
when `DISPLAY` is set.

### Scroll bars overlay the content unless the user says otherwise
On a Mac the "Show scroll bars" setting decides, and its automatic choice goes by the
pointing device. bitten follows the setting (`AppleShowScrollBars`; `Always` gives legacy
bars), also while a program runs. Without it, bars overlay: the display does not say which
device scrolled, scroll events look like a trackpad's, and a program looks the same on
every machine. The cost is that a Mac with only a mouse shows bars all the time, and
15 points less content.

A scroller class that does not say it can overlay keeps legacy bars, as documented. How
long a bar stays (0.7 s) and fades (0.25 s) are our numbers; Apple gives none.

### Event taps and window lists know this program alone
The display gives each program only the input for its own windows, so taps, event counts,
`CGEventPost` and `CGWindowList` cover those. The screen is not shown to a program: the
calls answer as macOS does without that permission.

### Carbon's services work within the program
- An Apple event to the program itself runs its handler; to another it is `procNotFound`.
- Typing and clicking go to NSApplication, not to Carbon events. A registered hot key
  fires only in the program's own windows.
- Accessibility answers for the program's own windows and views.
- Login items are kept, but nothing starts them.
- Aliases and print settings have a form of our own. A Mac's are refused, not misread.

### QuickLook generators run inside the program
macOS has a process for them. Here the program that asks loads them, with no service to
keep running, and a generator that crashes takes the program with it. Only the types that
the running application and its plug-ins declare are known.
