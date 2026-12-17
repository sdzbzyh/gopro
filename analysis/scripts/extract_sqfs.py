#!/usr/bin/env python3
"""extract_sqfs.py - 从 recovery.bin 切出 squashfs 并解包 (需 pip install --break-system-packages pysquashfsimage)
用法: extract_sqfs.py recovery.bin OUTDIR
"""
import os, sys
from PySquashfsImage import SquashFsImage

def carve_all(path):
    d = open(path, 'rb').read()
    res, off = [], 0
    while True:
        i = d.find(b'hsqs', off)
        if i < 0:
            break
        # squashfs superblock: bytes_used @0x28 (u64 LE), version @0x1c (u16)
        import struct
        try:
            ver = struct.unpack_from('<H', d, i+0x1c)[0]
            used = struct.unpack_from('<Q', d, i+0x28)[0]
            if ver in (3, 4) and 0 < used < len(d) - i:
                res.append((i, used))
                off = i + used
                continue
        except Exception:
            pass
        off = i + 4
    return res

def extract(sq, outdir):
    os.makedirs(outdir, exist_ok=True)
    img = SquashFsImage.from_file(sq)
    n = 0
    for c in img.root.riter():
        p = os.path.join(outdir, c.path.lstrip('/'))
        if c.is_dir:
            os.makedirs(p, exist_ok=True)
        elif c.is_symlink:
            os.makedirs(os.path.dirname(p) or '.', exist_ok=True)
            try:
                if os.path.lexists(p):
                    os.remove(p)
                os.symlink(c.readlink(), p)
            except Exception:
                pass
        elif c.is_file:
            os.makedirs(os.path.dirname(p) or '.', exist_ok=True)
            open(p, 'wb').write(c.read_bytes())
        n += 1
    return n

if __name__ == '__main__':
    rec, out = sys.argv[1], sys.argv[2]
    for idx, (off, used) in enumerate(carve_all(rec)):
        sq = f"/tmp/carve_{idx}_{off:x}.sqfs"
        d = open(rec, 'rb').read()
        open(sq, 'wb').write(d[off:off+used])
        print(f"carved squashfs @ {off:#x} used={used:#x} -> {sq}")
        o = os.path.join(out, f"sqfs_{idx}_{off:x}")
        n = extract(sq, o)
        print(f"  extracted {n} entries -> {o}")
