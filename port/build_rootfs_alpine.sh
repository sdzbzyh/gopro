#!/usr/bin/env bash
# build_rootfs_alpine.sh — 在 x86_64 Linux PC (或 GitHub Actions) 上构建 Alpine armv7 rootfs
# 产物: ./rootfs-alpine-armv7.tar.gz
#   含: 出厂 ath6kl 驱动/固件 + 引导内核 + 负载软件 (samba/aria2/lighttpd/minidlna/ffmpeg)
#       + Web 界面 (aria2 前端 @80, filemanager @8080) + SSH (root/gopro)
#
# 前置 (Debian/Ubuntu/CI):
#   sudo apt install qemu-user-static binfmt-support curl python3 unzip
#   需要外网: dl-cdn.alpinelinux.org, api.github.com
#
# 用法: ./build_rootfs_alpine.sh [ALPINE_VERSION|latest]   # 默认 latest (自动探测最新稳定版)
set -euo pipefail
cd "$(dirname "$0")"
ARCH=armv7
ROOTFS="$PWD/build/alpine-rootfs"
OUT="$PWD/rootfs-alpine-armv7.tar.gz"
ALPINE_VER="${1:-latest}"

# 找 ARM 解释器 (兼容旧包 qemu-user-static 的 qemu-arm-static 与 Ubuntu 26.04 qemu-user 的 qemu-arm)
QEMU_ARM="$(command -v qemu-arm-static 2>/dev/null || command -v qemu-arm 2>/dev/null || true)"
[ -n "$QEMU_ARM" ] || { echo "需要 qemu ARM 解释器: apt install qemu-user-static 或 qemu-user qemu-user-binfmt"; exit 1; }
[ -d /proc/sys/fs/binfmt_misc ] || { echo "binfmt_misc 未挂载"; exit 1; }
ls /proc/sys/fs/binfmt_misc/qemu-arm >/dev/null 2>&1 || { echo "qemu-arm binfmt 未注册 (apt install binfmt-support 或 qemu-user-binfmt)"; exit 1; }
command -v curl >/dev/null || { echo "需要 curl"; exit 1; }
command -v python3 >/dev/null || { echo "需要 python3"; exit 1; }
command -v mksquashfs >/dev/null || { echo "需要 mksquashfs (apt install squashfs-tools / apk add squashfs-tools)"; exit 1; }

mkdir -p build

# --- 确定版本与 minirootfs 文件名 ---
if [ "$ALPINE_VER" = "latest" ]; then
  echo "探测 latest-stable minirootfs ..."
  YAML="$(curl -fsSL --max-time 60 \
    "https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/${ARCH}/latest-releases.yaml" || true)"
  TAR="$(printf '%s' "$YAML" | grep -oE "alpine-minirootfs-[0-9]+\.[0-9]+\.[0-9]+-${ARCH}\.tar\.gz" | head -n1 || true)"
  if [ -z "$TAR" ]; then echo "探测失败, 请显式指定版本: $0 3.24.0"; exit 1; fi
  ALPINE_VER="${TAR#alpine-minirootfs-}"; ALPINE_VER="${ALPINE_VER%-${ARCH}.tar.gz}"
  BRANCH="v${ALPINE_VER%.*}"
else
  BRANCH="v${ALPINE_VER%.*}"
  TAR="alpine-minirootfs-${ALPINE_VER}-${ARCH}.tar.gz"
fi
URL="https://dl-cdn.alpinelinux.org/alpine/${BRANCH}/releases/${ARCH}/${TAR}"
echo "Alpine 版本: ${ALPINE_VER} (分支 ${BRANCH})"
if [ ! -f "build/$TAR" ]; then
  echo "下载 $URL"
  curl -fsSL --retry 3 --retry-delay 5 --max-time 600 -o "build/$TAR" "$URL" || {
    echo "下载失败 (curl rc=$?)。请到 https://dl-cdn.alpinelinux.org/alpine/ 查找 armv7 minirootfs 并重试"; exit 1; }
fi
rm -rf "$ROOTFS"; mkdir -p "$ROOTFS"
tar -xzf "build/$TAR" -C "$ROOTFS"

# 双名拷入 chroot: 旧 binfmt 注册指向 qemu-arm-static, 新 (26.04) 指向 qemu-arm
cp -f "$QEMU_ARM" "$ROOTFS/usr/bin/qemu-arm-static"
cp -f "$QEMU_ARM" "$ROOTFS/usr/bin/qemu-arm"

