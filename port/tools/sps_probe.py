#!/usr/bin/env python3
"""H.264 裸流 (Annex-B) SPS 探针: profile/level/分辨率/fps + NAL 统计.
用法: python3 sps_probe.py 文件.avc
"""
import sys
from collections import Counter


def nalu_list(buf):
    starts = []  # (payload_off, startcode_off)
    i, n = 0, len(buf)
    while i + 3 < n:
        if buf[i] == 0 and buf[i + 1] == 0:
            if buf[i + 2] == 1:
                starts.append((i + 3, i)); i += 3; continue
            if i + 4 < n and buf[i + 2] == 0 and buf[i + 3] == 1:
                starts.append((i + 4, i)); i += 4; continue
        i += 1
    out = []
    for k, (p, s) in enumerate(starts):
        end = starts[k + 1][1] if k + 1 < len(starts) else n
        if p < end:
            out.append(buf[p:end])
    return out


class Bits:
    def __init__(self, data):
        self.data = data
        self.bit = 0

    def u(self, n):
        v = 0
        for _ in range(n):
            if self.bit // 8 >= len(self.data):
                raise EOFError
            v = (v << 1) | ((self.data[self.bit // 8] >> (7 - self.bit % 8)) & 1)
            self.bit += 1
        return v

    def ue(self):
        z = 0
        while self.u(1) == 0:
            z += 1
            if z > 31:
                raise ValueError("bad ue")
        return (1 << z) - 1 + self.u(z)

    def se(self):
        v = self.ue()
        return (-1) ** (v + 1) * ((v + 1) // 2)


def rbsp(nal):
    out = bytearray()
    i = 0
    while i < len(nal):
        if i + 2 < len(nal) and nal[i] == 0 and nal[i + 1] == 0 and nal[i + 2] == 3:
            out += b"\x00\x00"
            i += 3
        else:
            out.append(nal[i])
            i += 1
    return bytes(out)


def parse_sps(nal):
    b = Bits(rbsp(nal[1:]))
    profile = b.u(8)
    constraints = b.u(8)
    level = b.u(8)
    b.ue()
    chroma = 1
    if profile in (100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135):
        chroma = b.ue()
        if chroma == 3:
            b.u(1)
        b.ue(); b.ue()
        b.u(1)
        if b.u(1):
            n = 12 if chroma != 3 else 8
            for i in range(n):
                if b.u(1):
                    size = 16 if i < 6 else 64
                    last = nxt = 8
                    for _ in range(size):
                        if nxt != 0:
                            nxt = (last + b.se() + 256) % 256
                        last = nxt or last
    b.ue()  # log2_max_frame_num
    poc = b.ue()
    if poc == 0:
        b.ue()
    elif poc == 1:
        b.u(1); b.se(); b.se()
        for _ in range(b.ue()):
            b.se()
    b.ue()  # max_num_ref_frames
    b.u(1)
    w = b.ue()
    h = b.ue()
    frame_mbs = b.u(1)
    if not frame_mbs:
        b.u(1)
    b.u(1)
    crop = b.u(1)
    cl = cr = ct = cb = 0
    if crop:
        cl, cr, ct, cb = b.ue(), b.ue(), b.ue(), b.ue()
    width = w * 16
    height = h * 16 * (2 - frame_mbs)
    sub_w, sub_h = (2, 2) if chroma == 1 else ((1, 1) if chroma == 0 else (2, 1))
    width -= (cl + cr) * sub_w
    height -= (ct + cb) * sub_h * (2 - frame_mbs)
    fps = None
    if b.u(1):  # vui_parameters_present
        if b.u(1):
            t = b.u(8)
            if t == 255:
                b.u(16); b.u(16)
        if b.u(1):
            b.u(1)
        if b.u(1):
            b.u(3); b.u(1)
            if b.u(1):
                b.u(24)
        if b.u(1):
            b.ue(); b.ue()
        if b.u(1):
            num = b.u(32)
            ts = b.u(32)
            b.u(1)
            if num:
                fps = ts / (2 * num)
    return profile, constraints, level, width, height, fps, chroma


PROFILES = {66: "Baseline", 77: "Main", 88: "Extended", 100: "High",
            110: "High10", 122: "High422", 244: "High444"}


def main(path):
    buf = open(path, "rb").read()
    nals = nalu_list(buf)
    if not nals:
        print("没有找到 Annex-B NALU (可能不是裸流/AVCC 封装)")
        return 1
    hist = Counter((n[0] & 0x1F) for n in nals if n)
    print(f"文件: {path}  大小: {len(buf)} 字节  NALU 总数: {len(nals)}")
    names = {1: "P/B-slice", 5: "IDR", 6: "SEI", 7: "SPS", 8: "PPS", 9: "AUD"}
    print("NAL 统计: " + ", ".join(
        f"{names.get(t, t)}={c}" for t, c in sorted(hist.items())))
    for nal in nals:
        if nal and (nal[0] & 0x1F) == 7:
            try:
                profile, cons, level, w, h, fps, chroma = parse_sps(nal)
            except Exception as e:
                print(f"SPS 解析失败: {e}")
                return 1
            pname = PROFILES.get(profile, f"profile_{profile}")
            if profile == 66 and (cons & 0x80):
                pname = "Constrained Baseline"
            print(f"SPS: profile={pname} ({profile})  constraint_flags=0x{cons:02x}"
                  f"  level={level/10:.1f}  chroma_format_idc={chroma}")
            print(f"分辨率: {w}x{h}   fps: {fps if fps else 'VUI 无 timing (未知)'}")
            print(f"\n→ vdec 建议: confvdec -d vdec -r {w} {h} -f "
                  f"{'8' if w * h <= 1920 * 1080 else 10} -c 0")
            return 0
    print("未找到 SPS (NAL type 7)")
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "input.avc"))
