#!/usr/bin/env python3
"""parse_recovery.py - 解析 recovery.bin (KernelV5.ST1 容器)

格式 (实测):
  [0x00] 32B ASCII "KernelV5.ST1.01.00.00.25.#######"
  [0x20] 9B: 00 02 18 fa | 41 63 e7 c4 | 9b   (u32@0x24=0x4163e7c4 含义未明)
  第1节: name(23B NUL填充) @0x29 + len3(BE24) @0x40 + data @0x43
  第N节: [00 20][md5hex 32 ASCII][name 23B NUL填充][len3 BE24][data(补齐)]
         = 60B 头 + 数据
  md5 链: 第 N 节头部的 md5 = md5(第 N-1 节 name 起点 .. 第 N-1 节数据末尾)
          即校验值存放于"下一节"头部 (等价于 load.sh 的 tail-md5 模型)
  已验证:
    md5(d[0x29:0x64f97a])      = 3270001cf4839c14aaa367910ec2fdec  (rootfs 头所存)
    md5(d[0x64f99c:0x12599b6]) = e849a8a69b0ff56124e043e8d9675c3e  (moregafw 头所存)
    md5(d[0x12599dc:0x218f9f2]) = 9cf9245ccd2a3d057ae02a605e6c9e6c (尾部截断头所存)
用法: parse_recovery.py recovery.bin [--carve DIR]
"""
import hashlib, os, sys

def parse(path, carve=None):
    d = open(path, 'rb').read()
    print(f"file size: {len(d)} ({len(d):#x})")
    print(f"header: {d[:0x29]!r}")
    # 第一节
    name1 = d[0x29:0x29+23].split(b'\0')[0].decode()
    ln1 = int.from_bytes(d[0x40:0x43], 'big')
    sections = [dict(name=name1, hdr=0x00, data=0x43, ln=ln1, md5=None)]
    print(f"section1: name={name1} len3@0x40={ln1:#x} data@0x43")
    pos = 0x43 + ln1
    while pos + 60 <= len(d) and d[pos:pos+2] == b'\x00\x20':
        md5 = d[pos+2:pos+34].decode('ascii', 'replace')
        nm = d[pos+34:pos+57].split(b'\0')[0].decode('ascii', 'replace')
        ln = int.from_bytes(d[pos+57:pos+60], 'big')
        sections.append(dict(name=nm, hdr=pos, data=pos+60, ln=ln, md5=md5))
        print(f"section: name={nm} hdr@{pos:#x} data@{pos+60:#x} len={ln:#x}"
              f"{' (EOF截断)' if pos+60+ln > len(d) else ''} md5={md5}")
        pos = pos + 60 + ln
        if pos >= len(d):
            break
    print("\nmd5 chain verify (md5 in section N+1 header covers section N name..data):")
    for i in range(1, len(sections)):
        prev, cur = sections[i-1], sections[i]
        end = cur['hdr']          # 上一节数据末尾 = 下一节头
        h = hashlib.md5(d[prev['name_off']:end]).hexdigest() if 'name_off' in prev else None
        # name 起点: 第1节 0x29, 其余 = 头+34
        start = 0x29 if i == 1 else prev['hdr'] + 34
        h = hashlib.md5(d[start:end]).hexdigest()
        ok = h == cur['md5']
        print(f"  {prev['name']}: md5={h} stored={cur['md5']} {'OK' if ok else 'FAIL'}")
    if carve:
        os.makedirs(carve, exist_ok=True)
        for s in sections:
            out = os.path.join(carve, s['name'].replace('/', '_') + '.bin')
            open(out, 'wb').write(d[s['data']:s['data']+s['ln']])
            print(f"carved {out} ({s['ln']} bytes)")
    return sections

if __name__ == '__main__':
    carve = None
    if '--carve' in sys.argv:
        carve = sys.argv[sys.argv.index('--carve') + 1]
    parse(sys.argv[1], carve)
