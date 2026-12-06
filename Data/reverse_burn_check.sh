#!/bin/sh
# Builds reverse_burn_check.swift with the app's sources and runs it.
# Usage: ./reverse_burn_check.sh [--png DIR] SIDE_A.dsk SIDE_B.dsk SIDE_C.dsk   (v2.0)
set -e
cd "$(dirname "$0")"
APP=../RobotOdyssey
OUT="${TMPDIR:-/tmp}/reverse_burn_check"
. ./packages.sh
swiftc -O -wmo -parse-as-library $PACKAGES -o "$OUT" reverse_burn_check.swift \
    $APP/Engine/*.swift $APP/Natives/*.swift $APP/Symbols/*.swift \
    $APP/Model/DiskImage.swift $APP/Model/GameCatalog.swift $APP/Model/World.swift $APP/Model/Robot.swift $APP/Model/WorldBuilder.swift $APP/Model/WorldBuilder20.swift $APP/Model/Chip.swift
"$OUT" "$@"
