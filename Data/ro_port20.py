#!/usr/bin/env python3
"""The v1.1 engine symbols carried over to v2.0.

Usage:
  ro_port20.py V11_A V11_B V20_A V20_B V20_C [levels|kit|lab|preview] [--swift]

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
`// v2.0: nearby?` where unsure), then the part from `// MARK: v2.0's own`
on as the existing file has it (hand-written: what only v2.0 has been
looked at for, as the chips).  The disks: .dsk or .woz.

preview: Robotropolis Preview's engine (side B) is the kit's of v2.0
(`Kit20Symbols`, side C) cut down and its pieces put together anew: the
$D000 piece holds parts of the kit's $B900, $D000 and $F000 pieces, each
at a shift of its own (Docs/DiskLayout.md, *Robotropolis Preview*).  So
the alignment looks for moved code: both sides as instructions with their
absolute operands left out, the longest runs that agree first (at least
PREVIEW_MIN bytes), wherever they lie; the operands of paired
instructions vote as above.  A symbol that comes out neither by operand
nor aligned isn't in the Preview, nor is a name of `ToolSymbols` that no
code of the Preview uses (its bytes may be left, as the pins' tables): it
is left out of the class (the Preview conforms to `EngineSymbols` only);
any other name is marked `// Preview: …`.  `--swift` writes `Preview20Symbols`: the kit's
names carried, code fingerprints the Preview's (each range's ends carried
on their own), and the part from `// MARK: the Preview's own` on as the
existing Preview20Symbols.swift has it (hand-written).
"""
import difflib
import hashlib
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

import apple2kit_data  # noqa: F401  (Apple2Kit's Data/ on the path: dis6502)
from dis6502 import OPS, _modes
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
                    "/// v2.0's), the code fingerprints v2.0's.  Regenerate rather than edit,",
                    "/// but for the part from `// MARK: v2.0's own` on, which it keeps."]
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
    close = len(out) - 1 - out[::-1].index("}")
    out[close:close] = kept_own(SYMBOLS / f"{new}.swift", V20_OWN)
    return "\n".join(out) + "\n"


def kept_own(path, mark):
    """The hand-written part of an existing class: from `mark` to its
    closing brace, after a blank line ([] if there is none)."""
    if not path.exists():
        return []
    old = path.read_text().splitlines()
    if mark not in old:
        return []
    end = len(old) - 1 - old[::-1].index("}")
    return [""] + old[old.index(mark):end]


# Robotropolis Preview: the kit's v2.0 pieces (side C) and the Preview's
# (side B; its own code and engine, the world tables it reads past $7F80).
PREVIEW_FROM = [("C", 8, 0x14C0, 0x0B1C), ("C", 14, 0xB900, 0x0572), ("C", 17, 0xD000, 0x0FF2),
                ("C", 25, 0xF000, 0x0C76)]
PREVIEW_TO = [("B", 113, 0x0803, 0x0BAE), ("B", 119, 0x14C0, 0x0AF6), ("B", 141, 0x7F80, 0x0818),
              ("B", 146, 0x8880, 0x0440), ("B", 151, 0xD000, 0x0F65), ("B", 159, 0xE000, 0x00CE),
              ("B", 160, 0xE470, 0x0BD0)]
PREVIEW_MIN = 24            # bytes a run of moved code must have: shorter ones pair look-alikes
PREVIEW_OWN = "    // MARK: the Preview's own"
V20_OWN = "    // MARK: v2.0's own"
LENGTHS = {op: _modes[mode] for op, (_, mode) in OPS.items()}


def instruction_tokens(data):
    """A token per byte, the code read as instructions from the start: the
    opcode, the bytes of an absolute operand as one token that any address
    matches (the code moved), other operands as they are."""
    out, i = [], 0
    while i < len(data):
        n = LENGTHS.get(data[i], 1)
        n = n if i + n <= len(data) else 1
        out.append(("op", data[i]))
        if n == 3 and data[i] in ABSOLUTE:
            out += [("address",), ("address",)]
        else:
            out += [("byte", b) for b in data[i + 1:i + n]]
        i += n
    return out