# 仓库版本与下载版本一致 (chroot 内为单引号 heredoc, 故在此处写入)
cat > "$ROOTFS/etc/apk/repositories" <<EOF
https://dl-cdn.alpinelinux.org/alpine/${BRANCH}/main
https://dl-cdn.alpinelinux.org/alpine/${BRANCH}/community
EOF

# chroot 内 DNS: 显式公共 DNS (minirootfs 无 resolv.conf; 宿主机可能是 systemd stub 127.0.0.53,
# chroot 内无监听会导致 "DNS: transient error")。设备上 DHCP 后会被 default.script 覆盖。
rm -f "$ROOTFS/etc/resolv.conf"
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > "$ROOTFS/etc/resolv.conf"

# 携带出厂资产 (3.10.12 模块 + AR6004/AR3k 固件 + 引导内核)
mkdir -p "$ROOTFS/lib" "$ROOTFS/boot"
cp -a assets/lib/modules/. "$ROOTFS/lib/modules/"
cp -a assets/lib/firmware/. "$ROOTFS/lib/firmware/"
cp -a assets/boot/. "$ROOTFS/boot/"
# ath6kl softmac 软链指向 MAC 提取产物 (原厂布局; 资产拷贝时目标被截断成 "22", 重指)
ln -sfn /root/MACs/softmac.bin "$ROOTFS/lib/firmware/ath6k/AR6004/hw3.0/softmac.bin"
# 硬件工具: test_gpio (GPIO 0-177, 经 /dev/vixs/xcodedrv) + xct 硬件转码器 + 原厂脚本参考
mkdir -p "$ROOTFS/usr/local/bin" "$ROOTFS/usr/local/share"
# test_gpio = 原厂 glibc ELF (interp=/lib/ld-linux-armhf.so.3): 真身入 libexec,
# /usr/local/bin 放显式 loader 包装器 (与 xct 同款)。裸放会在 musl 上 exec
# ENOENT 报 "not found" → 开机 WiFi 上电时序曾因此静默失败 (设备实证)。
mkdir -p "$ROOTFS/usr/local/libexec"
cp -a assets/hardware/test_gpio "$ROOTFS/usr/local/libexec/test_gpio"
cat > "$ROOTFS/usr/local/bin/test_gpio" <<'TGEOF'
#!/bin/sh
# test_gpio = 原厂 glibc ARMHF ELF — 用原厂 loader + /opt/stocklib 显式加载
exec /opt/stocklib/ld-linux-armhf.so.3 --library-path /opt/stocklib /usr/local/libexec/test_gpio "$@"
TGEOF
chmod 0755 "$ROOTFS/usr/local/bin/test_gpio"
cp -a assets/hardware/xct "$ROOTFS/usr/local/share/xct"
cp -a assets/hardware/ref_*.sh "$ROOTFS/usr/local/share/"
# ---- xct 运行时: 原厂 glibc ARMHF 库闭包 (musl 根fs 无 /lib/ld-linux-armhf.so.3,
#      xct 是 glibc ELF → 显式 loader + 原厂库运行; 闭包=9 文件, readelf 验证) ----
STK="../analysis/extracted/squashfs-root"
if [ -f "$STK/lib/ld-linux-armhf.so.3" ]; then
  mkdir -p "$ROOTFS/opt/stocklib"
  # 库只进 /opt/stocklib — 绝不进 /lib! musl 世界有同名 soname
  # (libstdc++.so.6/libgcc_s.so.1/libasound.so.2/...), 拷入会抢占 musl
  # 二进制的动态链接 → ffmpeg 等全线 "Error relocating ... symbol not found"
  # (设备 15cd53d 实证事故); Debian 更会用 2.15 老 loader 打爆系统 2.35 libc。
  for f in lib/ld-linux-armhf.so.3 lib/libc.so.6 lib/libdl.so.2 lib/libgcc_s.so.1 \
           lib/libm.so.6 lib/libpthread.so.0 lib/librt.so.1 \
           usr/lib/libasound.so.2 usr/lib/libstdc++.so.6; do
    cp -aL "$STK/$f" "$ROOTFS/opt/stocklib/" 2>/dev/null || echo "warn: stocklib 缺 $f"
  done
  # /lib 只放 loader 本体: glibc ELF 的 .interp 硬编码 /lib/ld-linux-armhf.so.3,
  # 该名字 musl 不用 → 无冲突; Debian 自带 loader 时不覆盖 (老 loader 打爆新 libc)
  if [ ! -e "$ROOTFS/lib/ld-linux-armhf.so.3" ]; then
    cp -aL "$STK/lib/ld-linux-armhf.so.3" "$ROOTFS/lib/" 2>/dev/null || true
  fi
  cat > "$ROOTFS/usr/local/bin/xct" <<'XCTEOF'
