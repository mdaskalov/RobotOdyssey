#!/bin/sh
# Builds loader_check.swift with the app's sources and runs it.
# Usage: ./loader_check.sh [--png DIR] SIDE_A.dsk SIDE_B.dsk
set -e
cd "$(dirname "$0")"
APP=../RobotOdyssey
OUT="${TMPDIR:-/tmp}/loader_check"
. ./packages.sh
swiftc -O -wmo -parse-as-library $PACKAGES -o "$OUT" loader_check.swift \
    $APP/Engine/*.swift $APP/Natives/*.swift $APP/Symbols/*.swift \
    $APP/Model/DiskImage.swift $APP/Model/GameCatalog.swift $APP/Model/World.swift $APP/Model/Robot.swift $APP/Model/WorldBuilder.swift $APP/Model/WorldBuilder20.swift $APP/Model/Chip.swift
"$OUT" "$@"
