# Paper Comic for Kindle

<img src="launcher/art/cover.png" alt="Paper Comic" width="180" align="right">

A small, fast comic book app for jailbroken Kindles, built for the colour screen of the Kindle Colorsoft. It is a light companion to [Paper Comic Reader](https://apps.apple.com/app/paper-comic-reader/id6788421253) for iPhone, iPad and Mac. It uses the same library format and can import that app's backups, so your progress and bookmarks come along.

Paper Comic brings no runtime of its own. It runs on the KOReader that is already installed on the Kindle (LuaJIT, MuPDF, e-ink refresh, touch input), but uses none of KOReader's interface. It starts straight from the Kindle library.

> The interface is in **German**. Labels are short and the layout is simple, so it is usable without German, but there is no translation yet.

<p>
  <img src="docs/screenshots/library.png" alt="Library" width="24%">
  <img src="docs/screenshots/continue.png" alt="Continue reading" width="24%">
  <img src="docs/screenshots/bookmarks.png" alt="Bookmarks" width="24%">
  <img src="docs/screenshots/details.png" alt="Issue details" width="24%">
</p>

<sub>Library, continue reading, bookmarks and issue details, shown with made-up demo comics.</sub>

## Features

- **Library** with covers in three columns, ComicInfo metadata (series, number, title, publisher, date), progress bars, filters (never opened, started, favourites, on the Kindle), sorting (series, newest, most opened, shuffled), search by issue number or title, and a random pick
- **Continue reading**: recently opened issues, clearable
- **Bookmarks** with page previews and the story they belong to (taken from the ComicInfo summary), searchable by story title. Random marks one with a thick frame, tap it to open
- **Cloud symbol** next to the title: the issue is only on the server and will be downloaded when opened
- **Reader**: one page full screen, tap left or right to turn pages, tap the middle for a small bar with a page overview (4×4 thumbnails), jump to a page by tapping the page number, bookmark toggle, light and battery
- **Zoom**: long-press a spot to enlarge it 1.5×, rendered sharp from the original page. Swipe to move around, tap to return to the full page
- **White margins cropped automatically**: empty borders are detected per page and cut off, the rest is centred. Pages whose artwork runs to the edge stay uncut. Small detached bits at the top or bottom edge, like page numbers and running heads, are cut away too; speech balloons that break out of a panel stay. The remaining margin is adjustable (off, tight, some, more)
- **Narrow margins filled automatically**: if filling the screen crops no more than 6 % (or 10 %), the page is shown like `object-fit: cover`
- **End of issue**: offers the next issue of the same series
- **Details** per issue: cover, facts, table of contents with story codes and credits, bookmarks as thumbnails that open at their page, read/unread, favourite
- **Colour settings**: more saturation and contrast for the e-ink colour screen (only increases, never less than the original), also applied to covers and previews; full-refresh interval
- **Light**: off, on or automatic in one switch. Automatic hands over to Amazon's auto brightness on models with a light sensor (Signature Edition); off and on switch it off again, so it can't turn the light back on
- **Sleep cover**: in standby the Kindle shows the cover of the current issue, full screen
- **Samba**: browse a folder on an SMB share and download issues on demand. Wi-Fi is switched on when needed and off again afterwards
- **Backup import** from Paper Comic Reader: progress, favourites, stories, bookmarks and previews

Comics are CBZ files. Paper Comic reads `ComicInfo.xml` if present.

## Requirements

- A jailbroken Kindle with [KOReader](https://github.com/koreader/koreader) installed and scriptlet support (SH_Integration from the Universal Hotfix: `.sh` files in `documents` show up in the library)
- Tested on a Kindle Colorsoft, firmware 5.20.3, with a current KOReader. Other models with a recent KOReader should work; the layout follows the screen size

## Install

Easiest: download `paper-comic-kindle-x.y.z.zip` from [Releases](https://github.com/Wiredframe/paper-comic-kindle/releases), unzip it and copy its three folders (`papercomic`, `documents`, `comics`) to the root of the Kindle's USB drive. Step by step:

1. Connect the Kindle by USB. Close KOReader or Paper Comic first, otherwise the Kindle does not show up.
2. Copy `app/` to `/mnt/us/papercomic/app` (on the USB drive: `papercomic/app`).
3. Copy `launcher/Paper Comic.sh` to `documents/`.
4. Put your comics (`.cbz`) into `comics/` (`/mnt/us/comics`, subfolders are fine).
5. Eject, then open **Paper Comic** from the Kindle library. If the cover does not appear, restart the Kindle once.

App data (library, covers, previews, settings) lives in `/mnt/us/papercomic/data`, the log in `/mnt/us/papercomic/crash.log`. To update, replace only `papercomic/app` and `documents/Paper Comic.sh`, never the whole `papercomic` folder.

On a Mac with [libmtp](https://github.com/libmtp/libmtp), `tools/install [--import backup.zip] [issue.cbz …]` does steps 2 to 4 in one MTP session. It needs a small helper called `mtp-putdir`; set `MTP_PUTDIR` to its path.

### Samba

Settings (`•••` › Einstellungen) › Samba-Server: enter the folder as `smb://user@server/share/folder` and the password. The password is stored only on the Kindle (`data/smb-auth`). Then `•••` › „Bibliothek neu einlesen“ lists the server. Issues are downloaded when you open them and stay on the Kindle. Only when free space drops below 1 GB are the ones unread the longest removed again.

### Importing a Paper Comic Reader backup

Copy the backup ZIP to `papercomic/import/` and choose `•••` › „Backup importieren“. Issues are matched by file name. Issues that are not on the Kindle are added as Samba issues and appear once Samba is set up.

## How it works

- `launcher/Paper Comic.sh`: scriptlet that copies KOReader's `koreader.sh` to `/var/tmp`, replaces the call to `reader.lua` with `app/main.lua` and starts it
- `app/main.lua`: entry point instead of KOReader's `reader.lua`
- `app/pc/library.lua`: entries in the backup format of Paper Comic Reader (`library.json`)
- `app/pc/sources.lua`: sources with one interface: local folder and Samba (download into `data/cache`)
- `app/pc/pages.lua`: pages via MuPDF (random access, scaling, white-margin detection, optional cover-fit)
- `app/pc/ui/`: library, reader, page overview, details, settings, download, sleep cover
- `app/bin/pcsmb`: tiny static ARM program on [libsmb2](https://github.com/sahlberg/libsmb2) for listing and downloading (`smb/pcsmb.c`, build with `smb/build.sh`, needs `cmake` and `zig`)

Code comments and the interface are German.

## Development

- `tools/run-mac` runs the app in the macOS build of KOReader as an emulator at Colorsoft resolution (1264×1680, 300 dpi). Put the KOReader nightly for macOS into `vendor/macos/KOReader.app` and test comics into `dev/comics`
- Scripted and headless: `PC_HEADLESS=1 PC_SCRIPT="wait 2; tap 0.5 0.96; wait 1; shot /tmp/a.png; quit" tools/run-mac` (see `app/pc/devscript.lua`)
- Samba in the emulator: `PC_SMB_BIN=$PWD/smb/build-mac/pcsmb`

## License

[GNU AGPL 3.0](LICENSE), like KOReader, on which it runs. `pcsmb` links libsmb2 under the LGPL 2.1; see [licenses/NOTICE.md](licenses/NOTICE.md).

Paper Comic is not affiliated with Amazon or KOReader. No comics are included.