#!/bin/sh
# xct = 原厂 glibc ARMHF ELF。musl 根fs 无 glibc ABI,
# 用原厂 loader + /opt/stocklib 库闭包显式加载 (ref_transcoder.sh 调本包装器)。
SL=/opt/stocklib
exec "$SL/ld-linux-armhf.so.3" --library-path "$SL" /usr/local/share/xct/xct "$@"
XCTEOF
  chmod 0755 "$ROOTFS/usr/local/bin/xct"
fi

# 绑定挂载供 chroot 使用
cleanup() {
  for m in proc sys dev dev/pts; do umount "$ROOTFS/$m" 2>/dev/null || true; done
}
trap cleanup EXIT
mount -t proc proc "$ROOTFS/proc"
mount -t sysfs sysfs "$ROOTFS/sys"
mount --bind /dev "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"

echo "[stage] chroot 配置开始"
timeout 1800 chroot "$ROOTFS" /bin/sh -eux <<'CHROOT'
apk update
echo "[stage] apk-update ok"

# --- 基础系统 (必须成功) ---
apk add alpine-base openssh dropbear sudo wpa_supplicant wpa_supplicant-openrc \
        e2fsprogs e2fsprogs-extra util-linux htop vim curl ca-certificates tzdata \
        iproute2 iw rsync tmux lighttpd hdparm
echo "[stage] apk-core ok"

# --- 负载软件 (单个失败不致命) ---
for p in samba aria2 ffmpeg ntfs-3g exfat-utils; do
  echo "[stage] apk pkg $p ..."
  apk add "$p" || echo "WARN: apk add $p 失败, 跳过"
done
# minidlna 的 OpenRC 服务脚本在 -openrc 子包
echo "[stage] apk pkg minidlna ..."
apk add minidlna minidlna-openrc || echo "WARN: apk add minidlna 失败, 跳过"
echo "[stage] apk-workload ok"

# 主机名 / 时区
echo supertube > /etc/hostname
ln -sf /usr/share/zoneinfo/Asia/Hong_Kong /etc/localtime

# 控制台降噪持久化 (与 bootstrap init 的 printk=4 呼应, 双保险):
# ViXS watchdog 心跳为 warning 级 — console=4 只上屏 error+, dmesg 仍完整
# 注意: 本段在 chroot 内执行 (sh -eux), 必须用 chroot 绝对路径, 禁引 $ROOTFS!
mkdir -p /etc/sysctl.d
cat > /etc/sysctl.d/99-console.conf <<'EOF'
kernel.printk = 4 4 1 4
EOF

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

# 硬件基座开机加载 (顺序: xcdrv GPIO/LED → WiFi 上电时序+MAC → ath6kl 模块 → 编解码驱动)
cat > /etc/local.d/mods.start <<'EOF'
#!/bin/sh
MOD=/lib/modules/3.10.12
# 1) ViXS SoC 驱动: GPIO + LED (led_status_set) + /dev/vixs/xcodedrv* 设备节点
if [ -f "$MOD/xc6drv/xcdrv.ko" ]; then
  # 2026-12-20 原厂对照实锤: 开机 page cache 碎片化时, 驱动 start_log_print_timer→init_log_buf
  # 的 order-8(1MB连续页) 分配必失败 → 驱动不查返回值 → NULL 指针 Oops:817 → init 半途而废
  # → 固件虽上传但设备永不 Ready → open 全 EPERM (原厂 com13/com13_recovery 两次同雷)。
  # 先释放 page cache + 整理碎片, 再加载驱动。
  sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
  [ -f /proc/sys/vm/compact_memory ] && echo 1 > /proc/sys/vm/compact_memory 2>/dev/null || true
  # fb 池可调旋钮 (默认不传参=原厂自动 768MiB; /etc/gopro/fbsize 存十进制字节数时才传参 — 单位未经设备实测校准, 见交接内存证据链, 谨慎试探)
  FBP=""
  if [ -f /etc/gopro/fbsize ]; then
    FBV=$(cat /etc/gopro/fbsize 2>/dev/null | tr -d ' \r\n')
    case "$FBV" in ''|*[!0-9]*) ;; *) [ "$FBV" -gt 0 ] 2>/dev/null && FBP="allocator_himem_size=$FBV" ;; esac
  fi
  # insmod 可靠性 (2026-12-27 设备 A/B 实测: 开机撞碎片窗口时 init 仍会半途失败且被
  #   2>/dev/null 静默吞掉 → 整机丢转码直到手动重载; 改为失败重试: 清缓存+compact 再载, 最多 3 次,
  #   以 /proc/modules 出现 xcdrv 为成功判据)
  _try=0
  while [ $_try -lt 3 ]; do
    insmod "$MOD/xc6drv/xcdrv.ko" $FBP 2>/dev/null || true
    grep -q '^xcdrv ' /proc/modules 2>/dev/null && break
    _try=$((_try + 1))
    sync; echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
    [ -f /proc/sys/vm/compact_memory ] && echo 1 > /proc/sys/vm/compact_memory 2>/dev/null || true
    sleep 1
  done
  mkdir -p /dev/vixs
  major=$(grep -e xcode /proc/devices 2>/dev/null | awk '{print $1}')
  [ -n "$major" ] || major=120
  for i in 0 1 2 3; do
    n=/dev/vixs/xcodedrv; [ "$i" -gt 0 ] && n="$n$((i+1))"  # 原厂命名: xcodedrv,2,3,4
    [ -e "$n" ] || mknod "$n" c "$major" "$i" 2>/dev/null
    chmod 666 "$n" 2>/dev/null
  done
