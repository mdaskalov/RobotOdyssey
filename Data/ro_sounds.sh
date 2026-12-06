#!/bin/sh
# Builds ro_sounds.swift with the app's engine sources and runs it.
# Usage: ./ro_sounds.sh [--wav DIR] DISK.dsk...   (program sides A and B)
set -e
cd "$(dirname "$0")"
APP=../RobotOdyssey
OUT="${TMPDIR:-/tmp}/ro_sounds"
. ./packages.sh
swiftc -O -wmo -parse-as-library $PACKAGES -o "$OUT" ro_sounds.swift \
    $APP/Engine/*.swift $APP/Natives/*.swift $APP/Symbols/*.swift \
    $APP/Model/DiskImage.swift $APP/Model/GameCatalog.swift $APP/Model/World.swift $APP/Model/Robot.swift $APP/Model/WorldBuilder.swift $APP/Model/WorldBuilder20.swift $APP/Model/Chip.swift
"$OUT" "$@"
