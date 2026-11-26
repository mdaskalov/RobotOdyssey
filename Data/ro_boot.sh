#!/bin/sh
# Builds ro_boot.swift with the packages and boots a program disk headless
# on Apple2Kit's Disk II (a .woz with its bits and copy protection), the boot
# ROM's and the monitor's entries as hooks.
# Usage: ./ro_boot.sh DISK OUTDIR SECONDS [EVENT...]   (paths absolute or from Data/)
#   EVENT  T:KEY        a key at T seconds: ret esc sp left right up down, or a character
#          T:dump:NAME  OUTDIR/NAME.bin (64K), .lc (language card 16K), .png (the screen)
#          pcXXXX:NAME  the same where PC first reaches $XXXX
# Prints the times of the events, every JSR target with its count, the text screen.
# Example (v2.0 side A to Level 1):
#   ./ro_boot.sh ../RobotOdyssey/Resources/diskA.woz /tmp/v20 100 pc4000:loader 41:ret 50:ret 99:dump:level1
set -e
cd "$(dirname "$0")"
OUT="${TMPDIR:-/tmp}/ro_boot"
. ./packages.sh
swiftc -O -wmo -parse-as-library $PACKAGES -o "$OUT" ro_boot.swift
DISK="$1"; shift
mkdir -p "$1"
SECTORS="${TMPDIR:-/tmp}/ro_boot_sectors.dsk"
case "$DISK" in
    *.woz|*.WOZ) python3 ro_woz.py "$DISK" "$SECTORS" >/dev/null ;;
    *) cp "$DISK" "$SECTORS" ;;
esac
"$OUT" "$DISK" "$SECTORS" "$@"