fi
# 2) WiFi 上电时序 (原厂 load_wifi_drv.sh: GPIO46/49 复位脉冲) + NOR MAC 提取 (只读)
if [ -x /usr/local/bin/test_gpio ] && [ -e /dev/vixs/xcodedrv ]; then
  TG=/usr/local/bin/test_gpio
  $TG 46 3 0; $TG 49 3 0; usleep 10000
  $TG 46 2 1; $TG 49 2 1; usleep 10000
  $TG 46 2 0; $TG 49 2 0; usleep 10000
  $TG 46 2 1; usleep 10000; $TG 49 2 1
  sleep 1
  mkdir -p /root/MACs
  dd if=/dev/mtdblock2 of=/root/MACs/eth0tmac.bin bs=1 count=6 2>/dev/null
  dd if=/dev/mtdblock2 of=/root/MACs/softmac.bin bs=1 skip=8 count=6 2>/dev/null
fi
# 3) Atheros AR6004 模块 (顺序敏感: compat -> cfg80211 -> ath6kl_usb; 设备上电后热插枚举)
insmod "$MOD/AR6004/compat.ko" 2>/dev/null
insmod "$MOD/AR6004/cfg80211.ko" 2>/dev/null
insmod "$MOD/AR6004/ath6kl_usb.ko" debug_quirks=0x800220 2>/dev/null
# 4) xcvidr/xcaud 不在开机加载 (对齐原厂): rc.xcode6 只加载 xcdrv — com13.log 实证
#    stock 全程仅 "Loaded xcode6 driver module xcdrv", 无符号报错, stubes_main 正常跑。
#    二者 depends=xcdisp/xcg2d (本 SKU 无显示栈, 全源缺失), insmod 必 unknown symbol
#    只会污染 dmesg。.ko 留包内备用; 捞到 xcdisp/xcg2d 后再恢复。
EOF
chmod +x /etc/local.d/mods.start

# aria2 RPC 自启 (桌面"下载中心" AriaNg 依赖; 局域网信任模型, 无 rpc-secret)
mkdir -p /var/lib/aria2
cat > /etc/local.d/aria2.start <<'EOF'
#!/bin/sh
command -v aria2c >/dev/null 2>&1 || exit 0
mkdir -p /var/lib/aria2
start-stop-daemon -S -q -b -m -p /run/aria2.pid -- \
  aria2c --enable-rpc --rpc-listen-all --rpc-allow-origin-all \
  --dir=/var/lib/aria2 --max-concurrent-downloads=4 \
  >>/var/log/aria2.log 2>&1
EOF
chmod +x /etc/local.d/aria2.start

# 开机校时: 板上无 RTC, 时钟 1970 起步 → TLS 报 "certificate is not yet valid"。
# 后台一次性 NTP (不阻塞启动); 校时失败仅记日志。
cat > /etc/local.d/ntp.start <<'EOF'
#!/bin/sh
if [ -e /dev/rtc ] || [ -e /dev/rtc0 ]; then hwclock -s 2>/dev/null; fi
(
  # 服务器列表由桌面「系统设置」写入 /etc/gopro/ntp.servers (每行一个), 缺省用默认四服务器
  ARGS=""
  if [ -s /etc/gopro/ntp.servers ]; then
    while read -r s; do [ -n "$s" ] && ARGS="$ARGS -p $s"; done < /etc/gopro/ntp.servers
  fi
  [ -n "$ARGS" ] || ARGS=" -p time.cloudflare.com -p pool.ntp.org -p ntp.aliyun.com -p cn.ntp.org.cn"
  ntpd -q $ARGS >>/var/log/ntp.log 2>&1 || echo "ntpd 失败" >>/var/log/ntp.log
  echo "校时后: $(date)" >>/var/log/ntp.log
) &
EOF
chmod +x /etc/local.d/ntp.start

