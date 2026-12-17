#!/usr/bin/env python3
"""extract_initramfs.py - 在 kernel 镜像中定位并提取 newc cpio initramfs
用法: extract_initramfs.py <kernel.bin> <out.cpio> [extract_dir]
"""
import os, re, sys

def find_cpio(data):
    hits = []
    for m in re.finditer(rb'070701', data):
        off = m.start()
        try:
            fields = [int(data[off+6+i*8:off+6+(i+1)*8], 16) for i in range(13)]
        except ValueError:
            continue
        namesize, filesize = fields[11], fields[6]
        if not (1 <= namesize <= 255):
            continue
        name = data[off+110:off+110+namesize-1]
        if b'\0' in name or not all(32 <= c < 127 for c in name):
            continue
        hits.append((off, name.decode()))
    return hits

def extract(data, outdir):
    os.makedirs(outdir, exist_ok=True)
    off, n = 0, 0
    while off + 110 <= len(data):
        if data[off:off+6] not in (b'070701', b'070702'):
            break
        try:
            f = [int(data[off+6+i*8:off+6+(i+1)*8], 16) for i in range(13)]
        except ValueError:
            break
        mode, filesize, namesize = f[1], f[6], f[11]
        name_off = off + 110
        name = data[name_off:name_off+namesize-1].decode('utf-8', 'replace')
        hdr_end = (name_off + namesize + 3) & ~3
        if name == 'TRAILER!!!':
            break
        fdata = data[hdr_end:hdr_end+filesize]
        nxt = (hdr_end + filesize + 3) & ~3
        dest = os.path.join(outdir, name.lstrip('/'))
        t = mode & 0o170000
        if t == 0o040000:
            os.makedirs(dest, exist_ok=True)
        elif t == 0o120000:
            os.makedirs(os.path.dirname(dest) or '.', exist_ok=True)
            try:
                if os.path.lexists(dest):
                    os.remove(dest)
                os.symlink(fdata.decode('utf-8', 'replace'), dest)
            except Exception:
                pass
        elif t == 0o100000:
            os.makedirs(os.path.dirname(dest) or '.', exist_ok=True)
            open(dest, 'wb').write(fdata)
            try:
                os.chmod(dest, mode & 0o7777)
            except Exception:
                pass
        n += 1
        off = nxt
    return n

if __name__ == '__main__':
    data = open(sys.argv[1], 'rb').read()
    hits = find_cpio(data)
    print("cpio candidates:", hits[:10])
    if not hits:
        sys.exit("no valid cpio found")
    off = hits[0][0]
    open(sys.argv[2], 'wb').write(data[off:])
    print(f"cpio written from {off:#x} -> {sys.argv[2]}")
    if len(sys.argv) > 3:
        n = extract(data[off:], sys.argv[3])
        print(f"extracted {n} entries -> {sys.argv[3]}")
