#!/usr/bin/env python3
"""mk_uimage.py - 生成/校验本设备"厂商 uImage" (hcrc 与 time 字段互换的变体)

头部布局 (64B, 大端):
  [0x00] magic  0x27051956
  [0x04] hcrc   = crc32(整个64B头, 本字段置0)
  [0x08] time   = unix 时间戳
  [0x0C] size   = 载荷字节数
  [0x10] load   = 加载地址
  [0x14] ep     = 入口地址
  [0x18] dcrc   = crc32(载荷)
  [0x1C] flags  = os<<24|arch<<16|type<<8|comp   (os:5=linux; arch:2=ARM; type:2=kernel/3=ramdisk/5=firmware; comp:0=none/1=gzip/3=lzma)
  [0x20] name   (32B, NUL 填充)

用法:
  mk_uimage.py build <payload> <out> --load 0x60000000 --ep 0x60000000 --type kernel --comp lzma --name "mykernel"
  mk_uimage.py verify <file>            # 校验文件内所有 uImage 头+dcrc+hcrc
"""
import argparse, struct, sys, time, zlib

MAGIC = 0x27051956
OS = {'linux': 5, 'openbsd': 6, 'netbsd': 7, '4bsd': 8, 'solaris': 9, 'irix': 10, 'efi': 11}
ARCH = {'arm': 2, 'x86': 1, 'mips': 5, 'ppc': 7, 'sh': 13, 'm68k': 4}
TYPE = {'invalid': 0, 'kernel': 2, 'ramdisk': 3, 'firmware': 5, 'script': 6, 'multi': 7,
        'kernel_noload': 8, 'dtb': 13, 'standalone': 15}
COMP = {'none': 0, 'gzip': 1, 'bzip2': 2, 'lzma': 3, 'lzo': 4, 'lz4': 5, 'xz': 6}


def build(payload: bytes, load: int, ep: int, typ: str, comp: str, name: str, t: int) -> bytes:
    flags = (OS['linux'] << 24) | (ARCH['arm'] << 16) | (TYPE[typ] << 8) | COMP[comp]
    nm = name.encode()[:32].ljust(32, b'\0')
    hdr = struct.pack('>IIIIII', MAGIC, 0, t, len(payload), load & 0xffffffff, ep & 0xffffffff)
    hdr += struct.pack('>II', zlib.crc32(payload) & 0xffffffff, flags) + nm
    assert len(hdr) == 64
    hcrc = zlib.crc32(hdr) & 0xffffffff          # hcrc 字段当前为 0
    hdr = hdr[:4] + struct.pack('>I', hcrc) + hdr[8:]
    return hdr + payload


def verify(buf: bytes):
    off, n = 0, 0
    while off + 64 <= len(buf):
        magic = struct.unpack_from('>I', buf, off)[0]
        if magic != MAGIC:
            off += 4
            continue
        hcrc, t, size, load, ep, dcrc, flags = struct.unpack_from('>7I', buf, off + 4)
        name = buf[off + 32:off + 64].split(b'\0')[0].decode('ascii', 'replace')
        hdr = bytearray(buf[off:off + 64])
        hdr[4:8] = b'\0\0\0\0'
        hcrc_ok = (zlib.crc32(bytes(hdr)) & 0xffffffff) == hcrc
        pay = buf[off + 64:off + 64 + size]
        dcrc_ok = (zlib.crc32(pay) & 0xffffffff) == dcrc
        os_, arch, typ, comp = flags >> 24, (flags >> 16) & 0xff, (flags >> 8) & 0xff, flags & 0xff
        print(f"@{off:#010x} size={size:#x} load={load:#x} ep={ep:#x} type={typ} comp={comp} "
              f"name={name!r} hcrc={'OK' if hcrc_ok else 'FAIL'} dcrc={'OK' if dcrc_ok else 'FAIL'}")
        if not (hcrc_ok and dcrc_ok):
            sys.exit(1)
        n += 1
        off += 64 + size
    if n == 0:
        sys.exit("no uImage found")
    print(f"{n} uImage(s) verified OK")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest='cmd', required=True)
    b = sub.add_parser('build')
    b.add_argument('payload')
    b.add_argument('out')
    b.add_argument('--load', default='0x60000000')
    b.add_argument('--ep', default=None, help='默认与 --load 相同')
    b.add_argument('--type', default='kernel', choices=list(TYPE))
    b.add_argument('--comp', default='none', choices=list(COMP))
    b.add_argument('--name', default='uImage')
    b.add_argument('--time', type=int, default=None, help='unix 时间戳, 默认当前时间')
    v = sub.add_parser('verify')
    v.add_argument('file')
    args = ap.parse_args()

    if args.cmd == 'build':
        payload = open(args.payload, 'rb').read()
        ep = int(args.ep, 0) if args.ep else int(args.load, 0)
        img = build(payload, int(args.load, 0), ep, args.type, args.comp, args.name,
                    args.time if args.time is not None else int(time.time()))
        open(args.out, 'wb').write(img)
        print(f"wrote {args.out}: {len(img)} B (payload {len(payload)} B)")
        verify(img)
    else:
        verify(open(args.file, 'rb').read())


if __name__ == '__main__':
    main()