# filemanager (filebrowser) 自启: http://<ip>:8080/fb (桌面经 :80/fb 代理自动登录; --baseURL 见下)
# --password 仅在【首次建库】(quick setup) 生效 — v2.63 默认随机密码只打印一次到日志;
# 最少 12 位。已有 DB 时该参数忽略 (改密码用 users update, 先停服务解锁 DB)。
mkdir -p /var/lib
mkdir -p /etc/gopro
printf '%s' 'gopro-admin-2026' > /etc/gopro/filebrowser.pw
chmod 600 /etc/gopro/filebrowser.pw
cat > /etc/local.d/filebrowser.start <<'EOF'
#!/bin/sh
[ -x /usr/local/bin/filebrowser ] || exit 0
[ -f /var/lib/filebrowser.db ] && filebrowser users update admin --locale zh-cn --database /var/lib/filebrowser.db >>/var/log/filebrowser.log 2>&1 || true
start-stop-daemon -S -q -b -m -p /run/filebrowser.pid -- \
  /usr/local/bin/filebrowser --root / --database /var/lib/filebrowser.db \
  --address 0.0.0.0 --port 8080 --baseURL /fb --password 'gopro-admin-2026' \
  >>/var/log/filebrowser.log 2>&1
EOF
chmod +x /etc/local.d/filebrowser.start

# 转码 worker + LED 状态灯 (队列 /var/lib/transcode; 见 assets/transcode_worker.sh)
cat > /etc/local.d/transcode.start <<'EOF'
#!/bin/sh
mkdir -p /var/lib/transcode/inbox /var/lib/transcode/jobs /var/lib/transcode/out /var/lib/transcode/work /morega
chmod 0777 /var/lib/transcode /var/lib/transcode/inbox /var/lib/transcode/jobs /var/lib/transcode/out 2>/dev/null || true
[ -f /var/lib/transcode/led.state ] || printf 'idle %s\n' "$(date +%s)" > /var/lib/transcode/led.state
if [ -x /usr/local/libexec/transcode-worker ]; then
  start-stop-daemon -S -q -b -m -p /run/transcode-worker.pid -- /usr/local/libexec/transcode-worker >>/var/log/transcode.log 2>&1
fi
if [ -x /usr/local/libexec/led-loop ]; then
  start-stop-daemon -S -q -b -m -p /run/led-loop.pid -- /usr/local/libexec/led-loop >>/var/log/transcode.log 2>&1
fi
EOF
chmod +x /etc/local.d/transcode.start

# printk 守护: xcode_wdt 心跳会把 console_loglevel 抬到 15 (实测) → 持续刷串口。
# 循环压回 4 (只上屏 error+; dmesg 完整)。心跳若每次抬升, 残留每 30s 一行。
cat > /etc/local.d/printk.start <<'EOF'
#!/bin/sh
# console_loglevel 守护: xcode_wdt 心跳把 console 抬到 15 (Watchdog 消息
# KERN_ERR=3 级); SynopGMAC 周期 Link UP 打印 ≤2 级 (实测 console=3 仍刷)。
# 目标 2: 两类都不上串口, dmesg 保留全量; 真 emergency(0)/alert(1) 仍可见。
# 读值用纯参数展开: 设备 busybox read 对该 /proc 文件取不到值 (pid 活着但
# 永远空转, 实测), ${pk%%[!0-9]*} 无 read/awk/cut 依赖, tab/空格/空值全兼容。
(
  while :; do
    pk=$(cat /proc/sys/kernel/printk 2>/dev/null)
    cl=${pk%%[!0-9]*}
    case "$cl" in ''|*[!0-9]*) sleep 5; continue ;; esac
    if [ "$cl" -gt 2 ]; then echo 2 > /proc/sys/kernel/printk 2>/dev/null; fi
    sleep 2
  done
) &
EOF
chmod +x /etc/local.d/printk.start

