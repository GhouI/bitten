<p align="center">
  <img src="docs/images/header.jpg" alt="bitten: run macOS apps on Linux without a virtual machine. Experimental compatibility layer, open source." width="100%">
</p>

# bitten

bitten opens Mac apps on Linux, without a Mac or a virtual machine. It is for
developers who have no Mac and want a quick look at how their app looks and
behaves.

<p align="center">
  <img src="docs/images/vlc-in-browser.png" alt="VLC's window and Mac menu bar, shown in a browser page" width="852">
  <br>
  <em>VLC, a Mac app, running on Linux and shown in a browser.</em>
</p>

## Status

Early and experimental. **Most apps don't work yet.** In the last test of 20
popular apps that bitten had never seen, 2 did their main job first try.

- **Tends to work:** many Electron apps, and some native ones.
- **Doesn't yet:** many SwiftUI apps, web pages inside apps that use Apple's web
  view, video played by macOS's own players, and apps built only for Apple chips.

## Try it

You need Linux (kernel 5.11 or newer) on an Intel or AMD computer, Docker, and a
`.dmg` of an app that runs on Intel Macs.

```
git clone https://github.com/GhouI/bitten
cd bitten
docker build -t bitten .
docker run --rm -it -p 127.0.0.1:7681:7681 -v /path/to/App.dmg:/dmg/app.dmg:ro bitten run
```

Then open http://localhost:7681. The first build downloads a Swift compiler and
takes a while. Keep `127.0.0.1:` in `-p`: it keeps other machines on your
network away from the app.

You can also [run it without Docker](docs/GUIDE.md#running-without-docker).

## How it works

bitten loads the Mac program into an ordinary Linux process, and your processor
runs its code directly. When the program asks macOS for something, bitten
answers with its own code, built on Linux. It draws the app's windows and shows
them in your browser. [ARCHITECTURE.md](docs/ARCHITECTURE.md) has the details.

## Good to know

- It does not replace a last check on a real Mac. Fonts and other details differ.
- bitten is not a sandbox. Run apps you don't trust in Docker, not directly on
  your computer.
- bitten does not include macOS, Apple's SDK or any app. You bring your own app,
  and need the right to run it.

## More

[Guide](docs/GUIDE.md) · [Architecture](docs/ARCHITECTURE.md) · [Roadmap](docs/ROADMAP.md)

**An app fails?** [Open an issue](https://github.com/GhouI/bitten/issues) with
its name, version and download link, what you did, and what the terminal
printed. Add the last lines of this too:

```
docker run --rm -v /path/to/App.dmg:/dmg/app.dmg:ro bitten check
```

## Licence

MIT, see [LICENSE](LICENSE). Some files carry notices of their own.
