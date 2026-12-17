#!/usr/bin/env python3
"""decode_uimage.py - 解析本设备的"厂商 uImage"头并可解压载荷

与主线 U-Boot uImage 的区别: hcrc 与 time 字段位置互换!
  本设备: [magic][hcrc][time][size][load][ep][dcrc][os/arch/type/comp][name]
  主线:   [magic][time][size][load][ep][dcrc][hcrc][os/arch/type/comp][name]
用法: decode_uimage.py <file> [offset] [--extract OUT]
"""
import struct, sys, zlib, gzip, lzma

def parse(buf, off=0):
    magic, hcrc, time_, size, load, ep, dcrc, flags = struct.unpack('>8I', buf[off:off+32])
    name = buf[off+32:off+64].split(b'\0')[0].decode('ascii', 'replace')
    os_, arch, typ, comp = (flags >> 24) & 0xff, (flags >> 16) & 0xff, (flags >> 8) & 0xff, flags & 0xff
    pay = buf[off+64:off+64+size]
    return dict(off=off, magic=magic, hcrc=hcrc, time=time_, size=size, load=load, ep=ep,
                dcrc=dcrc, name=name, os=os_, arch=arch, type=typ, comp=comp, payload=pay,
                dcrc_ok=(zlib.crc32(pay) == dcrc), end=off+64+size)

def main():
    path = sys.argv[1]
    off = int(sys.argv[2], 0) if len(sys.argv) > 2 and not sys.argv[2].startswith('--') else 0
    buf = open(path, 'rb').read()
    h = parse(buf, off)
    for k in ('magic', 'hcrc', 'time', 'size', 'load', 'ep', 'dcrc', 'name', 'os', 'arch', 'type', 'comp', 'dcrc_ok', 'end'):
        v = h[k]
        print(f"{k:8s}= {v if isinstance(v, (str, bool)) else hex(v) if isinstance(v, int) else v}")
    import datetime
    try:
        print("time as date:", datetime.datetime.utcfromtimestamp(h['time']))
    except Exception:
        pass
    if '--extract' in sys.argv:
        out = sys.argv[sys.argv.index('--extract') + 1]
        open(out, 'wb').write(h['payload'])
        print("payload ->", out, len(h['payload']))
        # 尝试解压
        p = h['payload']
        for fn, ext in ((gzip.decompress, '.gz'), (lzma.decompress, '.lzma')):
            try:
                dec = fn(p)
                open(out + ext, 'wb').write(dec)
                print(f"decompressed {len(dec)} -> {out}{ext}")
                break
            except Exception:
                continue

if __name__ == '__main__':
    main()