# 硬盘 APM: "静止时不时咔嗒" 头号嫌疑 = 固件级磁头停靠 (kernel ALPM 已是
# max_performance, 实测排除)。-B 254 禁停靠, -S 0 关空闲休眠; 首次读数入日志。
cat > /etc/local.d/hdparm.start <<'EOF'
#!/bin/sh
command -v hdparm >/dev/null 2>&1 || exit 0
hdparm -B /dev/sda >>/var/log/hdparm.log 2>&1
hdparm -B 254 -S 0 /dev/sda >>/var/log/hdparm.log 2>&1
EOF
chmod +x /etc/local.d/hdparm.start

# swap: boot_hdd 内建 bootargs 只有 mem=255M (原厂自建 512MB; 转码/x264 编码需要更大余量 → 2048M)。
# 后台创建, 不阻塞启动; 首启约 1 分钟内自动 swapon。尺寸不符自动重建 (旧 512M → 升级路径)。
cat > /etc/local.d/swap.start <<'EOF'
#!/bin/sh
(
  sz=$(stat -c %s /swapfile 2>/dev/null || echo 0)
  if [ "$sz" -ne 2147483648 ]; then
    rm -f /swapfile
    fallocate -l 2048M /swapfile 2>/dev/null || dd if=/dev/zero of=/swapfile bs=1M count=2048
    chmod 600 /swapfile
    mkswap /swapfile >/dev/null 2>&1 || true
  fi
  swapon /swapfile 2>/dev/null || true
) &
EOF
chmod +x /etc/local.d/swap.start

# WiFi 配置模板
cat > /etc/wpa_supplicant/wpa_supplicant.conf <<'EOF'
ctrl_interface=/var/run/wpa_supplicant
update_config=1
# network={
#   ssid="your-ssid"
#   psk="your-pass"
# }
EOF

# WiFi 按需自启: 桌面「WiFi 设置」(api/wifi.sh) 写入真实 network{} 后, 开机自动重连。
# 不走 OpenRC wpa_supplicant 服务 — 单一管理器防双实例抢网卡。
cat > /etc/local.d/wifi.start <<'EOF'
#!/bin/sh
CONF=/etc/wpa_supplicant/wpa_supplicant.conf
[ -s "$CONF" ] || exit 0
grep -q 'network={' "$CONF" || exit 0
IF=$(iw dev 2>/dev/null | awk '$1=="Interface"{print $2; exit}')
[ -n "$IF" ] || exit 0
ip link set "$IF" up 2>/dev/null || true
if ! pidof wpa_supplicant >/dev/null 2>&1; then
  wpa_supplicant -B -i "$IF" -c "$CONF" 2>/dev/null || exit 0
fi
# 等关联 + 补 DHCP (最多 ~20s, 后台不阻塞启动)
(
  set +e
  i=0; st=""
  while [ $i -lt 15 ]; do
    st=$(wpa_cli -i "$IF" status 2>/dev/null | awk -F= '/^wpa_state=/{print $2; exit}')
    if [ "$st" = "COMPLETED" ]; then break; fi
    sleep 1; i=$((i+1))
  done
  if [ "$st" = "COMPLETED" ]; then
    if ! ip addr show "$IF" 2>/dev/null | grep -q 'inet '; then
      udhcpc -i "$IF" -n -q -t 5 -T 3 >/dev/null 2>&1 || true
    fi
  fi
) >/dev/null 2>&1 &
EOF
chmod +x /etc/local.d/wifi.start

# devpts: 厂商 initramfs 不挂伪终端 → dropbear/ssh 会话 PTY allocation 失败
# (ttyS0 串口登录不需要 pts, 所以历史版本从未暴露; 本地.d 幂等, 已挂则跳过)
cat > /etc/local.d/devpts.start <<'EOF'
#!/bin/sh
mkdir -p /dev/pts
mountpoint -q /dev/pts || mount -t devpts -o mode=0620,ptmxmode=0666 devpts /dev/pts
[ -e /dev/ptmx ] || mknod /dev/ptmx c 5 2
EOF
chmod +x /etc/local.d/devpts.start

# 服务: 基础
# 内核 3.10 无 SECCOMP → openssh 10.x 特权分离沙箱 prctl(PR_SET_SECCOMP) EINVAL,
# 每个连接在吐横幅前秒死 (kex_exchange_identification: Connection reset) → sshd 不可用,
# sshd 服务停用, 换 dropbear (无 seccomp 沙箱); openssh 包保留仅作 ssh/scp 客户端
mkdir -p /etc/dropbear
dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_key
rc-update add dropbear default
rc-update add local default
rc-update add networking default
rc-update add lighttpd default 2>/dev/null || true
# wpa_supplicant 不入 OpenRC: 由 /etc/local.d/wifi.start 按需拉起 (单一管理器)

