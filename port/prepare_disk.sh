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

echo "[2/5] 格式化 ext4 (与出厂 prepare_sda.sh 同为 ext4) ..."
mkfs.ext4 -F -L goproroot "$PART"

echo "[3/5] 解包 rootfs ..."
MNT="$(mktemp -d)"
mount "$PART" "$MNT"
if ! tar -xzf "$TARBALL" -C "$MNT"; then
  echo "tar 失败, 卸载并中止"; umount "$MNT" || true; rmdir "$MNT"; exit 1
fi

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
  for a in sh mount umount mkdir pivot_root switch_root echo sleep cat ln ps kill grep sed; do
    ln -sf busybox "$STAGE/bin/$a"
  done
  cp assets/bootstrap/init "$STAGE/sbin/init"
  chmod 0755 "$STAGE/sbin/init"
  mksquashfs "$STAGE" "$MNT/supertube_rootfs.squash" -comp gzip -noappend -all-root >/dev/null
  rm -rf "$STAGE"
  echo "[3/5] 引导层已构建: $(du -h "$MNT/supertube_rootfs.squash" | cut -f1)"
fi

# 备好内核分段镜像的源文件, 然后卸载
UIMG_TMP="$(mktemp)"
cp "$MNT/boot/uImage_arm_gz" "$UIMG_TMP"
sync
umount "$MNT"
rmdir "$MNT"

echo "[4/5] 写入引导分段镜像 image0 @2MiB + image1 @164MiB ..."
python3 - "$UIMG_TMP" > "$UIMG_TMP.section" <<'PYEOF'
import struct, hashlib, sys
u = open(sys.argv[1], 'rb').read()
if len(u) > 167772160 - 60:
    sys.exit("uImage too large")
sec = b'kernel_initrd'.ljust(22, b'\0')
sec += struct.pack('>I', len(u))
sec += u
sec += struct.pack('>H', 32)
sec += hashlib.md5(u).hexdigest().encode()
sys.stdout.buffer.write(sec)
PYEOF
dd if="$UIMG_TMP.section" of="$DEV" bs=512 seek=4096    conv=notrunc status=none
dd if="$UIMG_TMP.section" of="$DEV" bs=512 seek=335872  conv=notrunc status=none
rm -f "$UIMG_TMP" "$UIMG_TMP.section"

echo "[5/5] 回读校验 ..."
python3 - "$DEV" <<'PYEOF'
import struct, sys
with open(sys.argv[1], 'rb') as f:
    for off in (4096 * 512, 335872 * 512):
        f.seek(off)
        head = f.read(26)
        name = head[:22].rstrip(b'\0')
        size = struct.unpack('>I', head[22:26])[0]
        magic = f.read(4)
        ok = name == b'kernel_initrd' and size > 0 and magic == b'\x27\x05\x19\x56'
        print(f"  @LBA {off//512}: name={name.decode()} size={size} magic={magic.hex()} {'OK' if ok else 'FAIL'}")
        if not ok:
            sys.exit("verify FAILED")
print("引导镜像校验通过")
PYEOF

echo ""
echo "=== 完成 ==="
echo "布局: 保留区[0..352MiB) image0@2MiB+image1@164MiB | sda1 ext4@352MiB (rootfs+squash引导层)"
echo "装盘后直接接设备串口上电, 预期日志见 port/README.md §2.3"
