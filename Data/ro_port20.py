#!/usr/bin/env python3
"""The v1.1 engine symbols carried over to v2.0.

Usage:
  ro_port20.py V11_A V11_B V20_A V20_B V20_C [levels|kit|lab] [--swift]

v2.0's engines are v1.1's code assembled with things in other places
(Docs/DiskLayout.md, *Version 2.0*).  For each engine build, every piece of
it (code and the world tables it reads) is aligned with v2.0's byte for byte
(difflib; runs of equal length that differ pair byte for byte, so an
instruction whose operand moved stays paired).  Then each v1.1 symbol of the
build's map (`RobotOdyssey/Symbols/<Build>Symbols.swift`, the v1.1 address
where the version decides) gets its v2.0 address:

  operand  an absolute operand (or a #< / #> pair) that was the v1.1 address
           is paired with an instruction whose operand differs: that one (most
           votes)
  aligned  the address's own byte is paired: its partner
  nearby   neither: the shift of the nearest paired byte (marked ?)

Prints `name v1.1 v2.0 how` per symbol; `--swift` the whole class for
v2.0 (`<Build>20Symbols`: the v1.1 class with the v2.0 addresses, the
version's choices resolved, the code fingerprints made from v2.0's bytes,
`// v2.0: nearby?` where unsure).  The disks: .dsk or .woz.
"""
import difflib
import hashlib
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

from ro_disk import Disk

SYMBOLS = Path(__file__).resolve().parent.parent / "RobotOdyssey" / "Symbols"

# (v1.1 side, page, address, length) ↔ (v2.0 side, block, address, length)
PIECES = {
    "levels": [(("A", 247, 0x1A50, 0x05A4), ("A", 114, 0x1AB0, 0x054C)),
               (("A", 253, 0x8200, 0x0CD9), ("A", 117, 0x8200, 0x0CD5)),
               (("A", 266, 0xB8E0, 0x0720), ("A", 124, 0xB8E0, 0x06B9)),
               (("A", 274, 0xD000, 0x0FFE), ("A", 128, 0xD000, 0x0FFE)),
               (("A", 290, 0xF000, 0x0FF4), ("A", 136, 0xF000, 0x0FF4))],
    "kit": [(("B", 348, 0x14C0, 0x0B40), ("C", 8, 0x14C0, 0x0B1C)),
            (("B", 360, 0xB900, 0x0631), ("C", 14, 0xB900, 0x0572)),
            (("B", 367, 0xD000, 0x0FF2), ("C", 17, 0xD000, 0x0FF2)),
            (("B", 383, 0xF000, 0x0C76), ("C", 25, 0xF000, 0x0C76)),
            (("B", 396, 0x6000, 0x3500), ("C", 109, 0x6000, 0x3350))],      # Robot Anatomy's world
    "lab": [(("B", 168, 0x0B00, 0x14E1), ("B", 167, 0x0B00, 0x149B)),
            (("B", 189, 0xB8E0, 0x06FC), ("B", 178, 0xB8E0, 0x06A1)),
            (("B", 196, 0xD000, 0x0FFA), ("B", 182, 0xD000, 0x0FFA)),
            (("B", 212, 0xF000, 0x0FF8), ("B", 190, 0xF000, 0x0FF8)),
            (("B", 228, 0x6000, 0x3500), ("B", 198, 0x6000, 0x3500))],      # the Innovation Lab's world
}
CLASS = {"levels": "LevelsSymbols", "kit": "KitSymbols", "lab": "LabSymbols"}
WHERE = {"levels": "side A", "kit": "side C: the training worlds but Chip Design",
         "lab": "side B: the Innovation Lab and Chip Design"}

ABSOLUTE = {0x0D, 0x0E, 0x19, 0x1D, 0x1E, 0x20, 0x2C, 0x2D, 0x2E, 0x39, 0x3D, 0x3E, 0x4C, 0x4D, 0x4E, 0x59,
            0x5D, 0x5E, 0x6C, 0x6D, 0x6E, 0x79, 0x7D, 0x7E, 0x8C, 0x8D, 0x8E, 0x99, 0x9D, 0xAC, 0xAD, 0xAE,
            0xB9, 0xBC, 0xBD, 0xBE, 0xCC, 0xCD, 0xCE, 0xD9, 0xDD, 0xDE, 0xEC, 0xED, 0xEE, 0xF9, 0xFD, 0xFE}
