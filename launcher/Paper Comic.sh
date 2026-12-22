#!/bin/sh
# Name: Paper Comic
# Author: Wiredframe
# Icon: /mnt/us/papercomic/app/cover.png
# DontUseFBInk
# Startet Paper Comic auf der installierten KOReader-Laufzeit: eine Kopie von
# koreader.sh, die statt reader.lua unseren Einstieg startet. Die Kopie liegt in
# /var/tmp, deshalb kopiert sich koreader.sh nicht noch einmal selbst.
KO=/mnt/us/koreader
APP=/mnt/us/papercomic/app
sed "s#^\([[:space:]]*\)\./reader\.lua \"\$@\" >>crash\.log 2>&1#\1./luajit $APP/main.lua >>$APP/../crash.log 2>\&1#" "$KO/koreader.sh" >/var/tmp/papercomic.sh
grep -q "$APP/main.lua" /var/tmp/papercomic.sh || exit 1
chmod 777 /var/tmp/papercomic.sh
export KOREADER_DIR="$KO"
nohup /var/tmp/papercomic.sh --kual >/dev/null 2>&1 &
