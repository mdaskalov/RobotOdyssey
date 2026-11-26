#!/usr/bin/env python3
"""Robot Odyssey (Apple II) disk access.

The game does not use DOS 3.3; its own loader reads whole tracks.  Within a
track, consecutive memory pages come from these .dsk (DOS-order) sectors:
"""
from pathlib import Path

# .dsk sector holding the k-th page of a track, as read by the game's loader
TRACK_PAGE_ORDER = [0x0, 0x6, 0x5, 0x4, 0x3, 0x2, 0x1, 0xF, 0xE, 0xD, 0xC, 0xB, 0xA, 0x9, 0x8, 0x7]
DSK_TO_PAGE = {s: k for k, s in enumerate(TRACK_PAGE_ORDER)}
DISK_SIZE = 35 * 16 * 256


# v2.0 reads 512-byte ProDOS blocks: block k of a track is the physical
# sectors PRODOS_BLOCK_SECTORS[k] (Docs/DiskLayout.md, *Version 2.0*)
PRODOS_BLOCK_SECTORS = [(0x0, 0x2), (0x4, 0x6), (0x8, 0xA), (0xC, 0xE), (0x1, 0x3), (0x5, 0x7), (0x9, 0xB), (0xD, 0xF)]
# physical sector -> sector in a DOS-order .dsk
DOS_ORDER = [0x0, 0x7, 0xE, 0x6, 0xD, 0x5, 0xC, 0x4, 0xB, 0x3, 0xA, 0x2, 0x9, 0x1, 0x8, 0xF]


class Disk:
    """A .dsk (DOS order), or a .woz decoded into one (ro_woz.py)."""
    def __init__(self, path):
        self.path = Path(path)
        self.data = self.path.read_bytes()
        if self.data[:3] == b"WOZ":
            from ro_woz import woz_to_dsk
            self.data = woz_to_dsk(self.data)[0]
        if len(self.data) != DISK_SIZE:
            raise ValueError(f"{path}: not a 140K .dsk image")

    def linear(self, n):
        """256-byte page number n in game (loader) order: track n//16, page n%16."""
        t, k = divmod(n, 16)
        off = t * 4096 + TRACK_PAGE_ORDER[k] * 256
        return self.data[off:off + 256]

    def read(self, first, count):
        return b"".join(self.linear(first + i) for i in range(count))

    def physical(self, track, sector):
        """Physical sector `sector` of `track`."""
        off = track * 4096 + DOS_ORDER[sector] * 256
        return self.data[off:off + 256]

    def block(self, n):
        """512-byte ProDOS block n (v2.0's loader)."""
        t, k = divmod(n, 8)
        return b"".join(self.physical(t, s) for s in PRODOS_BLOCK_SECTORS[k])

    def read_blocks(self, first, length):
        """`length` bytes from block `first` on, as v2.0's LOAD_FILES loads a file."""
        out = b""
        while len(out) < length:
            out += self.block(first)
            first += 1
        return out[:length]

    def image(self):
        """Whole disk rearranged into loader order (560 pages)."""
        return self.read(0, 560)


def dsk_to_linear(track, sector):
    return track * 16 + DSK_TO_PAGE[sector]
