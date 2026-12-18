#!/usr/bin/env bash
# prepare_disk.sh — 在 PC 上把一块空盘 (SATA SSD/HDD 或 USB 移动盘) 刷成设备可启动盘
#
# 布局 (与出厂 prepare_sda.sh 一致):
#   GPT 分区表
#   [0 .. 352MiB)      保留区 (固件 A/B 槽: 2MiB 处 FW1, 164MiB 处 FW2 — 不格式化)
#   [352MiB .. end)    ext4 分区 1 = 新系统 rootfs (含 /boot/uImage_arm_gz)
#
# 用法: sudo ./prepare_disk.sh /dev/sdX rootfs-alpine-armv7.tar.gz
#   !! 会抹掉目标盘全部数据, 脚本有多重确认 !!
set -euo pipefail
cd "$(dirname "$0")"

DEV="${1:-}"
TARBALL="${2:-}"
[ -n "$DEV" ] && [ -n "$TARBALL" ] || { echo "用法: sudo $0 /dev/sdX rootfs-*.tar.gz"; exit 1; }
[ -b "$DEV" ] || { echo "$DEV 不是块设备"; exit 1; }
[ -f "$TARBALL" ] || { echo "找不到 rootfs 包: $TARBALL"; exit 1; }
case "$DEV" in /dev/sd[a-z]|/dev/mmcblk[0-9]|/dev/nvme[0-9]n[0-9]) ;; *)
  echo "拒绝操作的设备名: $DEV"; exit 1;; esac
for p in "$DEV"*; do mount | grep -q "^$p " && { echo "$p 已挂载, 先卸载"; exit 1; }; done
echo "!! 即将抹除 $DEV 上全部数据 !!"
read -r -p "输入盘符确认 (例如 $(basename "$DEV")): " ans
[ "$ans" = "$(basename "$DEV")" ] || { echo "已取消"; exit 1; }

# 分区: GPT, 1个分区从 352MiB 起 (保留区留给固件槽)
if command -v parted >/dev/null; then
  parted -s "$DEV" mklabel gpt
  parted -s "$DEV" mkpart primary ext4 352MiB 100%
else
  sfdisk "$DEV" <<EOF
label: gpt
start=352MiB, type=0FC63DAF-8483-4772-8E743320F4F32C84, name=rootfs
EOF
fi
sleep 1
PART="${DEV}1"
[ -b "$PART" ] || PART="${DEV}p1"
[ -b "$PART" ] || { echo "分区 $PART 未出现"; exit 1; }

mkfs.ext4 -F -L goproroot "$PART"

MNT=$(mktemp -d)
mount "$PART" "$MNT"
tar -xzf "$TARBALL" -C "$MNT"
# 兜底: 若包里没有引导内核, 从 assets 拷
if [ ! -f "$MNT/boot/uImage_arm_gz" ]; then
  mkdir -p "$MNT/boot"
  cp assets/boot/uImage_arm_gz "$MNT/boot/"
fi
sync
umount "$MNT"; rmdir "$MNT"
echo "=================================================="
echo "完成: $DEV 已可插入设备使用"
echo "  - 保留区 0-352MiB 未格式化 (固件 A/B 槽)"
echo "  - $PART = ext4 rootfs (label goproroot), 含 /boot/uImage_arm_gz"
echo "  上电后 U-Boot 走 boots → 内核 initramfs → switch_root 到本系统"
echo "  默认登录: root / gopro   串口 ttyS0 115200"
