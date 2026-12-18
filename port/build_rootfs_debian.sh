#!/usr/bin/env bash
# build_rootfs_debian.sh — 在 x86_64 Linux PC 上构建 Debian bookworm armhf rootfs (sysvinit, 无 cgroup 依赖)
#
# 说明: 目标内核 3.10.12 未编译 CGROUPS/USER_NS/SECCOMP, 因此:
#   - 不用 systemd (Debian 默认) → 安装 sysvinit-core 替代
#   - 或直接用 build_rootfs_alpine.sh (Alpine/OpenRC, 推荐)
#
# 前置:
#   sudo apt install qemu-user-static binfmt-support debootstrap
#   需要外网 (deb.debian.org)
#
# 用法: ./build_rootfs_debian.sh
set -euo pipefail
cd "$(dirname "$0")"
ROOTFS="$PWD/build/debian-rootfs"
OUT="$PWD/rootfs-debian-armhf.tar.gz"

command -v qemu-arm-static >/dev/null || { echo "需要 qemu-arm-static"; exit 1; }
command -v debootstrap >/dev/null || { echo "需要 debootstrap"; exit 1; }

mkdir -p build
if [ ! -d "$ROOTFS/debootstrap" ]; then
  # 第一阶段 (只解包基础系统)
  debootstrap --arch=armhf --foreign --variant=minbase bookworm "$ROOTFS" http://deb.debian.org/debian
fi
cp "$(command -v qemu-arm-static)" "$ROOTFS/usr/bin/"

# 携带出厂资产
mkdir -p "$ROOTFS/lib" "$ROOTFS/boot"
cp -a assets/lib/modules/. "$ROOTFS/lib/modules/"
cp -a assets/lib/firmware/. "$ROOTFS/lib/firmware/"
cp -a assets/boot/. "$ROOTFS/boot/"

# 第二阶段
chroot "$ROOTFS" /debootstrap/debootstrap --second-stage

chroot "$ROOTFS" /bin/sh -eux <<'CHROOT'
export DEBIAN_FRONTEND=noninteractive
echo 'supertube' > /etc/hostname
cat > /etc/apt/sources.list <<'EOF'
deb http://deb.debian.org/debian bookworm main contrib non-free-firmware
deb http://deb.debian.org/debian bookworm-updates main contrib non-free-firmware
deb http://security.debian.org/debian-security bookworm-security main contrib non-free-firmware
EOF
apt-get update
# sysvinit 替换 systemd (3.10 无 cgroup)
apt-get install -y --no-install-recommends sysvinit-core || \
  apt-get install -y --no-install-recommends systemd-sysv || true
apt-get install -y --no-install-recommends \
  openssh-server sudo iproute2 ifupdown isc-dhcp-client wpasupplicant \
  e2fsprogs fdisk parted less vim htop curl ca-certificates tzdata iw

# 串口 getty
grep -q '^T0' /etc/inittab 2>/dev/null || cat >> /etc/inittab <<'EOF'
T0:23:respawn:/sbin/getty -L ttyS0 115200 vt100
EOF

# 网络
cat > /etc/network/interfaces <<'EOF'
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF

# root 密码与 ssh
echo 'root:gopro' | chpasswd
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config 2>/dev/null || true
echo 'PermitRootLogin yes' >> /etc/ssh/sshd_config

# WiFi 模块开机加载
cat > /etc/rc.local <<'EOF'
#!/bin/sh -e
insmod /lib/modules/3.10.12/AR6004/compat.ko 2>/dev/null || true
insmod /lib/modules/3.10.12/AR6004/cfg80211.ko 2>/dev/null || true
insmod /lib/modules/3.10.12/AR6004/ath6kl_usb.ko debug_quirks=0x800220 2>/dev/null || true
exit 0
EOF
chmod +x /etc/rc.local

rm -f /usr/bin/qemu-arm-static
apt-get clean
CHROOT

tar -czf "$OUT" -C "$ROOTFS" .
echo "=================================================="
echo "完成: $OUT ($(du -h "$OUT" | cut -f1))"
echo "下一步: sudo ./prepare_disk.sh /dev/sdX"
