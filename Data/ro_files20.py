#!/usr/bin/env python3
"""v2.0's loader: its file table and every LOAD_FILES call.

Usage:
  ro_files20.py SIDE_A(.woz/.dsk)

v2.0's loader (blocks 48-56 of side A at $4000-$51FF, loaded by boot stage
2 at $5FBB) loads files by 512-byte ProDOS blocks through a ProDOS Disk II
driver ($52C8; zero page $42 command, $43 unit, $44/$45 buffer, $46/$47
block).  LOAD_FILES ($4B03) is called with inline bytes: `JSR $4B03 / count /
command (1 read, 2 write, 3 format) / count × file entry address`.  A file
entry is 6 bytes: first block, load address, length.  Prints each call
with its files, then the world dispatches: the world scripts by index
($45BD/$45C7, X = the menu's choice + 4, 0 = Robotropolis' title and level
1) and the next-level scripts ($40AB/$40B0, X = NEXT_LEVEL).
"""
import sys

from ro_disk import Disk

LOADER_BLOCK, LOADER_ADDRESS, LOADER_LENGTH = 48, 0x4000, 0x1200
LOAD_FILES = 0x4B03


def loader(disk):
    mem = bytearray(0x10000)
    mem[LOADER_ADDRESS:LOADER_ADDRESS + LOADER_LENGTH] = disk.read_blocks(LOADER_BLOCK, LOADER_LENGTH)
    return mem


def word(mem, a):
    return mem[a] | mem[a + 1] << 8


def load_calls(mem):
    """[(address, command, [(entry, block, address, length)])]"""
    calls = []
    for a in range(LOADER_ADDRESS, LOADER_ADDRESS + LOADER_LENGTH - 3):
        if mem[a] == 0x20 and word(mem, a + 1) == LOAD_FILES:
            n, command = mem[a + 3], mem[a + 4]
            entries = [word(mem, a + 5 + 2 * i) for i in range(n)]
            calls.append((a, command, [(e, word(mem, e), word(mem, e + 2), word(mem, e + 4)) for e in entries]))
    return calls


def main(args):
    if len(args) != 1:
        print(__doc__)
        return 2
    mem = loader(Disk(args[0]))
    commands = {1: "read", 2: "write", 3: "format"}
    for a, command, files in load_calls(mem):
        print(f"${a:04X} {commands.get(command & 3, command)}{' (+$40)' if command & 0x40 else ''}")
        for e, block, address, length in files:
            print(f"    ${e:04X}  block {block:3}  ${address:04X}-${address + length - 1:04X}  (${length:04X})")
    print("world scripts by index (X = menu choice + 4):")
    for x in range(4, 14):
        print(f"    {x:2}: ${mem[0x45C7 + x] << 8 | mem[0x45BD + x]:04X}")
    print("next-level scripts by NEXT_LEVEL:")
    for x in range(1, 6):
        print(f"    {x:2}: ${mem[0x40B0 + x] << 8 | mem[0x40AB + x]:04X}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