IMMEDIATE = {0xA9, 0xA2, 0xA0}      # LDA/LDX/LDY #


def v11_source(build):
    """The build's class as v1.1 has it: the init's version-dependent
    symbols (`v1_0 ? a : b`) written as declarations with b."""
    lines = (SYMBOLS / f"{CLASS[build]}.swift").read_text().splitlines()
    init = next(i for i, l in enumerate(lines) if l.strip().startswith("init(_ version: Version)"))
    while lines[init - 1].strip().startswith("///"):
        init -= 1
    close = next(i for i in range(init, len(lines)) if lines[i] == "    }")
    body = " ".join(l.strip() for l in lines[init:close])
    values = {}
    for name, expr in re.findall(r"(\w+) = (.*?)(?= \w+ = | super\.init\(\))", body):
        if name not in ("version", "v1_0"):
            expr = expr.split(" : ", 1)[1] if expr.startswith("v1_0") else expr
            values[name] = re.sub(r"v1_0 \? 0x[0-9A-F]+ : ", "", expr)
    out = []
    for l in lines[:init] + lines[close + 1:]:
        m = re.match(r"    let (\w+): \w+$", l)
        out.append(f"    let {m.group(1)} = {values[m.group(1)]}" if m and m.group(1) in values else l)
    while out[-2].strip() == "":        # the blank line the init left before the class's end
        del out[-2]
    return out


def symbols(build):
    """[(name, kind, v1.1 address)] of the build's class."""
    out = []
    for line in v11_source(build):
        m = re.match(r"\s*let (\w+) = (Byte|Word|Table|Routine|Sprite)\(0x([0-9A-F]+)", line)
        if m:
            out.append((m.group(1), m.group(2), int(m.group(3), 16)))
    return out


def align(v1, v2, pieces):
    """byte map v1 address -> v2 address; operand votes v1 -> Counter(v2)."""
    byte_map, votes = {}, defaultdict(Counter)
    for (s1, p1, a1, n1), (s2, b2, a2, n2) in pieces:
        x = v1[s1].read(p1, (n1 + 255) // 256)[:n1]
        y = v2[s2].read_blocks(b2, n2)
        pairs = {}
        for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, x, y, autojunk=False).get_opcodes():
            if tag == "equal" or (tag == "replace" and i2 - i1 == j2 - j1):
                for k in range(i2 - i1):
                    pairs[i1 + k] = j1 + k
        for i, j in pairs.items():
            byte_map[a1 + i] = a2 + j
            if x[i] == y[j] and x[i] in ABSOLUTE and pairs.get(i + 1) == j + 1 and pairs.get(i + 2) == j + 2 \
                    and i + 2 < len(x) and j + 2 < len(y):
                votes[x[i + 1] | x[i + 2] << 8][y[j + 1] | y[j + 2] << 8] += 1
            # LDA #<a / LDY #>a and the like: a pointer in two immediates
            if x[i] == y[j] and x[i] in IMMEDIATE and i + 3 < len(x) and j + 3 < len(y) \
                    and x[i + 2] in IMMEDIATE and y[j + 2] == x[i + 2] and all(pairs.get(i + k) == j + k for k in (1, 3)):
                votes[x[i + 1] | x[i + 3] << 8][y[j + 1] | y[j + 3] << 8] += 1
    return byte_map, votes


