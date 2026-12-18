#!/usr/bin/env bash
# build_rootfs_alpine.sh — 在 x86_64 Linux PC 上构建 Alpine armv7 (ARMv7 hard-float) rootfs
# 产物: ./rootfs-alpine-armv7.tar.gz  (含出厂携带的 ath6kl 驱动/固件 + 引导内核)
#
# 前置 (Debian/Ubuntu 示例):
#   sudo apt install qemu-user-static binfmt-support
#   # 确认 binfmt 注册: ls /proc/sys/fs/binfmt_misc/qemu-arm
#   # 需要外网访问 dl-cdn.alpinelinux.org
#
# 用法: ./build_rootfs_alpine.sh [ALPINE_VERSION]   # 默认 3.20.3
set -euo pipefail
cd "$(dirname "$0")"
ALPINE_VER="${1:-3.20.3}"
ARCH=armv7
ROOTFS="$PWD/build/alpine-rootfs"
OUT="$PWD/rootfs-alpine-armv7.tar.gz"

command -v qemu-arm-static >/dev/null || { echo "需要 qemu-arm-static (apt install qemu-user-static)"; exit 1; }
[ -d /proc/sys/fs/binfmt_misc ] || { echo "binfmt_misc 未挂载"; exit 1; }
ls /proc/sys/fs/binfmt_misc/qemu-arm >/dev/null 2>&1 || { echo "qemu-arm binfmt 未注册 (apt install binfmt-support)"; exit 1; }

mkdir -p build
TAR="alpine-minirootfs-${ALPINE_VER}-${ARCH}.tar.gz"
URL="https://dl-cdn.alpinelinux.org/alpine/v${ALPINE_VER%.*}/releases/${ARCH}/${TAR}"
if [ ! -f "build/$TAR" ]; then
  echo "下载 $URL"
  curl -fL -o "build/$TAR" "$URL" || {
    echo "下载失败。请到 https://dl-cdn.alpinelinux.org/alpine/ 查找最新 armv7 minirootfs 并重试"; exit 1; }
fi
rm -rf "$ROOTFS"; mkdir -p "$ROOTFS"
tar -xzf "build/$TAR" -C "$ROOTFS"

# 便于 chroot 执行 ARM 二进制
cp "$(command -v qemu-arm-static)" "$ROOTFS/usr/bin/"

# 仓库版本与下载版本一致 (chroot 内为单引号 heredoc, 故在此处写入)
ALPINE_BRANCH="v${ALPINE_VER%.*}"
cat > "$ROOTFS/etc/apk/repositories" <<EOF
https://dl-cdn.alpinelinux.org/alpine/${ALPINE_BRANCH}/main
https://dl-cdn.alpinelinux.org/alpine/${ALPINE_BRANCH}/community
EOF

# 携带出厂资产 (3.10.12 模块 + AR6004/AR3k 固件 + 引导内核)
mkdir -p "$ROOTFS/lib" "$ROOTFS/boot"
cp -a assets/lib/modules/. "$ROOTFS/lib/modules/"
cp -a assets/lib/firmware/. "$ROOTFS/lib/firmware/"
cp -a assets/boot/. "$ROOTFS/boot/"

# 绑定挂载供 chroot 使用
cleanup() {
  for m in proc sys dev dev/pts; do umount "$ROOTFS/$m" 2>/dev/null || true; done
}
trap cleanup EXIT
mount -t proc proc "$ROOTFS/proc"
mount -t sysfs sysfs "$ROOTFS/sys"
mount --bind /dev "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"

chroot "$ROOTFS" /bin/sh -eux <<'CHROOT'
apk update
apk add alpine-base openssh sudo wpa_supplicant wpa_supplicant-openrc \
        e2fsprogs e2fsprogs-extra util-linux htop vim curl ca-certificates tzdata \
        iproute2 iw

# 主机名 / 时区
echo supertube > /etc/hostname
ln -sf /usr/share/zoneinfo/Asia/Hong_Kong /etc/localtime

# 串口控制台 (ttyS0 115200)
grep -q '^ttyS0:' /etc/inittab || echo 'ttyS0::respawn:/sbin/getty -L ttyS0 115200 vt100' >> /etc/inittab

# 网络: eth0 DHCP + wlan0 示例
cat > /etc/network/interfaces <<'EOF'
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp

# --- WiFi (Atheros AR6004 USB, ath6kl) 示例: 取消注释并填写 ---
# auto wlan0
# iface wlan0 inet dhcp
#   pre-up wpa_supplicant -B -Dnl80211 -iwlan0 -c/etc/wpa_supplicant/wpa_supplicant.conf
#   post-down killall wpa_supplicant
EOF

# root 密码 (请尽快修改!)
echo 'root:gopro' | chpasswd
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config

# 开机加载出厂 WiFi 模块 (顺序敏感: compat -> cfg80211 -> ath6kl_usb)
cat > /etc/local.d/mods.start <<'EOF'
#!/bin/sh
insmod /lib/modules/3.10.12/AR6004/compat.ko 2>/dev/null
insmod /lib/modules/3.10.12/AR6004/cfg80211.ko 2>/dev/null
insmod /lib/modules/3.10.12/AR6004/ath6kl_usb.ko debug_quirks=0x800220 2>/dev/null
EOF
chmod +x /etc/local.d/mods.start

# WiFi 配置模板
cat > /etc/wpa_supplicant/wpa_supplicant.conf <<'EOF'
ctrl_interface=/var/run/wpa_supplicant
update_config=1
# network={
#   ssid="your-ssid"
#   psk="your-pass"
# }
EOF

# 服务
rc-update add sshd default
rc-update add local default
rc-update add networking default
rc-update add wpa_supplicant default 2>/dev/null || true

# 清理
rm -f /usr/bin/qemu-arm-static
apk cache clean 2>/dev/null || true
CHROOT

tar -czf "$OUT" -C "$ROOTFS" .
echo "=================================================="
echo "完成: $OUT ($(du -h "$OUT" | cut -f1))"
echo "下一步: sudo ./prepare_disk.sh /dev/sdX  (将该 tar 刷到硬盘)"
