#!/bin/sh
# Builds room_bench.swift (Release, -O) with the app's sources and runs it.
# Usage: ./room_bench.sh SIDE_A.dsk SIDE_B.dsk [frames=N] [world=ID] [room=HEX] [no-smooth] [playing]
# APPLE2KIT_PACKAGE=<kit copy> builds against another working copy of the kit.
set -e
cd "$(dirname "$0")"
APP=../RobotOdyssey
OUT="${ROOM_BENCH_OUT:-${TMPDIR:-/tmp}/room_bench}"
. ./packages.sh
swiftc -O -wmo -parse-as-library $PACKAGES -o "$OUT" room_bench.swift \
    $APP/Engine/*.swift $APP/Natives/*.swift $APP/Symbols/*.swift \
    $APP/Model/DiskImage.swift $APP/Model/GameCatalog.swift $APP/Model/World.swift $APP/Model/Robot.swift $APP/Model/WorldBuilder.swift $APP/Model/WorldBuilder20.swift $APP/Model/Chip.swift
"$OUT" "$@"
