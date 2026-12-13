#!/bin/sh
# Builds wire_ends.swift (Release, -O) with the app's sources and runs it.
set -e
cd "$(dirname "$0")"
APP=../RobotOdyssey
OUT="${ROOM_BENCH_OUT:-${TMPDIR:-/tmp}/wire_ends}"
. ./packages.sh
swiftc -O -wmo -parse-as-library $PACKAGES -o "$OUT" wire_ends.swift \
    $APP/Engine/*.swift $APP/Natives/*.swift $APP/Symbols/*.swift \
    $APP/Model/DiskPages.swift $APP/Model/GameCatalog.swift $APP/Model/World.swift $APP/Model/Robot.swift $APP/Model/WorldBuilder.swift $APP/Model/WorldBuilder20.swift $APP/Model/Chip.swift
"$OUT" "$@"