def align_moved(v2, pieces_from, pieces_to, least=PREVIEW_MIN):
    """`align` for code that moved: byte map from -> to, operand votes."""
    def side(pieces):
        tokens, addresses, mem = [], [], {}
        for s, block, address, length in pieces:
            data = v2[s].read_blocks(block, length)
            tokens += instruction_tokens(data) + [("end", s, address)]
            addresses += list(range(address, address + length)) + [None]
            for k, b in enumerate(data):
                mem[address + k] = b
        return tokens, addresses, mem
    x, xa, xm = side(pieces_from)
    y, ya, ym = side(pieces_to)
    # Runs that agree, from each `least`-long seed, extended as far as they go.
    seeds = defaultdict(list)
    for j in range(len(y) - least + 1):
        seeds[tuple(y[j:j + least])].append(j)
    runs = []
    for i in range(len(x) - least + 1):
        for j in seeds.get(tuple(x[i:i + least]), ()):
            if i and j and x[i - 1] == y[j - 1]:
                continue                                # inside a run found from further back
            n = 0
            while i + n < len(x) and j + n < len(y) and x[i + n] == y[j + n]:
                n += 1
            runs.append((n, i, j))
    # The longest first; one that meets a byte already paired goes on in its parts.
    import heapq
    heap = [(-n, i, j) for n, i, j in runs]
    heapq.heapify(heap)
    used_x, used_y, pairs = set(), set(), {}
    while heap:
        n, i, j = heapq.heappop(heap)
        n = -n
        if n < least:
            break
        clash = next((k for k in range(n) if i + k in used_x or j + k in used_y), None)
        if clash is not None:
            k = clash
            while k < n and (i + k in used_x or j + k in used_y):
                k += 1
            for part in ((clash, i, j), (n - k, i + k, j + k)):
                if part[0] >= least:
                    heapq.heappush(heap, (-part[0], part[1], part[2]))
            continue
        for k in range(n):
            used_x.add(i + k)
            used_y.add(j + k)
            pairs[i + k] = j + k
    byte_map, votes = {}, defaultdict(Counter)
    for i, j in pairs.items():
        if xa[i] is not None and ya[j] is not None:
            byte_map[xa[i]] = ya[j]
    for a, b in byte_map.items():
        op = xm[a]
        if op != ym[b] or byte_map.get(a + 1) != b + 1 or byte_map.get(a + 2) != b + 2:
            continue
        if op in ABSOLUTE:
            votes[xm[a + 1] | xm[a + 2] << 8][ym[b + 1] | ym[b + 2] << 8] += 1
        if op in IMMEDIATE and xm.get(a + 2) in IMMEDIATE and ym.get(b + 2) == xm[a + 2] \
                and byte_map.get(a + 3) == b + 3:
            votes[xm[a + 1] | xm[a + 3] << 8][ym[b + 1] | ym[b + 3] << 8] += 1
    return byte_map, votes


def found(how):
    return how in ("operand", "aligned") or how.startswith("operand (")


def in_preview(name, how, tools):
    """A name the Preview has: found, and a tool's used by its code."""
    return found(how) and (name not in tools or how.startswith("operand"))


def tool_names():
    """The names `ToolSymbols` adds to `EngineSymbols` (EngineSymbols.swift)."""
    text = (SYMBOLS / "EngineSymbols.swift").read_text()
    body = text[text.index("protocol ToolSymbols"):]
    return set(re.findall(r"var (\w+):", body))


def preview_symbols(byte_map, votes):
    """[(name, kind, kit address, Preview address, how)] of `Kit20Symbols`."""
    out = []
    for line in (SYMBOLS / "Kit20Symbols.swift").read_text().splitlines():
        m = re.match(r"\s*let (\w+) = (Byte|Word|Table|Routine|Sprite)\(0x([0-9A-F]+)", line)
        if m:
            address = int(m.group(3), 16)
            out.append((m.group(1), m.group(2), address, *carry(address, byte_map, votes)))
    return out


