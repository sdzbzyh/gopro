#!/bin/sh
# install_to_sda1.sh — (设备端备选) 在恢复 initramfs shell 里把 rootfs 装进已分区的磁盘
#
# 场景: 不方便把盘拔到 PC 上时, 通过 TFTP/nc 把 rootfs tarball 送进设备再安装。
# 前置:
#   1. 盘已在 PC 上分好 GPT + ext4 分区 (跑过 prepare_disk.sh 的分区步骤, 或任意 ext4 分区)
#   2. 设备串口进入 shell (bootargs 加 shell=shell, 或恢复模式 initramfs shell)
#   3. 网络已通 (udhcpc eth0), tarball 可达:
#        tftp -g -r rootfs-alpine-armv7.tar.gz <PC_IP>   (busybox tftp)
#        或 PC 端: python3 -m http.server 8000  →  wget http://<PC_IP>:8000/xxx (若 busybox 含 wget)
#        或 nc: PC: cat file | nc -l -p 9999  →  设备: nc <PC_IP> 9999 > /tmp/rootfs.tar.gz
#
# 用法: install_to_sda1.sh <rootfs.tar.gz> [目标分区, 默认 /dev/sda1]
set -e
TGZ="${1:?用法: install_to_sda1.sh <rootfs.tar.gz> [分区]}"
DEV="${2:-/dev/sda1}"

[ -f "$TGZ" ] || { echo "找不到 $TGZ"; exit 1; }
[ -b "$DEV" ] || { echo "找不到块设备 $DEV"; exit 1; }

# 必须是 ext4/ext2 (已在 PC 端格式化)
mkdir -p /newroot
mount "$DEV" /newroot || { echo "挂载 $DEV 失败 (是否已格式化 ext4?)"; exit 1; }

# 若已有系统, 备份旧内容 (改名保留, 不删除)
if [ -e /newroot/sbin/init ] || [ -e /newroot/etc ]; then
  BAK="/newroot/old_root_$(date +%Y%m%d%H%M%S)"
  echo "检测到已有系统, 备份到 $BAK"
  mkdir -p "$BAK"
  for d in bin etc lib sbin usr var root home opt tmp boot; do
    [ -e "/newroot/$d" ] && mv "/newroot/$d" "$BAK/" 2>/dev/null || true
  done
fi

echo "解包 rootfs ..."
tar -xzf "$TGZ" -C /newroot
sync

# 引导内核兜底
if [ ! -f /newroot/boot/uImage_arm_gz ]; then
  echo "警告: 包内无 /boot/uImage_arm_gz — 请手动放入, 否则 U-Boot boots 路径无法启动"
fi

umount /newroot
echo "完成。重启后应进入新系统 (root/gopro, 串口 ttyS0 115200)。"
