# Notes for AI coding agents

This file is for a model that has been asked to install, change or debug Tinta. Read it before touching a user's device.

## Installing on a user's Kobo

The Kobo mounts as a USB drive (on macOS at `/Volumes/KOBOeReader`). KOReader lives in `.adds/koreader/`.

1. Check KOReader is there and which version: `cat <mount>/.adds/koreader/git-rev`. Tinta was built against `v2026.03`. On another version, tell the user it is untested before going on.
2. Copy the plugin, without macOS metadata files:
   ```sh
   COPYFILE_DISABLE=1 rsync -rt --delete --exclude '.DS_Store' --exclude '._*' \
     tinta.koplugin/ <mount>/.adds/koreader/plugins/tinta.koplugin/
   ```
3. Optional, and **ask the user first**, because these change their KOReader settings. Back up `settings.reader.lua` before editing it.
   - `["start_with"] = "filemanager"` so Tinta's Home shows at start.
   - Disable a conflicting interface plugin (for example SimpleUI) by adding it to `["plugins_disabled"]`.
   - The file is a Lua table. After editing, check it still loads: `luajit -e 'dofile("settings.reader.lua")'`.
4. `sync`, then have the user eject and start KOReader.

To remove: delete the plugin folder. Do not delete the user's `settings.reader.lua`.

If something goes wrong on the device, `.adds/koreader/crash.log` is the log. Tinta's errors are written there with the prefix `Tinta:`.

## Do not

- Do not edit KOReader's own files (`frontend/`, other plugins). Tinta changes KOReader's behaviour only at runtime, from inside the plugin, so that deleting the plugin undoes everything.
- Do not touch `.adds/koreader/data/KoboUSBMS.tar.gz`. It holds the program that draws the USB storage screens. A fault there can power the device off during a USB session, and it cannot be tested off the device.
- Do not claim something works on the device because it passed in the emulator. Say which it was.

## Layout

```
tinta.koplugin/
  main.lua          wiring only: edge swipes, the tap for the book menu, hooks, Home at start
  tinta/
    ui.lua          sizes (design pixels), fonts, colours, icons, small widgets, error guards
    app.lua         which Tinta screens are open; moving between them
    store.lua       Tinta's own settings (settings/tinta.lua)
    actions.lua     running KOReader actions from Tinta's screens
    data.lua        books, covers, library scan, folder listing, small device facts
    edges.lua       recognising drags from the top and bottom edges
    sheet.lua       Sheet (top / bottom panel), Picker, SheetBox
    listscreen.lua  full-screen list of rows; base for Settings, Files, Contents, Book map
    slider.lua      "pill" and "line" sliders
    cover.lua       a cropped book cover
    home.lua  panel.lua  bookmenu.lua  fontpicker.lua  library.lua  files.lua
    contents.lua  bookmap.lua  highlights.lua  bookactions.lua
    settings.lua  transfer.lua  power.lua  sync.lua  toast.lua
    notesync.lua    highlights, notes and bookmarks to and from the Tinta notes service
    clipsync.lua    highlights to and from CrossPoint readers' "clippings" (first step of a notes sync)
    bookopts.lua    reads and sets KOReader's own text / layout options
    skin.lua        Tinta's look for KOReader's own screens, and the hooks that swap screens
  fonts/  icons/
emu/                test scripts and the emulator driver
server/             Tinta notes: the optional add-on for a self-hosted sync server (one Python file)
docs/testing.md     how to run them
```

Sizes are written in "design pixels": the design is 632 wide, and `ui.S(n)` scales to the real screen. Never hard-code device pixels.

## Rules this code follows

- **Tinta must not crash KOReader.** Callbacks go through `ui.try`, and screens are wrapped with `ui.guardPaint` so a drawing error closes the screen instead. Home leaves a marker (`home_starting`) so that a crash at start is skipped on the next run. Keep new code inside these guards.
- **Drive KOReader, don't copy it.** Settings go through KOReader's own option definitions and events (`bookopts.lua`), actions through its Dispatcher (`actions.lua`). Tinta keeps no second copy of a KOReader setting.
- **Hide what the device lacks.** Check `Device:hasFrontlight()`, `hasNaturalLight()`, `hasGSensor()`, `hasKeys()`, `hasWifiToggle()` and friends.
- **E-ink first.** No animation, no shadows, pages instead of scrolling, soft grey fills instead of outlines, a full refresh when a menu opens or closes.