def preview_class(byte_map, votes, v2):
    """`Preview20Symbols`: `Kit20Symbols` with the Preview's addresses
    (`carry`), its code fingerprints, the names it hasn't left out, then the
    hand-written part of the existing file."""
    mem = bytearray(0x10000)
    mem[0x9500:0x9500 + 0x23D7] = v2["A"].read_blocks(91, 0x23D7)
    for side, block, address, length in PREVIEW_TO:
        mem[address:address + length] = v2[side].read_blocks(block, length)
    tools = tool_names()
    lines = (SYMBOLS / "Kit20Symbols.swift").read_text().splitlines()
    start = next(i for i, l in enumerate(lines) if l.startswith("///"))
    head = next(i for i, l in enumerate(lines) if "final class Kit20Symbols" in l)
    out = lines[:start] + [
        "/// Robotropolis Preview's engine (side B) by name: the kit's of v2.0",
        "/// (`Kit20Symbols`) cut down and put together anew – the robots, their",
        "/// circuits and drawing, the wires, without the player's tools",
        "/// (`ToolSymbols`) – each address carried over by `Data/ro_port20.py`",
        "/// (the kit's code found where it moved), the code fingerprints the",
        "/// Preview's; then its own: the demo engine that runs the world's tick,",
        "/// the message windows (Docs/DiskLayout.md, *Robotropolis Preview*).",
        "/// With `GameSymbols`, its parent, all the Preview has",
        "/// (RobotOdysseyPreview_v2.0.sym).  Regenerate rather than edit, but for",
        "/// the part from `// MARK: the Preview's own` on.",
        "nonisolated final class Preview20Symbols: GameSymbols, EngineSymbols, @unchecked Sendable {"]
    for line in lines[head + 1:]:
        if line == "}":
            break
        if line == "    let build = EngineBuild.kit":
            line = "    let build = EngineBuild.preview"
        m = re.match(r"(\s*let (\w+) = (?:Byte|Word|Table|Routine|Sprite)\()0x([0-9A-F]+)(.*)", line)
        if m:
            address = int(m.group(3), 16)
            moved, how = carry(address, byte_map, votes)
            if m.group(2) in tools and not in_preview(m.group(2), how, tools):
                while out and out[-1].strip().startswith("///"):
                    out.pop()                           # its comment goes with it
                continue
            rest = m.group(4)
            code = re.search(r"code: (.*?), md5: \"[0-9a-f]*\"", rest)
            if code:
                ranges = [tuple(carry(int(x, 16), byte_map, votes)[0] for x in r)
                          for r in re.findall(r"0x([0-9A-F]+) \.\.< 0x([0-9A-F]+)", code.group(1))]
                md5 = hashlib.md5(b"".join(bytes(mem[a:b]) for a, b in ranges)).hexdigest()
                text = ", ".join(f"0x{a:04X} ..< 0x{b:04X}" for a, b in ranges)
                rest = rest.replace(code.group(0), f"code: {text}, md5: \"{md5}\"")
            line = f"{m.group(1)}0x{moved:04X}{rest}"
            if not found(how):
                line += f"       // Preview: {how}"
        out.append(line)
    # Sections left empty go, and blank lines twice.
    tidy = []
    for line in out:
        if line == "" and tidy and tidy[-1] == "":
            continue
        if (line == "" or line.startswith("    // MARK:")) and tidy and tidy[-1].startswith("    // MARK:"):
            if line.startswith("    // MARK:"):
                tidy.pop()
                while tidy and tidy[-1] == "":
                    tidy.pop()
                tidy.append("")
            elif line == "":
                tidy.append(line)
                continue
        tidy.append(line)
    while tidy and (tidy[-1] == "" or tidy[-1].startswith("    // MARK:")):
        tidy.pop()
    own = kept_own(SYMBOLS / "Preview20Symbols.swift", PREVIEW_OWN)
    return "\n".join(tidy + own + ["}"]) + "\n"


def main(args):
    swift = "--swift" in args
    args = [a for a in args if a != "--swift"]
    if len(args) < 5:
        print(__doc__)
        return 2
    v1 = {"A": Disk(args[0]), "B": Disk(args[1])}
    v2 = {"A": Disk(args[2]), "B": Disk(args[3]), "C": Disk(args[4])}
    for build in args[5:] or list(PIECES) + ["preview"]:
        if build == "preview":
            byte_map, votes = align_moved(v2, PREVIEW_FROM, PREVIEW_TO)
            if swift:
                sys.stdout.write(preview_class(byte_map, votes, v2))
                continue
            print("// Kit20Symbols → Robotropolis Preview")
            tools = tool_names()
            for name, kind, address, new, how in preview_symbols(byte_map, votes):
                mark = "" if in_preview(name, how, tools) else "  (not in the Preview)" if name in tools else "  (unsure)"
                print(f"{name:28} {kind:8} ${address:04X} -> ${new:04X}  {how}{mark}")
            continue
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
