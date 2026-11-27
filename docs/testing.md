# Testing Tinta without a Kobo

The tests run the real KOReader, with no window, at the Libra Colour's resolution, on any Linux machine you can reach over ssh. A Raspberry Pi works well. Each test is a Lua script that taps, drags and checks, and saves screenshots.

## One-time setup on the Linux machine

```sh
mkdir -p ~/tinta-emu/{dl,kr,tests,shots,books}
cd ~/tinta-emu/dl
# pick the build for the machine's processor; this one is for 64-bit ARM
curl -LO https://github.com/koreader/koreader/releases/download/v2026.03/koreader-linux-arm64-v2026.03.tar.xz
tar -xJf koreader-linux-arm64-v2026.03.tar.xz -C ../kr
mkdir -p ../kr/lib/koreader/patches
```

It needs SDL installed (`libsdl3` or `libsdl2`, whichever that KOReader build uses). Put a handful of EPUB files you own in `~/tinta-emu/books`.

If your paths differ from `/home/pi/tinta-emu`, set `TINTA_BASE` when running, and adjust the few paths written inside the test scripts.

## Running

From this repository, on your own computer:

```sh
export TINTA_HOST=pi@raspberrypi.local

emu/run.sh t-seed.lua      # once: opens each book so Home has history
emu/run.sh t-drag.lua      # edge drags in a book, the browser and Home
emu/run.sh t-book.lua      # the book menu: tabs, sliders, pickers, font previewer
emu/run.sh t-ui.lua        # settings, power button, toasts, light sliders
emu/run.sh t-skin.lua      # Library, Files, Contents, Book map, highlights, dictionary, questions
emu/run.sh t-sync.lua      # the first-save offer, against a pretend sync server
emu/run.sh t-rotate.lua    # rotation from every Tinta screen, and the tile
emu/run.sh t-sleep.lua     # the sleep screen picker and image chooser
emu/run.sh t-notes.lua     # notes sync, against a local copy of the notes service (see below)
emu/run.sh t-clips.lua     # highlights to and from CrossPoint clippings, same service
```

Each prints `PASS` / `FAIL` lines and a `RESULT` line, and copies screenshots to `emu/shots/`.

Several tests tap things by the text they show, including chapter titles from the book they were written against. With your own books, expect to change those titles.

`t-notes.lua` and `t-clips.lua` talk to the real notes service, running on the test machine with logins switched off and an empty folder. Start it there before each run:

```sh
rm -rf /tmp/tinta-notes-test
TINTA_NOTES_PORT=17299 TINTA_NOTES_AUTH=off TINTA_NOTES_DIR=/tmp/tinta-notes-test \
  python3 server/tinta_notes.py &
```

The service has its own tests, which need nothing but Python. They include a stand-in for a CrossPoint reader that follows the firmware's sync steps and refuses the answers the firmware would refuse:

```sh
python3 server/test_tinta_notes.py
```

`t-clips.lua` makes its clippings from the open book's own text. To try clippings taken from a real CrossPoint reader, put them in `clips-extra.json` next to the test scripts on the test machine; the format is described at the top of `t-clips.lua`.

## How it works

`emu/2-tinta-test.lua` is a KOReader user patch. `run.sh` copies it into the emulator's `patches/` folder, where KOReader loads it at start. It runs the script named by `TINTA_TEST` and gives it a small toolkit, `T`:

| | |
| --- | --- |
| `T.step(fn)` | run `fn`, then let the screen repaint |
| `T.wait(seconds)` | let time pass |
| `T.shot(name)` | save a screenshot |
| `T.tap(x, y)` | a tap |
| `T.drag(x0, y0, x1, y1, ms)` | a real finger drag, fed through KOReader's gesture detector |
| `T.fingerDown(x, y)` / `T.fingerUp(x, y)` | a long press, then a move and lift |
| `T.tapText("Label")` | tap the Tinta control that shows this text |
| `T.tapIcon("plus", n)` | tap the nth Tinta control showing this icon |
| `T.tapKO("Label")` | tap one of KOReader's own dialog buttons |

## What the emulator cannot tell you

It has no power key, no motion sensor and no e-ink, and its light uses a different native range from a Kobo's. The tests stand in for those. Treat anything involving the power button, auto-rotate, refresh behaviour or how greys look as unverified until it has run on a real device.
