#!/usr/bin/env python3
"""crc32_solve.py - 当 uImage 载荷有未知字节时, 用 CRC32 的 GF(2) 线性性求解
(本仓库 8mb 转换中 flash @0x4ad611 缺 4 字节, 解得 99 89 ba e1, 使 dcrc 0x37b27ba2 匹配)
用法: crc32_solve.py <payload_with_N_one_zero_bytes> <target_crc32_hex> <n_missing>
输出: 每个缺失位置的字节值 (仿射线性: crc = A*x + b, 对 8N 位高斯消元)
"""
import sys, zlib

def crc_partial(data, mask):
    """计算 base crc, mask=1 的位置字节视为 0 并记录其影响.
    返回 (b, cols) 其中 crc(x) = b ^ sum_j x_j * col_j (xor 组合)."""
    # 逐位: crc 递推 linear over GF(2). 用 8N 个单位向量太慢(N=4 -> 32 次全算, 可接受)
    nbits = mask.bit_count() * 8
    base = zlib.crc32(bytes(0 if mask >> (i*8) & 1 else b for i, b in enumerate(data)))
    cols = []
    for i in range(len(data)):
        if mask >> i & 1:
            for bit in range(8):
                d2 = bytearray(data)
                d2[i] = 1 << bit
                c = zlib.crc32(bytes(d2))
                cols.append(c ^ base)
    return base, cols

def solve(data, mask, target):
    b, cols = solve_cols = crc_partial(data, mask)
    n = len(cols)
    # 高斯消元解 (cols · x) = b ^ target  over GF(2), 每列 32 位方程组
    # 增广矩阵: n 未知数, 32 方程 -> 但 crc 输出 32 位, n 通常 <=32
    # 构造 32 x (n+1)
    rows = [0] * 32          # rows[k] bit j = col_j 的第 k 位
    for j, c in enumerate(cols):
        for k in range(32):
            if c >> k & 1:
                rows[k] |= 1 << j
    rhs = (b ^ target)
    for k in range(32):
        if rhs >> k & 1:
            rows[k] |= 1 << n          # 增广位
    # 消元
    piv = []
    r = 0
    for col in range(n):
        sel = None
        for i in range(r, 32):
            if rows[i] >> col & 1:
                sel = i
                break
        if sel is None:
            continue
        rows[r], rows[sel] = rows[sel], rows[r]
        for i in range(32):
            if i != r and rows[i] >> col & 1:
                rows[i] ^= rows[r]
        piv.append(col)
        r += 1
        if r == 32:
            break
    # 检查一致性
    for i in range(r, 32):
        if rows[i] >> n & 1:
            sys.exit("no solution (inconsistent)")
    x = [0] * n
    for i, col in enumerate(piv):
        x[col] = rows[i] >> n & 1
    # 组装字节
    out = bytearray(len(data))
    bits = []
    for j, v in enumerate(x):
        if v:
            bits.append(j)
    val = 0
    for j in bits:
        val |= 1 << j
    bi = 0
    res = bytearray(data)
    for i in range(len(data)):
        if mask >> i & 1:
            b = 0
            for k in range(8):
                if val >> (bi*8 + k) & 1:
                    b |= 1 << k
            res[i] = b
            bi += 1
    return bytes(res)

if __name__ == '__main__':
    # demo: 自造测试
    data = bytearray(b'HELLO WORLD' * 4)
    target = zlib.crc32(bytes(data))
    # 抹掉 4 字节
    for i in (5, 13, 20, 30):
        data[i] = 0
    mask = 0
    for i in (5, 13, 20, 30):
        mask |= 1 << i
    fixed = solve(bytes(data), mask, target)
    print("recovered:", fixed[5], fixed[13], fixed[20], fixed[30])
    assert fixed == bytes(bytearray(b'HELLO WORLD' * 4))
    print("self-test OK")
