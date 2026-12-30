# Decisions

Why bitten is built the way it is, by topic. Each entry says what was chosen, why,
and what it costs. How things work is in [ARCHITECTURE.md](ARCHITECTURE.md), and
what happened when is in [LOG.md](LOG.md).

| File | What is in it |
|---|---|
| [approach.md](decisions/approach.md) | No virtual machine, our own layer, what may be used from the host, failing honestly, tests |
| [runtime.md](decisions/runtime.md) | Symbols, system calls, paths, the Swift and C++ libraries, disk images, mistakes not to repeat |
| [graphics.md](decisions/graphics.md) | OpenGL, Metal, PDF |
| [windows.md](decisions/windows.md) | Browser and X11 display, scroll bars, event taps, Carbon, QuickLook |
| [sound.md](decisions/sound.md) | Decoders, sound files, AVAudioEngine, PulseAudio |
| [services.md](decisions/services.md) | The host's libraries, missing devices, certificates, the keychain |

Adding one: put it in the file of its topic, in about ten lines. Leave out how it was
found and what the code already says. When a decision changes, rewrite its entry
instead of adding another.
