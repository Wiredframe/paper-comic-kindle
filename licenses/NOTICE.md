# Third-party notices

## libsmb2

`app/bin/pcsmb` is statically linked against [libsmb2](https://github.com/sahlberg/libsmb2) 7.0.0
(tag `libsmb2-7.0.0`), © Ronnie Sahlberg and contributors, licensed under the GNU Lesser General
Public License 2.1 or later (see `libsmb2-LGPL-2.1.txt`). The complete source of `pcsmb` is in
`smb/pcsmb.c`; `smb/build.sh` fetches the unmodified libsmb2 source and rebuilds the binary, so you
can relink it against a modified libsmb2.

## KOReader

Paper Comic does not include KOReader. It runs on the KOReader installation already on your Kindle
(LuaJIT, MuPDF, UI toolkit), which is licensed under the GNU AGPL 3.0: https://github.com/koreader/koreader

## Icon

The speech bubble in `launcher/art/bubble.svg` and the launcher cover is
"Speech Bubble 19" by Icooon Mono (https://www.svgrepo.com/svg/478901/speech-bubble-19), public domain.
