#!/usr/bin/env bash
# prepare_disk.sh — PC 端刷盘 (完整引导链版)
#
# 引导链 (全部已实机验证/逆向确认):
#   U-Boot bootcmd=boot_hdd
#     → image0 扫描 @LBA 4096 (2 MiB): [name22=kernel_initrd][size4BE][uImage][md5尾34B]
#     → 失败则 image1 @LBA 335872 (164 MiB); 再失败进 NOR 恢复
#     → 出厂 initramfs (load.sh): mount /dev/sda1 → mount /mnt/esquash/supertube_rootfs.squash
#     → switch_root 进 bootstrap 层 (busybox + pivot 脚本)
#     → bootstrap pivot_root 到 sda1 上的 ext4 真实 rootfs → 真正的 /sbin/init
#
# 布局 (与出厂 prepare_sda.sh 一致: GPT + 保留区 ≥352MB):
#   GPT
#   [0 .. 352MiB)   保留: image0 @2MiB + image1 @164MiB (裸分段镜像, 不属于任何分区)
#   [352MiB .. ]    ext4 sda1: rootfs + supertube_rootfs.squash (引导层)
#
# 用法: sudo ./prepare_disk.sh /dev/sdX rootfs-alpine-armv7.tar.gz
set -euo pipefail
cd "$(dirname "$0")"

DEV="${1:-}"
TARBALL="${2:-}"
[ -n "$DEV" ] && [ -n "$TARBALL" ] || { echo "用法: sudo $0 /dev/sdX rootfs-alpine-armv7.tar.gz"; exit 1; }
[ -b "$DEV" ] || { echo "找不到块设备 $DEV"; exit 1; }
[ -f "$TARBALL" ] || { echo "找不到 $TARBALL (GitHub Release rootfs-latest 下载)"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "需要 root (sudo)"; exit 1; }
command -v mksquashfs >/dev/null || { echo "需要 mksquashfs (apt install squashfs-tools) — tarball 内无 squash 时用于现场兜底"; }
command -v python3 >/dev/null || { echo "需要 python3"; exit 1; }

# 危险操作确认 (防写错盘)
echo "目标整盘: $DEV"
lsblk -o NAME,SIZE,MODEL "$DEV" || true
echo "!!! 将销毁 $DEV 上全部数据 !!!"
printf '输入 YES 继续: '
read -r ans
[ "$ans" = "YES" ] || { echo "已取消"; exit 1; }

# 找分区节点 (磁盘可能已有分区在用, 先让内核重读)
set +e
partprobe "$DEV" 2>/dev/null || blockdev --rereadpt "$DEV" 2>/dev/null
set -e
sleep 1

PART="${DEV}1"
[ -b "$PART" ] || { echo "找不到分区节点 $PART"; exit 1; }

# 分区 GPT: [0..352MiB) 保留 (image0@2MiB, image1@164MiB), sda1=352MiB..end
echo "[1/5] GPT 分区 ..."
sgdisk -Z "$DEV" 2>/dev/null || true
sgdisk -n 1:352MiB:0 -t 1:8300 -c 1:goproroot "$DEV"
set +e
partprobe "$DEV" 2>/dev/null || blockdev --rereadpt "$DEV" 2>/dev/null
set -e
sleep 1
[ -b "$PART" ] || { echo "分区节点 $PART 未出现"; exit 1; }

echo "[2/5] 格式化 ext4 (关闭内核 3.10 不认识的新特性) ..."
# 实机教训: 新版 mkefs 默认 metadata_csum_seed(0x2000)/metadata_csum/64bit,
# 3.10 ext4 以 "unsupported optional features (2000)" 拒挂 → 启动失败。
# 回退链兼容不同版本 e2fsprogs (不认识 ^orphan_file 等旧版自动降级)。
mkfs.ext4 -F -O '^metadata_csum_seed,^metadata_csum,^64bit,^orphan_file' -L goproroot "$PART" \
  || mkfs.ext4 -F -O '^metadata_csum_seed,^metadata_csum,^64bit' -L goproroot "$PART" \
  || mkfs.ext4 -F -O '^metadata_csum_seed' -L goproroot "$PART" \
  || mkfs.ext4 -F -L goproroot "$PART"

echo "[3/5] 解包 rootfs ..."
MNT="$(mktemp -d)"
mount "$PART" "$MNT"
if ! tar -xzf "$TARBALL" -C "$MNT"; then
  echo "tar 失败, 卸载并中止"; umount "$MNT" || true; rmdir "$MNT"; exit 1
fi

# docroot 权限加固 (与构建端一致): lighttpd 非 root 读取, 防 403 Forbidden
chmod -R a+rX "$MNT/var/www" 2>/dev/null || true
chmod a+rX "$MNT/var" 2>/dev/null || true

# 引导内核兜底 (U-Boot boots 手动回退路径)
if [ ! -f "$MNT/boot/uImage_arm_gz" ]; then
  echo "[3/5] 包内无 /boot/uImage_arm_gz, 放入 port/assets 内核"
  mkdir -p "$MNT/boot"
  cp assets/boot/uImage_arm_gz "$MNT/boot/uImage_arm_gz"
fi