# 服务: 负载 (名称按发行版实际提供为准, 逐个尝试)
for s in samba samba-server sambaserver; do
  rc-update add "$s" default 2>/dev/null && break
done
for s in minidlna; do
  rc-update add "$s" default 2>/dev/null || echo "WARN: 无 $s 服务 (包可能未安装)"
done

# Samba: 发行版默认 smb.conf 无任何有效账号 (security=user) → 谁都登不上
# (实机踩坑: admin/admin、gopro 均被拒)。建 root/gopro + 共享整个文件系统。
cat > /etc/samba/smb.conf <<'SMBC'
[global]
   workgroup = WORKGROUP
   server string = Supertube
   security = user
   map to guest = Bad User
   dns proxy = no
   load printers = no
   disable spoolss = yes

[home]
   path = /
   browseable = yes
   writable = yes
   valid users = root
   create mask = 0644
   directory mask = 0755
SMBC
if command -v smbpasswd >/dev/null 2>&1; then
  printf 'gopro\ngopro\n' | smbpasswd -a -s root >/dev/null 2>&1 || echo "WARN: smbpasswd root 失败"
fi

# 清理
rm -f /usr/bin/qemu-arm-static /usr/bin/qemu-arm
apk cache clean 2>/dev/null || true
echo "[stage] config ok"
CHROOT

# 必须在 tar 之前显式卸载 (trap 只在脚本退出时触发):
# 若带着挂载打包, tar 会走进 /proc/kcore (稀疏巨文件) 无限读取而挂死
cleanup
if [ -e "$ROOTFS/proc/self" ]; then
  echo "错误: $ROOTFS/proc 仍处于挂载状态, 拒绝打包"; exit 1
fi
echo "[stage] chroot 完成, 已卸载"

# Web 界面资产 (宿主机下载, 尽力而为; 日志入 rootfs 供 CI 验收展示)
mkdir -p "$ROOTFS/root"
timeout 300 ./fetch_webui.sh "$ROOTFS" "$ROOTFS/var/www/localhost/htdocs" \
  2>&1 | tee "$ROOTFS/root/webui-fetch.log" || true

# docroot 权限加固: lighttpd 以非 root (server.username=lighttpd) 读取,
# 路径链不可遍历/文件不可读 → 实机 403 Forbidden。a+rX 只加不减, 安全。
chmod -R a+rX "$ROOTFS/var/www" 2>/dev/null || true
chmod a+rX "$ROOTFS/var" 2>/dev/null || true

