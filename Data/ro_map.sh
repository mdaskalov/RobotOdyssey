#!/bin/sh
# Builds ro_map.swift with the app's world sources and runs it.
# Usage: ./ro_map.sh DISK.dsk...   (program sides A and B)
set -e
cd "$(dirname "$0")"
APP=../RobotOdyssey
OUT="${TMPDIR:-/tmp}/ro_map"
. ./packages.sh
swiftc -O -wmo -parse-as-library $PACKAGES -o "$OUT" ro_map.swift \
    $APP/Engine/*.swift $APP/Natives/*.swift $APP/Symbols/*.swift \
    $APP/Model/DiskImage.swift $APP/Model/GameCatalog.swift $APP/Model/World.swift $APP/Model/Robot.swift $APP/Model/WorldBuilder.swift $APP/Model/WorldBuilder20.swift $APP/Model/Chip.swift $APP/Model/WorldMap.swift
"$OUT" "$@"