def carry(address, byte_map, votes):
    if address in votes:
        ranked = votes[address].most_common()
        new, count = ranked[0]
        # tied, or the byte itself paired elsewhere: the shift of the neighbours decides
        if len(ranked) > 1 and (ranked[1][1] == count or address in byte_map and byte_map[address] != new):
            shifts = Counter(c - a for a in range(address - 8, address + 9) if a != address
                             for c in ([votes[a].most_common(1)[0][0]] if a in votes else []))
            if shifts:
                shift = shifts.most_common(1)[0][0]
                if any(c == address + shift for c, _ in ranked):
                    return address + shift, "operand (neighbours: " + ", ".join(f"${c:04X}×{k}" for c, k in ranked) + ")"
            return new, "operand? " + ", ".join(f"${c:04X}×{k}" for c, k in ranked)
        return new, "operand"
    if address in byte_map:
        return byte_map[address], "aligned"
    near = [a for a in byte_map if abs(a - address) <= 64]
    if near:
        a = min(near, key=lambda a: abs(a - address))
        return address + byte_map[a] - a, "nearby?"
    return address, "unknown?"


def v2_image(v2, pieces):
    mem = bytearray(0x10000)
    mem[0x9500:0x9500 + 0x23D7] = v2["A"].read_blocks(91, 0x23D7)      # engine main, the same on every side
    for _, (side, block, address, length) in pieces:
        mem[address:address + length] = v2[side].read_blocks(block, length)
    return mem


def swift_class(build, pieces, byte_map, votes, v2):
    """The build's class for v2.0: `<Build>20Symbols`, every address carried
    (`carry`), code fingerprints made from v2.0's bytes."""
    mem = v2_image(v2, pieces)
    inside = [range(a, a + n) for (_, _, a, n), _ in pieces]
    old, new = CLASS[build], CLASS[build].replace("Symbols", "20Symbols")
    out = []
    for line in v11_source(build):
        if f"class {old}" in line:
            out += [f"/// Version 2.0's ({WHERE[build]}): the v1.1 class's names, each address",
                    "/// carried over by `Data/ro_port20.py` (v1.1's engine code aligned with",
                    "/// v2.0's), the code fingerprints v2.0's.  Regenerate rather than edit."]
            line = line.replace(f"class {old}", f"class {new}")
        if line == "    let version: Version":
            line = "    let version = Version.v2_0"
        m = re.match(r"(\s*let \w+ = (?:Byte|Word|Table|Routine|Sprite)\()0x([0-9A-F]+)(.*)", line)
        if m:
            address = int(m.group(2), 16)
            moved, how = carry(address, byte_map, votes)
            if how in ("nearby?", "unknown?") and not any(address in r for r in inside):
                moved, how = address, "aligned"          # not in a piece: a world's own (kept)
            rest = m.group(3)
            code = re.search(r"code: (.*?), md5: \"[0-9a-f]*\"", rest)
            if code:
                ranges = [tuple(int(x, 16) + moved - address for x in r)
                          for r in re.findall(r"0x([0-9A-F]+) \.\.< 0x([0-9A-F]+)", code.group(1))]
                md5 = hashlib.md5(b"".join(bytes(mem[a:b]) for a, b in ranges)).hexdigest()
                text = ", ".join(f"0x{a:04X} ..< 0x{b:04X}" for a, b in ranges)
                rest = rest.replace(code.group(0), f"code: {text}, md5: \"{md5}\"")
            line = f"{m.group(1)}0x{moved:04X}{rest}"
            if not (how in ("operand", "aligned") or how.startswith("operand (")):
                line += f"       // v2.0: {how}"
        out.append(line)
    return "\n".join(out) + "\n"


def main(args):
    swift = "--swift" in args
    args = [a for a in args if a != "--swift"]
    if len(args) < 5:
        print(__doc__)
        return 2
    v1 = {"A": Disk(args[0]), "B": Disk(args[1])}
    v2 = {"A": Disk(args[2]), "B": Disk(args[3]), "C": Disk(args[4])}
    for build in args[5:] or list(PIECES):
        byte_map, votes = align(v1, v2, PIECES[build])
        if swift:
            sys.stdout.write(swift_class(build, PIECES[build], byte_map, votes, v2))
            continue
        print(f"// {CLASS[build]} → v2.0")
        for name, kind, address in symbols(build):
            new, how = carry(address, byte_map, votes)
            print(f"{name:28} {kind:8} ${address:04X} -> ${new:04X}  {how}" + ("" if new != address else "  (same)"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
