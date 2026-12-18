#!/usr/bin/env python3
"""elf_deps.py <rootfs_dir> <binary_relpath> — 输出 ELF 可执行文件运行所需的全部库文件
(PT_INTERP + DT_NEEDED 传递闭包), 每行一个 rootfs 相对路径 (无前导 /)。

用于把 busybox 及其动态库从 rootfs 中抽出, 构建引导用的微型 squashfs。
用法: python3 elf_deps.py /path/to/rootfs bin/busybox
"""
import os
import struct
import sys


def parse_elf32(data):
    """返回 (interp, needed_list, loads, strtab_info) — 仅支持 ELF32"""
    if data[:4] != b"\x7fELF" or data[4] != 1:
        return None, None
    endian = "<" if data[5] == 1 else ">"
    e_phoff = struct.unpack_from(endian + "I", data, 28)[0]
    e_phentsize, e_phnum = struct.unpack_from(endian + "HH", data, 42)
    interp = None
    dynamic = None
    loads = []
    for i in range(e_phnum):
        o = e_phoff + i * e_phentsize
        (p_type, p_offset, p_vaddr, _p_paddr, p_filesz,
         _p_memsz, _p_flags, _p_align) = struct.unpack_from(endian + "8I", data, o)
        if p_type == 3:  # PT_INTERP
            interp = data[p_offset:p_offset + p_filesz].split(b"\0")[0].decode()
        elif p_type == 2:  # PT_DYNAMIC
            dynamic = (p_offset, p_filesz)
        elif p_type == 1:  # PT_LOAD
            loads.append((p_vaddr, p_offset, p_filesz))
    if dynamic is None:
        return interp, []

    def v2o(vaddr):
        for vv, vo, vf in loads:
            if vv <= vaddr < vv + vf:
                return vo + (vaddr - vv)
        return None

    # 读 dynamic 数组
    dyn = {}
    off, sz = dynamic
    entsize = 8  # ELF32 Dyn
    n = sz // entsize
    strtab_va = None
    needed_offs = []
    for i in range(n):
        d_tag, d_val = struct.unpack_from(endian + "II", data, off + i * entsize)
        if d_tag == 0:  # DT_NULL
            break
        if d_tag == 5:  # DT_STRTAB
            strtab_va = d_val
        elif d_tag == 1:  # DT_NEEDED
            needed_offs.append(d_val)
        elif d_tag == 10:  # DT_STRSZ
            strsz = d_val
    if strtab_va is None or not needed_offs:
        return interp, []
    strtab_o = v2o(strtab_va)
    if strtab_o is None:
        return interp, []
    needed = []
    for no in needed_offs:
        end = data.index(b"\0", strtab_o + no)
        needed.append(data[strtab_o + no:end].decode())
    return interp, needed


def find_in_root(root, name):
    """在 root 下按常见 lib 目录优先级查找文件名, 返回相对路径或 None"""
    base = name.lstrip("/")
    direct = os.path.join(root, base)
    if os.path.isfile(direct):
        return base
    candidates = []
    for libdir in ("lib", "usr/lib", "lib64", "usr/lib64"):
        # 含多级子目录 (如 arm-linux-gnueabihf), 深度 ≤ 3
        top = os.path.join(root, libdir)
        if not os.path.isdir(top):
            continue
        candidates.append(os.path.join(libdir, name))
        for dirpath, _dirnames, filenames in os.walk(top):
            if name in filenames:
                rel = os.path.relpath(os.path.join(dirpath, name), root)
                # 限制深度, 避免误匹配
                if rel.count(os.sep) <= 4:
                    candidates.append(rel)
    for rel in candidates:
        if os.path.isfile(os.path.join(root, rel)):
            return rel
    # 最后全盘兜底 (按文件名)
    for dirpath, _dirnames, filenames in os.walk(root):
        if name in filenames:
            return os.path.relpath(os.path.join(dirpath, name), root)
    return None


def closure(root, bin_rel):
    seen = []
    queue = [bin_rel]
    missing = []
    while queue:
        rel = queue.pop(0)
        if rel in seen:
            continue
        seen.append(rel)
        path = os.path.join(root, rel)
        try:
            with open(path, "rb") as f:
                data = f.read()
        except OSError:
            missing.append(rel)
            continue
        interp, needed = parse_elf32(data)
        if interp:
            r = find_in_root(root, interp)
            if r:
                queue.append(r)
            else:
                missing.append(interp)
        if needed:
            for lib in needed:
                r = find_in_root(root, lib)
                if r:
                    queue.append(r)
                else:
                    missing.append(lib)
    return seen, missing


def main():
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    root, bin_rel = sys.argv[1], sys.argv[2].lstrip("/")
    if not os.path.isfile(os.path.join(root, bin_rel)):
        print(f"找不到 {bin_rel}", file=sys.stderr)
        return 1
    files, missing = closure(root, bin_rel)
    for rel in files:
        print(rel)
    for m in missing:
        print(f"ERROR: 依赖未找到: {m}", file=sys.stderr)
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
