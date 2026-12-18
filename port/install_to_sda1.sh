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
# 本脚本同时写入 boot_hdd 需要的 image0/image1 引导分段 (kernel_initrd 段 @2MiB/164MiB)。
#
# 用法: install_to_sda1.sh <rootfs.tar.gz> [目标分区, 默认 /dev/sda1]
set -e
TGZ="${1:?用法: install_to_sda1.sh <rootfs.tar.gz> [分区]}"
DEV="${2:-/dev/sda1}"

[ -f "$TGZ" ] || { echo "找不到 $TGZ"; exit 1; }
[ -b "$DEV" ] || { echo "找不到块设备 $DEV"; exit 1; }
DISK=$(echo "$DEV" | sed 's/[0-9]*$//')
[ -b "$DISK" ] || { echo "推不出整盘 $DISK"; exit 1; }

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

# 引导层 squashfs 检查 (出厂 initramfs switch_root 必需)
if [ ! -f /newroot/supertube_rootfs.squash ]; then
  echo "警告: 包内无 supertube_rootfs.squash — boot 会在 load.sh 处失败, 请用含该文件的 tarball"
fi

# 写入 boot_hdd 需要的 image0/image1 分段镜像 (kernel_initrd 段)
UIMG=/newroot/boot/uImage_arm_gz
if [ -f "$UIMG" ]; then
  echo "写入引导分段 image0/image1 ..."
  SZ=$(wc -c < "$UIMG")
  MD5=$(md5sum "$UIMG" | cut -d' ' -f1)
  {
    printf 'kernel_initrd'
    printf '\0\0\0\0\0\0\0\0\0'                 # name 填充到 22 字节
    printf "$(printf '\\%03o\\%03o\\%03o\\%03o' $((SZ >> 24 & 255)) $((SZ >> 16 & 255)) $((SZ >> 8 & 255)) $((SZ & 255)))"  # size BE
    cat "$UIMG"
    printf '\0\040'                             # tail: u16 BE 0x0020
    printf '%s' "$MD5"                          # tail: md5 hex32
  } > /tmp/image_section.bin
  dd if=/tmp/image_section.bin of="$DISK" bs=512 seek=4096   conv=notrunc 2>/dev/null
  dd if=/tmp/image_section.bin of="$DISK" bs=512 seek=335872 conv=notrunc 2>/dev/null
  rm -f /tmp/image_section.bin
  echo "引导分段已写入 $DISK (4096/335872 扇区)"
else
  echo "警告: 无内核文件, 跳过 image0/image1 写入"
fi

umount /newroot
echo "完成。重启后应进入新系统 (root/gopro, 串口 ttyS0 115200)。"