# 引导层 squashfs: 优先用构建脚本已打包进 tarball 的; 否则现场构建 (需 mksquashfs)
if [ ! -f "$MNT/supertube_rootfs.squash" ]; then
  echo "[3/5] tarball 内无 supertube_rootfs.squash, 现场构建引导层 ..."
  command -v mksquashfs >/dev/null || { echo "需要 mksquashfs: apt install squashfs-tools"; umount "$MNT"; rmdir "$MNT"; exit 1; }
  STAGE="$(mktemp -d)"
  mkdir -p "$STAGE"/bin "$STAGE"/sbin "$STAGE"/lib "$STAGE"/etc "$STAGE"/proc \
           "$STAGE"/sys "$STAGE"/dev "$STAGE"/mnt/newroot "$STAGE"/tmp "$STAGE"/root \
           "$STAGE"/var "$STAGE"/run
  cp -a "$MNT/bin/busybox" "$STAGE/bin/busybox"
  DEPS=$(python3 elf_deps.py "$MNT" bin/busybox)
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    mkdir -p "$STAGE/$(dirname "$rel")"
    cp -a "$MNT/$rel" "$STAGE/$rel"
  done <<< "$DEPS"
  while IFS= read -r a; do
    if [ -n "$a" ]; then ln -sf busybox "$STAGE/bin/$a"; fi
  done < assets/bootstrap/applets
  cp assets/bootstrap/init "$STAGE/sbin/init"
  chmod 0755 "$STAGE/sbin/init"
  mksquashfs "$STAGE" "$MNT/supertube_rootfs.squash" -comp gzip -noappend -all-root >/dev/null
  rm -rf "$STAGE"
  echo "[3/5] 引导层已构建: $(du -h "$MNT/supertube_rootfs.squash" | cut -f1)"
fi

# 备好三段链的源文件, 然后卸载
# 三段链 (load.sh 的 load() 硬性要求, 缺一段即重启循环):
#   kernel_initrd = uImage | rootfs = 引导层 squash (load.sh 会 cp 到盘上) | moregafw_tar = 占位空 tar
# md5 规则 (U-Boot boot_hdd 与 load.sh 一致, 由 recovery.bin 三个分段实测确认):
#   tail md5 = md5(26字节分段头 + 载荷), 尾部 = [u16BE 0x0020][md5hex32]
UIMG_TMP="$(mktemp)"; SQ_TMP="$(mktemp)"; MG_TMP="$(mktemp)"; IMG_TMP="$(mktemp)"
cp "$MNT/boot/uImage_arm_gz" "$UIMG_TMP"
cp "$MNT/supertube_rootfs.squash" "$SQ_TMP"
tar -cf "$MG_TMP" -T /dev/null          # moregafw 占位 (load.sh 只解出移入 /dev, 内容不限)
sync
umount "$MNT"
rmdir "$MNT"

echo "[4/5] 写入三段引导镜像 image0 @2MiB + image1 @164MiB ..."
python3 - "$UIMG_TMP" "$SQ_TMP" "$MG_TMP" > "$IMG_TMP" <<'PYEOF'
import struct, hashlib, sys

def section(name: bytes, data: bytes) -> bytes:
    head = name.ljust(22, b'\0') + struct.pack('>I', len(data))
    # md5 覆盖 head+data (recovery.bin 实测: 与 U-Boot 日志三个哈希逐一吻合)
    return head + data + struct.pack('>H', 32) + hashlib.md5(head + data).hexdigest().encode()

u, sq, mg = (open(a, 'rb').read() for a in sys.argv[1:4])
chain = section(b'kernel_initrd', u) + section(b'rootfs', sq) + section(b'moregafw_tar', mg)
if len(chain) > 167772160:
    sys.exit("chain too large (>160MiB)")
sys.stdout.buffer.write(chain)
PYEOF
dd if="$IMG_TMP" of="$DEV" bs=512 seek=4096    conv=notrunc status=none
dd if="$IMG_TMP" of="$DEV" bs=512 seek=335872  conv=notrunc status=none
rm -f "$UIMG_TMP" "$SQ_TMP" "$MG_TMP"

echo "[5/5] 回读校验 (逐段解析 + md5 重算) ..."
python3 - "$DEV" <<'PYEOF'
import struct, hashlib, sys

def verify(path, base, expect):
    with open(path, 'rb') as f:
        f.seek(base)
        # 逐段走链
        off = 0
        got = []
        while len(got) < 3:
            f.seek(base + off)
            head = f.read(26)
            if len(head) < 26:
                break
            name = head[:22].rstrip(b'\0')
            size = struct.unpack('>I', head[22:26])[0]
            if not name or size == 0 or size > 167772160:
                break
            f.seek(base + off + 26)
            data = f.read(size)
            tail = f.read(34)
            flag = struct.unpack('>H', tail[:2])[0]
            md5hex = tail[2:].decode(errors='replace')
            ok = (flag == 0x20 and hashlib.md5(head + data).hexdigest() == md5hex)
            got.append((name.decode(errors='replace'), size, ok))
            off += 26 + size + 34
        # uImage magic 位于 kernel 段载荷起始
        f.seek(base + 26)
        magic = f.read(4)
        uok = magic == b'\x27\x05\x19\x56'
        names_ok = [g[0] for g in got] == expect and all(g[2] for g in got) and uok
        detail = ' | '.join(f"{n}({s}{'✓' if o else '✗'})" for n, s, o in got)
        print(f"  @LBA {base//512}: {detail} uImage_magic={'OK' if uok else 'FAIL'}")
        return bool(names_ok) and len(got) == 3

ok = True
for base in (4096 * 512, 335872 * 512):
    ok = verify(sys.argv[1], base, ['kernel_initrd', 'rootfs', 'moregafw_tar']) and ok
if not ok:
    sys.exit("verify FAILED")
print("三段镜像校验通过 (name/size/md5(head+data)/uImage magic 全部 OK)")
PYEOF
rm -f "$IMG_TMP"

echo ""
echo "=== 完成 ==="
echo "布局: 保留区[0..352MiB) image0@2MiB+image1@164MiB | sda1 ext4@352MiB (rootfs+squash引导层)"
echo "装盘后直接接设备串口上电, 预期日志见 port/README.md §2.3"