# --- Web 桌面 + CGI API + 自定义 lighttpd.conf ---
WEBROOT="$ROOTFS/var/www/localhost/htdocs"
# AriaNg (fetch 产物, 占满根目录) → aria/ 子目录, 根目录让给桌面 index.html
if [ -f "$WEBROOT/index.html" ] && [ ! -f "$WEBROOT/aria/index.html" ]; then
  mkdir -p "$WEBROOT/aria"
  for f in "$WEBROOT"/* "$WEBROOT"/.[!.]*; do
    if [ ! -e "$f" ] || [ "$f" = "$WEBROOT/aria" ]; then continue; fi
    mv "$f" "$WEBROOT/aria/" 2>/dev/null || true
  done
fi
install -d -m 0755 "$WEBROOT/api"
install -m 0644 assets/webui/index.html assets/webui/desktop.css assets/webui/desktop.js "$WEBROOT/"
install -m 0755 assets/webapi/status.sh assets/webapi/action.sh assets/webapi/upgrade.sh \
  assets/webapi/wifi.sh assets/webapi/sys.sh assets/webapi/log.sh assets/webapi/transcode.sh \
  assets/webapi/storage.sh assets/webapi/fblogin.sh "$WEBROOT/api/"
install -m 0755 test_webapi.sh "$ROOTFS/usr/local/bin/test_webapi"
install -d -m 0755 "$ROOTFS/usr/local/libexec"
install -m 0755 assets/transcode_worker.sh "$ROOTFS/usr/local/libexec/transcode-worker"
install -m 0755 assets/led_loop.sh "$ROOTFS/usr/local/libexec/led-loop"
# 注意: @DOCROOT@ 必须替换成【设备上的绝对路径】, 不能用 $WEBROOT (那是宿主机构建路径,
# 写进 conf 会导致设备上 lighttpd docroot 指向不存在的目录 → 全站 404, 实机踩坑)
sed "s|@DOCROOT@|/var/www/localhost/htdocs|" assets/lighttpd.conf.in > "$ROOTFS/etc/lighttpd/lighttpd.conf"
if [ ! -f "$ROOTFS/usr/lib/lighttpd/mod_cgi.so" ]; then
  echo "WARN: mod_cgi.so 缺失, 降级移除 CGI (API 不可用)"
  sed -i '/mod_cgi/d; /cgi.assign/d' "$ROOTFS/etc/lighttpd/lighttpd.conf"
fi
if [ ! -f "$ROOTFS/usr/lib/lighttpd/mod_proxy.so" ]; then
  echo "WARN: mod_proxy.so 缺失, 降级移除 /fb 代理 (文件管理免登录不可用, 直连 :8080/fb 仍可)"
  sed -i '/mod_proxy/d; /proxy.server/d' "$ROOTFS/etc/lighttpd/lighttpd.conf"
fi
if [ ! -f "$ROOTFS/usr/lib/lighttpd/mod_setenv.so" ]; then
  echo "WARN: mod_setenv.so 缺失, 降级移除静态资源 no-cache 头 (桌面功能不受影响, 浏览器需强刷取新版)"
  sed -i '/mod_setenv/d; /setenv.add-response-header/d; /\$HTTP\["url"\]/,/^}/d' "$ROOTFS/etc/lighttpd/lighttpd.conf"
fi
SHA="${GIT_SHA:-$(git rev-parse --short HEAD 2>/dev/null || echo unknown)}"
echo "gopro-alpine $(date -u +%Y%m%d) ${SHA}" > "$ROOTFS/etc/gopro-release"
# /etc/mtab 强制符号链接 → /proc/mounts: 出厂 load.sh 挂载引导 squash 时,
# busybox mount 会把过期 "/mnt/esquash" 行追加进普通文件 mtab, 之后 df 读到
# stat 失败 → 中途 abort、不输出 / 行 → 桌面存储 0/0 (实机根因)。
# 符号链接下 busybox mount 等于写 /proc/mounts (无效), 永不再产生过期行。
ln -sfn /proc/mounts "$ROOTFS/etc/mtab"
echo "[stage] web-desktop ok (桌面 + AriaNg → /aria/ + CGI API)"

# --- 引导层 bootstrap squashfs ---
# 出厂 initramfs 启动流程要求盘上有 /supertube_rootfs.squash: 它被 mount 后
# switch_root 进入, 内容 = busybox + pivot 脚本, 再 pivot 到 sda1 上的本 rootfs。
echo "[stage] 构建 bootstrap squashfs ..."
STAGE="$PWD/build/bootstrap"
rm -rf "$STAGE"
mkdir -p "$STAGE"/bin "$STAGE"/sbin "$STAGE"/lib "$STAGE"/etc "$STAGE"/proc \
         "$STAGE"/sys "$STAGE"/dev "$STAGE"/mnt/newroot "$STAGE"/tmp "$STAGE"/root \
         "$STAGE"/var "$STAGE"/run
cp -a "$ROOTFS/bin/busybox" "$STAGE/bin/busybox"
DEPS=$(python3 elf_deps.py "$ROOTFS" bin/busybox)
while IFS= read -r rel; do
  [ -n "$rel" ] || continue
  mkdir -p "$STAGE/$(dirname "$rel")"
  cp -a "$ROOTFS/$rel" "$STAGE/$rel"
done <<< "$DEPS"
while IFS= read -r a; do
  if [ -n "$a" ]; then ln -sf busybox "$STAGE/bin/$a"; fi
done < assets/bootstrap/applets
cp assets/bootstrap/init "$STAGE/sbin/init"
chmod 0755 "$STAGE/sbin/init"
rm -f "$ROOTFS/supertube_rootfs.squash"
mksquashfs "$STAGE" "$ROOTFS/supertube_rootfs.squash" -comp gzip -noappend -all-root >/dev/null
rm -rf "$STAGE"
echo "[stage] bootstrap squashfs: $(du -h "$ROOTFS/supertube_rootfs.squash" | cut -f1)"

echo "[stage] 打包 $OUT ..."
timeout 900 tar -czf "$OUT" -C "$ROOTFS" .
echo "=================================================="
echo "完成: $OUT ($(du -h "$OUT" | cut -f1))  [Alpine ${ALPINE_VER} armv7]"
echo "下一步: sudo ./prepare_disk.sh /dev/sdX rootfs-alpine-armv7.tar.gz"
