#!/bin/sh
# Builds loader_check20.swift with the app's sources and runs it.
# Usage: ./loader_check20.sh [--png DIR] [--only SCENARIO] SIDE_A.dsk SIDE_B.dsk SIDE_C.dsk   (v2.0)
set -e
cd "$(dirname "$0")"
APP=../RobotOdyssey
OUT="${TMPDIR:-/tmp}/loader_check20"
. ./packages.sh
swiftc -O -wmo -parse-as-library $PACKAGES -o "$OUT" loader_check20.swift \
    $APP/Engine/*.swift $APP/Natives/*.swift $APP/Symbols/*.swift \
    $APP/Model/DiskImage.swift $APP/Model/GameCatalog.swift $APP/Model/World.swift $APP/Model/Robot.swift $APP/Model/WorldBuilder.swift $APP/Model/WorldBuilder20.swift $APP/Model/Chip.swift
"$OUT" "$@"
