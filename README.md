# Tinta

A simpler interface for [KOReader](https://github.com/koreader/koreader) on the **Kobo Libra Colour**.

KOReader can do almost anything, and its menus show it. Tinta is a plugin that puts a calmer layer on top: one Home screen, one menu per book, settings as plain rows, and soft, borderless shapes that suit e-ink. It borrows its structure from [CrossPoint Reader](https://github.com/crosspoint-reader/crosspoint-reader) and [CrossInk](https://github.com/uxjulia/CrossInk), scaled up for a 7-inch touch screen.

Tinta does not replace KOReader or change its files. Every control drives KOReader's own settings, so nothing is lost and you can remove Tinta by deleting one folder.

![Settings](docs/screenshots/settings.png) ![A picker](docs/screenshots/picker.png)

## Status

This was built and tested for one device: a Kobo Libra Colour running KOReader v2026.03.

- Almost all testing was done in a headless KOReader emulator at the Libra Colour's resolution (about 245 automated checks, see [docs/testing.md](docs/testing.md)).
- On the real device, Home, the quick panel, the book menu and the settings have been used, but not every feature has been confirmed there. The power-button actions, auto-rotate, the sync prompt and notes sync in particular were only tested with stand-ins or in the emulator.
- Other devices are untested. Tinta hides what a device lacks (light, warmth, Wi-Fi, buttons, motion sensor), but the layout assumes a 3:4 touch screen.

Use it knowing that. Keep a backup of `settings.reader.lua` before you start.

## What you get

| | |
| --- | --- |
| **Home** | The book you're reading, five recent books, and rows for Library, Files, Reading stats, Transfer & sync and Settings. Opens when KOReader starts and when a book closes. |
| **Quick panel** | Swipe down from the top. Brightness and warmth sliders, and tiles for Home, Wi-Fi, dark mode, auto-rotate, rotate, refresh, sync and settings. |
| **Book menu** | Swipe up from the bottom, or tap the middle of the page. Tabs for Navigate, Font, Layout, Notes and Book. Font and layout changes apply to the page as you make them. Every slider has minus and plus buttons for exact steps. |
| **Font previewer** | Every typeface drawn in its own letters, with a passage from your current page as the preview. |
| **Library** | Covers in a grid, sorted by Recent, Title or Author, with progress under each. Hold a cover for more. |
| **Files** | Folders first, then books. |
| **Contents and Book map** | Chapters as a list; the map shows each chapter as a bar sized to its length, filled where you've read. |
| **Highlights** | Selecting text opens a sheet of actions. Tapping a highlight lets you change its colour and style in place, add a note, move its ends or delete it. |
| **Notes sync** | Highlights, notes and bookmarks follow you between devices, through your own KOReader sync server. Highlights are also shared with readers running CrossPoint firmware (Xteink, BOOX Picco), where they are called clippings. Needs a small add-on on that server: see [server/](server/README.md). |
| **Power button** | Choose what a tap, a double tap and a hold each do. |
| **Sleep screen** | Choose the cover, an image, a random image from a folder, or your reading progress. |
| **Messages** | One toast at the top instead of boxes stacking mid-screen. Questions are bottom sheets. |
| **KOReader's other screens** | The dictionary, classic menus and dialogs pick up Tinta's typeface, rounded windows and soft buttons. One switch turns this off. |

## Install

1. Install [KOReader](https://github.com/koreader/koreader/wiki/Installation-on-Kobo-devices) on your Kobo if you haven't. Tinta was built against **v2026.03**.
2. Connect the Kobo to a computer by USB.
3. Download `tinta.koplugin-vX.Y.Z.zip` from the [latest release](https://github.com/adrojodev/tinta-koreader/releases/latest), unzip it, and copy the `tinta.koplugin` folder into `.adds/koreader/plugins/` on the Kobo. (`.adds` is hidden; on macOS press Cmd+Shift+. in Finder to show it.)
4. Eject the Kobo and start KOReader.

Two optional steps make Tinta the first thing you see:

- In KOReader's menu, set **Start with** to the file browser. Tinta's Home appears on top of it.
- If you use another interface plugin such as SimpleUI, switch it off in **Tools › More tools › Plugin management**. Two home screens will fight.

## Remove

Delete `.adds/koreader/plugins/tinta.koplugin` and restart KOReader. Tinta's own settings live in `.adds/koreader/settings/tinta.lua`; delete that too if you like. KOReader's settings are untouched, apart from the ones you changed through Tinta (font size, sleep screen and so on), which are KOReader's own.

## Getting around

- **Top edge, swipe down:** quick panel.
- **Bottom edge, swipe up (in a book):** book menu.
- **Tap the middle of a page:** book menu. Left and right still turn pages. There's a switch for this in Tinta's Settings.
- **Left and right edges:** whatever you set in KOReader's gestures (brightness and warmth by default).
- **Top corners:** KOReader's own menu, unless you switch that off in Tinta's Settings.
- **Home:** the Home tile in the quick panel, or the Home button in the book menu.

KOReader's menus stay reachable: there is a "KOReader menu" button in the quick panel and rows for it in the book menu and in Settings.

## Syncing highlights and notes

KOReader's progress sync only carries your reading position. Tinta can carry the book's highlights, notes and bookmarks too, if you run your own sync server and add the small service in [server/](server/README.md) to it. The public KOReader server cannot store them.

Once the server has it, there is nothing to set up on the Kobo: Tinta uses the progress sync login.

- **Sync now** (quick panel) syncs your position and then the notes.
- **Sync notes** in the book menu's Notes tab syncs only the notes, and always tells you how it went.

### With a CrossPoint reader

Readers running [CrossPoint](https://github.com/crosspoint-reader/crosspoint-reader) firmware keep highlights as "clippings" and can sync them. The same server add-on speaks that part of their protocol, and Tinta translates between the two kinds of highlight:

- A clipping made on the CrossPoint reader becomes a real highlight in KOReader, on the same words. Tinta finds it by its text, in the chapter the clipping names.
- A highlight made in KOReader becomes a clipping on the CrossPoint reader: listed under Clippings and painted on the page. Tinta works out where the text sits in the chapter file the way CrossPoint counts it. CrossPoint has one highlight style, so colours and notes stay on the KOReader side. If Tinta cannot find the text in the chapter file, the clipping is still listed but not painted.
- Deleting on either side deletes on the other.

On the CrossPoint reader, in **Settings › CrossPoint Sync**, point it at your sync server with the same login, set document matching to **Binary** (KOReader's default), and turn **Sync Clippings** on. Clippings then sync with that reader's manual progress sync. Only EPUBs, and only the same file on both.

Each book is synced when you ask, while it is open. A note changed on two devices keeps the most recent change; a note deleted on one device is deleted on the others at their next sync. The book must be the same file on each device, as with progress sync.

## Known limits

- **USB storage screens** are drawn by a separate program that runs after KOReader exits. Tinta cannot restyle them.
- **Note editor, on-screen keyboard, Wikipedia results, reading statistics and search results** are KOReader's own, restyled but not redesigned.
- **Page-turn buttons:** only swapping the two is offered. Hold and both-together actions are not built.
- **Alignment and hyphenation** are still in KOReader's menu.
- **Library** has no Series or Collections tabs.
- **Notes sync** runs when you ask, not on its own, and relies on each device's clock to tell which change is newer.
- **English only.**

## For AI coding agents

See [AGENTS.md](AGENTS.md): how to install this on a user's device, how the code is laid out, how to test without a device, and the KOReader behaviours that are easy to get wrong.

## Credits and licence

- Built on [KOReader](https://github.com/koreader/koreader). Tinta is licensed under the **AGPL-3.0**, the same as KOReader. See [LICENSE](LICENSE).
- Design inspired by [CrossPoint Reader](https://github.com/crosspoint-reader/crosspoint-reader) and [CrossInk](https://github.com/uxjulia/CrossInk).
- Typeface: [DM Sans](https://github.com/googlefonts/dm-fonts), SIL Open Font License (see `tinta.koplugin/fonts/OFL.txt`).
- Icons: drawn in the style of, and partly adapted from, [Lucide](https://lucide.dev) (ISC licence).
- Designed and written with Claude Code, directed by the device's owner.
