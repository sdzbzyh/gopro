#!/usr/bin/env python3
"""Convert U-Boot `md.b 0x3F000000 0x800000` text dump to a raw 8MiB binary.

Source format (one line per 16 bytes):
    3f000000: ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff ff    ................\r\n

Robustness features (defects observed in the real capture):
  * duplicated/out-of-order lines (serial glitch) -> first good occurrence wins
  * line with missing newline / mangled address ("3f012ca0f ff ...")
  * lines with fewer/more hex bytes than 16
  * one line in the data zone lost 4 bytes (offset 0x4ad612..0x4ad615);
    values are recovered from the ASCII column where possible, the remaining
    unknown bytes are filled with 0x00 and reported as HOLEs.
"""
import re
import sys

SRC = "8mb"
DST = "analysis/converted/spi_flash_8mb.bin"
BASE = 0x3F000000
SIZE = 0x800000

LINE_RE = re.compile(rb"^([0-9a-f]{8}):?\s?(.*)$")
HEX_RE = re.compile(rb"(?<![0-9a-f])([0-9a-f]{2})(?![0-9a-f])")

img = bytearray(b"\xff" * SIZE)
filled = bytearray(SIZE)  # 0 = untouched, 1 = written
report = []
holes = []

# Line-specific repairs: {line_no: (offset, bytes)} (1-based line numbers)
REPAIRS = {
    # 0x3f4ad610 line lost its 2nd..5th bytes: "bf 9 65 92 ... c0"
    # ASCII column: ".....e.....(L,Y." -> pos6=0x65 ... pos16=0xc0 all match.
    306530: (0x4AD610, [0xBF, None, None, None, None, 0x65, 0x92, 0x0F,
                        0x0D, 0xBB, 0xFB, 0x28, 0x4C, 0x2C, 0x59, 0xC0]),
    # 0x3f012b00 line truncated to 11 hex bytes (all-FF zone) -> pad FF
    4785: (0x12B00, bytes([0xFF] * 16)),
    # 0x3f012ca0 line mangled address, only 11 hex bytes (all-FF zone) -> pad FF
    4811: (0x12CA0, bytes([0xFF] * 16)),
}


def put(off, data, src_desc):
    for i, b in enumerate(data):
        if b is None:
            holes.append((BASE + off + i, f"line {src_desc}"))
            img[off + i] = 0x00
            filled[off + i] = 2
            continue
        o = off + i
        if 0 <= o < SIZE:
            if filled[o] and img[o] != b and filled[o] == 1:
                report.append(f"conflict @{o:#x}: {img[o]:02x} vs {b:02x} ({src_desc})")
                continue
            img[o] = b
            filled[o] = 1


with open(SRC, "rb") as f:
    for ln, raw in enumerate(f, 1):
        raw = raw.rstrip(b"\r\n")
        if ln in REPAIRS:
            off, data = REPAIRS[ln]
            put(off, data, f"repair {ln}")
            continue
        m = LINE_RE.match(raw)
        if not m:
            report.append(f"unparseable line {ln}: {raw[:80]!r}")
            continue
        addr = int(m.group(1), 16)
        rest = m.group(2)
        # cut off the ASCII column (4 spaces + 16 printable chars)
        hex_part = rest.split(b"    ")[0] if b"    " in rest else rest
        bts = HEX_RE.findall(hex_part)
        off = addr - BASE
        if not (0 <= off < SIZE):
            report.append(f"out of range line {ln}: {addr:#x}")
            continue
        if len(bts) != 16:
            report.append(f"line {ln} @ {addr:#x}: {len(bts)} bytes (expected 16)")
        if filled[off] == 1 and len(bts) == 16:
            # duplicate of an already-parsed line -> ignore
            if bytes(img[off:off + 16]) == bytes(int(b, 16) for b in bts):
                continue
        put(off, bytes(int(b, 16) for b in bts), f"line {ln}")

# coverage
missing = [i for i in range(SIZE) if not filled[i]]
with open(DST, "wb") as f:
    f.write(bytes(img))

print(f"wrote {DST}: {SIZE} bytes")
print(f"unfilled (kept 0xFF): {len(missing)}")
if missing[:20]:
    print("  first missing offsets:", [hex(BASE + i) for i in missing[:20]])
print(f"holes (unknown, filled 0x00): {len(holes)}")
for h in holes:
    print(f"  {h[0]:#010x}  ({h[1]})")
print(f"notes ({len(report)}):")
for r in report[:40]:
    print("  " + r)