## KOReader behaviours that are easy to get wrong

These each cost a failed attempt. They hold for v2026.03.

- **Events go to the top widget only.** `UIManager:sendEvent` reaches the top of the stack. When a Tinta screen is on top, actions and the motion sensor's `SetRotationMode` never reach the reader or file browser unless Tinta passes them on (`actions.towardBase`, `onSetRotationMode` in the screens).
- **A drag is not a swipe.** A finger produces `touch`, a stream of `pan`, then `swipe` (fast) or `pan_release` (slow). The reader opens its menus on the first `pan`, so claiming only `swipe` loses the race. See `edges.lua`.
- **Menu swipe zones are larger than the top eighth.** There is a second, taller zone in the middle half of the screen, down to one fifth of the height (`DTAP_ZONE_MENU_EXT`, `DTAP_ZONE_CONFIG_EXT`).
- **In the file browser, menu zones belong to the menu module**, not the FileManager. Register touch zones on `self.ui.menu` there, or `overrides` does nothing. In the reader they are on `self.ui`.
- **Warmth is always 0-100** in the public power API. `powerd.fl_warmth_max` is the device's native range (10 on the Libra Colour) and must not be used as the slider's range.
- **Auto-rotate has two switches:** `input_ignore_gsensor` and `input_lock_gsensor`. With the lock on, only upside-down flips happen.
- **Blitbuffer colours:** never compare them with `==` (their `__eq` raises against nil). Use `rawequal`.
- **`VerticalGroup` caches its layout** on the first `getSize()`. If you add children afterwards, call `resetLayout()`.
- **Fonts:** `Font:getFace(name, size)` scales `size` by the screen; `ui.face` undoes that to get an exact pixel size. A font outside KOReader's font folder is addressed relative to it (`../plugins/...`).
- **The dictionary window asks plugins for button changes** through the `DictButtonsReady` event; that is where Tinta re-arranges them.
- **Highlight colour and style** are applied inside functions that first show a dialog. Tinta answers that dialog itself (see `applyColor` in `highlights.lua`) so KOReader's code still does the change.

## Notes sync

`notesync.lua` sends the open book's annotations to `<sync server>/tinta/notes/<book id>` and makes the local list match the merged answer. The service is `server/tinta_notes.py`; `server/README.md` has the install steps. Installing it changes the user's server (a systemd service and a web server route): **ask first**, back up the web server config, and check it (`nginx -t`) before reloading. Do not touch the sync server itself.

A note's id is its creation time, and never changes; `datetime_updated` decides which copy is newer. The ids a device had at its last sync are kept in the book's own settings (`tinta_synced_notes`), which is how a local deletion is told apart from a note that is new on the server.

`clipsync.lua` runs first in every notes sync of an EPUB. It reads the book's clippings from `<sync server>/api/v1/clippings/<book id>` (the CrossPoint Sync protocol, version 2, served by the same add-on), turns each new one into a KOReader highlight by searching for its text (`clipsync.locate`), and uploads local highlights as clippings. A highlight's clipping id is kept in the annotation as `tinta_clip`. KOReader's text search does not match across a change of inline style, which is why `locate` has a second strategy; a match is only accepted when the text between the two points reads the same as the clipping. For a highlight going up, `clipsync.offsets` computes `start_offset` / `end_offset`: CrossPoint counts every character of text inside `<body>` of the chapter's own file, exactly as written there (white space between tags included, `\r\n` as one character, `head`/`style`/`script`/`title`/`rp` left out), so Tinta reads that file from the EPUB and finds the words in it. This was checked against the numbers a real reader stored. Never send a non-zero `layout_signature` or guessed offsets: the reader paints whatever falls between them.

## Testing without a device

Read [docs/testing.md](docs/testing.md). In short: the tests run the real KOReader, headless, at 1264 x 1680, and drive it with real touch sequences (`T.drag`, `T.fingerDown`), not ready-made gesture events. Use `T.drag` for anything about swipes; a hand-built `swipe` event will pass where a real finger fails.

The emulator has no power key, no motion sensor, no e-ink and a 0-100 native light. Tests fake those (`FAKE_POWER`, `Device.hasGSensor`, `powerd.fl_warmth_max`). Anything that depends on them is unverified until it runs on hardware; say so.

## Style

Plain Lua, KOReader's widget toolkit, no dependencies. Comments explain why, not what. User-facing text is short, concrete English with no jargon.
