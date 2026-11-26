#!/usr/bin/env python3
"""A .woz disk image (WOZ 1 or 2) as a 140K .dsk (DOS 3.3 sector order).

Usage:
  ro_woz.py IN.woz OUT.dsk     decode every 16-sector track; prints sectors not found

Each track's bits are read into nibbles as the Disk II's latch does (a new
nibble starts at the next 1 bit), twice round so a field across the track's
end is found; then each address field (D5 AA 96, 4-and-4) of the track and
the data field (D5 AA AD, 6-and-2) after it.  Timing (bit slips) is lost: the
v2.0 copy protection's E7 sector decodes, but its check would fail on the
.dsk (Docs/CopyProtection.md, *Version 2.0*).  The v2.0 sides decode
completely; the 2002 Ro1v20a/b/c.dsk dumps differ from them only in the
crack's 4/1/1 bytes.

As a module: `woz_to_dsk(data) -> (bytes, missing)`.
"""
import struct
import sys

# physical sector -> sector in a DOS-order .dsk
DOS_ORDER = [0x0, 0x7, 0xE, 0x6, 0xD, 0x5, 0xC, 0x4, 0xB, 0x3, 0xA, 0x2, 0x9, 0x1, 0x8, 0xF]
WRITE_TABLE = [
    0x96, 0x97, 0x9A, 0x9B, 0x9D, 0x9E, 0x9F, 0xA6, 0xA7, 0xAB, 0xAC, 0xAD, 0xAE, 0xAF, 0xB2, 0xB3,
    0xB4, 0xB5, 0xB6, 0xB7, 0xB9, 0xBA, 0xBB, 0xBC, 0xBD, 0xBE, 0xBF, 0xCB, 0xCD, 0xCE, 0xCF, 0xD3,
    0xD6, 0xD7, 0xD9, 0xDA, 0xDB, 0xDC, 0xDD, 0xDE, 0xDF, 0xE5, 0xE6, 0xE7, 0xE9, 0xEA, 0xEB, 0xEC,
    0xED, 0xEE, 0xEF, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFE, 0xFF]
READ_TABLE = {n: i for i, n in enumerate(WRITE_TABLE)}


def tracks(d):
    """{track: (bit bytes, bit count)} for whole tracks 0-34."""
    if d[:4] not in (b"WOZ1", b"WOZ2"):
        raise ValueError("not a .woz image")
    v2 = d[:4] == b"WOZ2"
    i, chunks = 12, {}
    while i + 8 <= len(d):
        cid, size = d[i:i + 4], struct.unpack("<I", d[i + 4:i + 8])[0]
        chunks[cid] = i + 8
        i += 8 + size
    tmap = d[chunks[b"TMAP"]:chunks[b"TMAP"] + 160]
    trks = chunks[b"TRKS"]
    out = {}
    for t in range(35):
        index = tmap[t * 4]
        if index == 0xFF:
            continue
        if v2:
            block, count, bits = struct.unpack("<HHI", d[trks + index * 8:trks + index * 8 + 8])
            out[t] = (d[block * 512:(block + count) * 512], bits)
        else:
            base = trks + index * 6656
            out[t] = (d[base:base + 6646], struct.unpack("<H", d[base + 6648:base + 6650])[0])
    return out


def nibbles(data, bits):
    """The track read twice round, as the latch reads it."""
    out, reg = [], 0
    for k in range(bits * 2):
        i = k % bits
        reg = (reg << 1 | data[i >> 3] >> (7 - (i & 7)) & 1) & 0xFF
        if reg & 0x80:
            out.append(reg)
            reg = 0
    return out


def decode62(n):
    values, prev = [], 0
    for x in n[:342]:
        if x not in READ_TABLE:
            return None
        prev ^= READ_TABLE[x]
        values.append(prev)
    if READ_TABLE.get(n[342]) != prev:
        return None
    out = bytearray(256)
    for i in range(256):
        low = values[i % 86] >> (2 * (i // 86)) & 3
        out[i] = (values[86 + i] << 2 | (low & 1) << 1 | (low & 2) >> 1) & 0xFF
    return bytes(out)


def woz_to_dsk(data):
    """(the 140K .dsk, [(track, physical sector) not found])."""
    image, missing = bytearray(35 * 4096), []
    found_tracks = tracks(data)
    for t in range(35):
        found = {}
        if t in found_tracks:
            n = nibbles(*found_tracks[t])
            for i in range(len(n) - 360):
                if n[i] != 0xD5 or n[i + 1] != 0xAA or n[i + 2] != 0x96:
                    continue
                v, tt, s, c = [(n[i + 3 + 2 * k] << 1 | 1) & n[i + 4 + 2 * k] for k in range(4)]
                if v ^ tt ^ s != c or tt != t or s > 15 or s in found:
                    continue
                for j in range(i + 11, i + 80):
                    if n[j] == 0xD5 and n[j + 1] == 0xAA and n[j + 2] == 0xAD:
                        sector = decode62(n[j + 3:j + 346])
                        if sector:
                            found[s] = sector
                        break
        for s in range(16):
            if s in found:
                offset = t * 4096 + DOS_ORDER[s] * 256
                image[offset:offset + 256] = found[s]
            else:
                missing.append((t, s))
    return bytes(image), missing


def main(args):
    if len(args) != 2:
        print(__doc__)
        return 2
    with open(args[0], "rb") as f:
        image, missing = woz_to_dsk(f.read())
    with open(args[1], "wb") as f:
        f.write(image)
    print(f"{args[1]}: {560 - len(missing)} of 560 sectors" + (f", missing {missing}" if missing else ""))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
