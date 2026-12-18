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

# 写入 boot_hdd 需要的 image0/image1 三段链镜像
# (kernel_initrd + rootfs + moregafw_tar, 缺一段 load.sh 会重启循环;
#  尾部 md5 = md5(26字节头+载荷) — U-Boot/load.sh 统一规则)
UIMG=/newroot/boot/uImage_arm_gz
SQ=/newroot/supertube_rootfs.squash
if [ -f "$UIMG" ] && [ -f "$SQ" ]; then
  echo "写入三段引导镜像 image0/image1 ..."
  # moregafw 占位: 空 tar (load.sh 只解出移入 /dev)
  mkdir -p /tmp/mgdir
  tar -cf /tmp/moregafw.tar -C /tmp/mgdir . 2>/dev/null || printf 'placeholder' > /tmp/moregafw.tar

  # mksec <name> <datafile> <outfile> — 拼一个分段 (head+data md5)
  mksec() {
    _name="$1"; _data="$2"; _out="$3"
    _sz=$(wc -c < "$_data")
    {
      printf '%s' "$_name"
      _pad=$((22 - ${#_name}))
      while [ "$_pad" -gt 0 ]; do printf '\0'; _pad=$((_pad - 1)); done
      printf "$(printf '\\%03o\\%03o\\%03o\\%03o' $((_sz >> 24 & 255)) $((_sz >> 16 & 255)) $((_sz >> 8 & 255)) $((_sz & 255)))"
      cat "$_data"
    } > "$_out.h"
    _md5=$(md5sum "$_out.h" | cut -d' ' -f1)     # md5(head+data)
    { cat "$_out.h"; printf '\0\040'; printf '%s' "$_md5"; } > "$_out"
    rm -f "$_out.h"
  }

  mksec kernel_initrd "$UIMG" /tmp/sec1.bin
  mksec rootfs        "$SQ"   /tmp/sec2.bin
  mksec moregafw_tar  /tmp/moregafw.tar /tmp/sec3.bin
  cat /tmp/sec1.bin /tmp/sec2.bin /tmp/sec3.bin > /tmp/image_chain.bin
  dd if=/tmp/image_chain.bin of="$DISK" bs=512 seek=4096   conv=notrunc 2>/dev/null
  dd if=/tmp/image_chain.bin of="$DISK" bs=512 seek=335872 conv=notrunc 2>/dev/null
  rm -f /tmp/sec1.bin /tmp/sec2.bin /tmp/sec3.bin /tmp/image_chain.bin /tmp/moregafw.tar
  rmdir /tmp/mgdir 2>/dev/null || true
  echo "三段镜像已写入 $DISK (4096/335872 扇区)"
elif [ -f "$UIMG" ]; then
  echo "警告: 无 $SQ — 跳过镜像写入 (load.sh 会因缺 rootfs 段重启循环)"
else
  echo "警告: 无内核文件, 跳过 image0/image1 写入"
fi

umount /newroot
echo "完成。重启后应进入新系统 (root/gopro, 串口 ttyS0 115200)。"
