#!/usr/bin/env bash
# build_rootfs_debian.sh — 在 x86_64 Linux PC (或 GitHub Actions) 上构建 Debian armhf rootfs (sysvinit, 无 systemd)
# 产物: ./rootfs-debian-armhf.tar.gz
#   含: 出厂 ath6kl 驱动/固件 + 引导内核 + 负载软件 (samba/aria2/lighttpd/minidlna/ffmpeg)
#       + Web 界面 (aria2 前端 @80, filemanager @8080) + SSH (root/gopro)
#
# 为什么不用 systemd: 目标内核 3.10.12 未编译 CGROUPS/USER_NS/SECCOMP (见 analysis 提取的 .config),
#                    故安装 sysvinit-core 替代。 (Alpine/OpenRC 方案见 build_rootfs_alpine.sh)
#
# 前置 (Debian/Ubuntu/CI):
#   sudo apt install qemu-user-static binfmt-support debootstrap curl python3 unzip
#   需要外网 (deb.debian.org, api.github.com)
#
# 用法: ./build_rootfs_debian.sh [SUITE]   # 默认 trixie (Debian 13 stable, armhf 官方支持); 可指定 bookworm
set -euo pipefail
cd "$(dirname "$0")"
ROOTFS="$PWD/build/debian-rootfs"
OUT="$PWD/rootfs-debian-armhf.tar.gz"
SUITE="${1:-trixie}"

# 找 ARM 解释器 (兼容旧包 qemu-user-static 的 qemu-arm-static 与 Ubuntu 26.04 qemu-user 的 qemu-arm)
QEMU_ARM="$(command -v qemu-arm-static 2>/dev/null || command -v qemu-arm 2>/dev/null || true)"
[ -n "$QEMU_ARM" ] || { echo "需要 qemu ARM 解释器: apt install qemu-user-static 或 qemu-user qemu-user-binfmt"; exit 1; }
command -v debootstrap >/dev/null || { echo "需要 debootstrap (apt install debootstrap)"; exit 1; }
command -v python3 >/dev/null || { echo "需要 python3"; exit 1; }
command -v mksquashfs >/dev/null || { echo "需要 mksquashfs (apt install squashfs-tools)"; exit 1; }

mkdir -p build
if [ ! -d "$ROOTFS/debootstrap" ]; then
  rm -rf "$ROOTFS"
  # 第一阶段 (只解包基础系统)
  debootstrap --arch=armhf --foreign --variant=minbase "$SUITE" "$ROOTFS" http://deb.debian.org/debian
fi
# 双名拷入 chroot: 旧 binfmt 注册指向 qemu-arm-static, 新 (26.04) 指向 qemu-arm
cp -f "$QEMU_ARM" "$ROOTFS/usr/bin/qemu-arm-static"
cp -f "$QEMU_ARM" "$ROOTFS/usr/bin/qemu-arm"

# 携带出厂资产
mkdir -p "$ROOTFS/lib" "$ROOTFS/boot"
cp -a assets/lib/modules/. "$ROOTFS/lib/modules/"
cp -a assets/lib/firmware/. "$ROOTFS/lib/firmware/"
cp -a assets/boot/. "$ROOTFS/boot/"
# ath6kl softmac 软链指向 MAC 提取产物 (原厂布局)
ln -sfn /root/MACs/softmac.bin "$ROOTFS/lib/firmware/ath6k/AR6004/hw3.0/softmac.bin"
# 硬件工具: test_gpio + xct 硬件转码器 + 原厂脚本参考
mkdir -p "$ROOTFS/usr/local/bin" "$ROOTFS/usr/local/share"
# test_gpio = 原厂 glibc ELF: 真身入 libexec + 显式 loader 包装器 (同 alpine)
mkdir -p "$ROOTFS/usr/local/libexec"
cp -a assets/hardware/test_gpio "$ROOTFS/usr/local/libexec/test_gpio"
cat > "$ROOTFS/usr/local/bin/test_gpio" <<'TGEOF'
#!/bin/sh
exec /opt/stocklib/ld-linux-armhf.so.3 --library-path /opt/stocklib /usr/local/libexec/test_gpio "$@"
TGEOF
chmod 0755 "$ROOTFS/usr/local/bin/test_gpio"
cp -a assets/hardware/xct "$ROOTFS/usr/local/share/xct"
cp -a assets/hardware/ref_*.sh "$ROOTFS/usr/local/share/"
# ---- xct 运行时: 原厂 glibc ARMHF 库闭包 (同 alpine; 见 build_rootfs_alpine.sh 注释) ----
STK="../analysis/extracted/squashfs-root"
if [ -f "$STK/lib/ld-linux-armhf.so.3" ]; then
  mkdir -p "$ROOTFS/opt/stocklib"
  # 库只进 /opt/stocklib — 绝不进 /lib (与 alpine 同因: musl/系统同名 soname 抢占)
  for f in lib/ld-linux-armhf.so.3 lib/libc.so.6 lib/libdl.so.2 lib/libgcc_s.so.1 \
           lib/libm.so.6 lib/libpthread.so.0 lib/librt.so.1 \
           usr/lib/libasound.so.2 usr/lib/libstdc++.so.6; do
    cp -aL "$STK/$f" "$ROOTFS/opt/stocklib/" 2>/dev/null || echo "warn: stocklib 缺 $f"
  done
  # /lib 不放任何东西: Debian 系统自带 /lib/ld-linux-armhf.so.3 (高版本 glibc),
  # 拷 2.15 老 loader 进去会打爆系统 libc (CI 实证); glibc ELF 走上面的
  # /opt/stocklib 显式 loader 包装器
  cat > "$ROOTFS/usr/local/bin/xct" <<'XCTEOF'
#!/bin/sh
# xct = 原厂 glibc ARMHF ELF。musl/Debian 混合环境用原厂 loader 显式加载。
SL=/opt/stocklib
exec "$SL/ld-linux-armhf.so.3" --library-path "$SL" /usr/local/share/xct/xct "$@"
XCTEOF
  chmod 0755 "$ROOTFS/usr/local/bin/xct"
fi

# 第二阶段
chroot "$ROOTFS" /debootstrap/debootstrap --second-stage

# 注意: 外层 heredoc 为单引号 (不展开), SUITE 经环境变量传入 chroot 供内层 sources.list 使用
SUITE="$SUITE" timeout 1800 chroot "$ROOTFS" /bin/sh -eux <<'CHROOT'
export DEBIAN_FRONTEND=noninteractive

# chroot 内禁止启动服务 (防 sshd/lighttpd 等在构建期跑起来)
cat > /usr/sbin/policy-rc.d <<'EOF'
#!/bin/sh
exit 101
EOF
chmod +x /usr/sbin/policy-rc.d

# chroot 内 DNS: 显式公共 DNS (防宿主机 systemd stub 127.0.0.53 在 chroot 内失效)
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf

echo 'supertube' > /etc/hostname

# 控制台降噪持久化 (与 bootstrap init 的 printk=4 呼应): ViXS watchdog 心跳(warning级)刷屏
# 注意: 本段在 chroot 内执行 (sh -eux), 必须用 chroot 绝对路径, 禁引 $ROOTFS!
mkdir -p /etc/sysctl.d
cat > /etc/sysctl.d/99-console.conf <<'EOF'
kernel.printk = 4 4 1 4
EOF
cat > /etc/apt/sources.list <<EOF
deb http://deb.debian.org/debian ${SUITE} main contrib non-free-firmware
deb http://deb.debian.org/debian ${SUITE}-updates main contrib non-free-firmware
deb http://security.debian.org/debian-security ${SUITE}-security main contrib non-free-firmware
EOF
apt-get update

# --- 初始化系统: sysvinit (3.10 无 cgroup, 绝不装 systemd) ---
apt-get install -y --no-install-recommends sysvinit-core

# --- 基础系统 (必须成功) ---
# busybox: 引导层 bootstrap squashfs 需要 (elf_deps 抽取其动态库)
apt-get install -y --no-install-recommends \
  openssh-server dropbear sudo iproute2 ifupdown wpasupplicant \
  e2fsprogs fdisk less vim htop curl ca-certificates tzdata iw rsync tmux lighttpd busybox hdparm

# DHCP 客户端 (trixie 仍为 isc-dhcp-client; 缺失时回退 dhcpcd-base)
apt-get install -y --no-install-recommends isc-dhcp-client \
  || apt-get install -y --no-install-recommends dhcpcd-base \
  || echo "WARN: 无 DHCP 客户端, 请手动配置网络"

# --- 负载软件 (单个失败不致命) ---
for p in samba aria2 minidlna ffmpeg ntfs-3g exfat-fuse; do
  apt-get install -y --no-install-recommends "$p" || echo "WARN: apt install $p 失败, 跳过"
done
# 校时工具 (无 RTC 板; 缺失则回退 busybox ntpd)
apt-get install -y --no-install-recommends ntpdate || echo "WARN: ntpdate 缺失, 校时回退 busybox ntpd"

# Samba: 发行版默认 smb.conf 无任何有效账号 → 谁都登不上 (实机踩坑)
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
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
grep -q '^PermitRootLogin yes' /etc/ssh/sshd_config || echo 'PermitRootLogin yes' >> /etc/ssh/sshd_config
# 内核 3.10 无 SECCOMP → openssh 沙箱每连接 fatal (同 alpine), sshd 弃用换 dropbear
mkdir -p /etc/dropbear
dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_key
update-rc.d -f ssh remove || true      # 防开机抢 22 端口 (dropbear 接管)
update-rc.d dropbear defaults || true

# 硬件基座 + WiFi 模块 + filemanager 开机自启
# (rc.local 为 sh -e: 每条可失败命令必须 || true / 有回退)
cat > /etc/rc.local <<'EOF'
#!/bin/sh -e
MOD=/lib/modules/3.10.12
# 0) devpts (dropbear/ssh 会话 PTY; rc.local 为 sh -e → 每条须 || true)
mkdir -p /dev/pts || true
mountpoint -q /dev/pts || mount -t devpts -o mode=0620,ptmxmode=0666 devpts /dev/pts || true
[ -e /dev/ptmx ] || mknod /dev/ptmx c 5 2 || true
# 1) ViXS SoC 驱动: GPIO + LED (led_status_set) + /dev/vixs/xcodedrv*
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
  major=$(grep -e xcode /proc/devices 2>/dev/null | awk '{print $1}') || major=120
  [ -n "$major" ] || major=120
  for i in 0 1 2 3; do
    n=/dev/vixs/xcodedrv; [ "$i" -gt 0 ] && n="$n$((i+1))"  # 原厂命名: xcodedrv,2,3,4
    [ -e "$n" ] || mknod "$n" c "$major" "$i" 2>/dev/null || true
    chmod 666 "$n" 2>/dev/null || true
  done
fi
# 2) WiFi 上电时序 (原厂 load_wifi_drv.sh) + NOR MAC 提取 (只读)
if [ -x /usr/local/bin/test_gpio ] && [ -e /dev/vixs/xcodedrv ]; then
  TG=/usr/local/bin/test_gpio
  $TG 46 3 0 || true; $TG 49 3 0 || true; sleep 0.01
  $TG 46 2 1 || true; $TG 49 2 1 || true; sleep 0.01
  $TG 46 2 0 || true; $TG 49 2 0 || true; sleep 0.01
  $TG 46 2 1 || true; sleep 0.01; $TG 49 2 1 || true
  sleep 1
  mkdir -p /root/MACs
  dd if=/dev/mtdblock2 of=/root/MACs/eth0tmac.bin bs=1 count=6 2>/dev/null || true
  dd if=/dev/mtdblock2 of=/root/MACs/softmac.bin bs=1 skip=8 count=6 2>/dev/null || true
fi
# 3) Atheros AR6004 模块 (顺序: compat -> cfg80211 -> ath6kl_usb)
insmod "$MOD/AR6004/compat.ko" 2>/dev/null || true
insmod "$MOD/AR6004/cfg80211.ko" 2>/dev/null || true
insmod "$MOD/AR6004/ath6kl_usb.ko" debug_quirks=0x800220 2>/dev/null || true
# 4) xcvidr/xcaud 不在开机加载 (对齐原厂 rc.xcode6, 只加载 xcdrv):
#    depends=xcdisp/xcg2d 本 SKU 无显示栈, 全源缺失 → insmod 必 unknown symbol。
#    .ko 留包内备用; 捞到依赖后再恢复。
# filebrowser: http://<ip>:8080/fb (桌面经 :80/fb 代理自动登录) — --password 仅首次建库生效 (最少12位, v2.63 随机密码坑)
mkdir -p "$ROOTFS/etc/gopro"
printf '%s' 'gopro-admin-2026' > "$ROOTFS/etc/gopro/filebrowser.pw"
chmod 600 "$ROOTFS/etc/gopro/filebrowser.pw"
if [ -x /usr/local/bin/filebrowser ]; then
  mkdir -p /var/lib
  [ -f /var/lib/filebrowser.db ] && filebrowser users update admin --locale zh-cn --database /var/lib/filebrowser.db >>/var/log/filebrowser.log 2>&1 || true
  start-stop-daemon -S -q -b -m -p /run/filebrowser.pid -- \
    /usr/local/bin/filebrowser --root / --database /var/lib/filebrowser.db \
    --address 0.0.0.0 --port 8080 --baseURL /fb --password 'gopro-admin-2026' \
    >>/var/log/filebrowser.log 2>&1 || true
fi
# transcode worker + LED 状态灯 (队列 /var/lib/transcode; 见 assets/transcode_worker.sh)
mkdir -p /var/lib/transcode/inbox /var/lib/transcode/jobs /var/lib/transcode/out /var/lib/transcode/work /morega || true
chmod 0777 /var/lib/transcode /var/lib/transcode/inbox /var/lib/transcode/jobs /var/lib/transcode/out 2>/dev/null || true
[ -f /var/lib/transcode/led.state ] || printf 'idle %s\n' "$(date +%s)" > /var/lib/transcode/led.state || true
if [ -x /usr/local/libexec/transcode-worker ]; then
  start-stop-daemon -S -q -b -m -p /run/transcode-worker.pid -- /usr/local/libexec/transcode-worker >>/var/log/transcode.log 2>&1 || true
fi
if [ -x /usr/local/libexec/led-loop ]; then
  start-stop-daemon -S -q -b -m -p /run/led-loop.pid -- /usr/local/libexec/led-loop >>/var/log/transcode.log 2>&1 || true
fi
# console_loglevel 守护: 目标 2 — Watchdog(3级) + SynopGMAC 周期 Link UP
# (≤2级) 都不上串口, dmesg 全量保留; 参数展开读值 (busybox read 取不到值)
(
  while :; do
    pk=$(cat /proc/sys/kernel/printk 2>/dev/null)
    cl=${pk%%[!0-9]*}
    case "$cl" in ''|*[!0-9]*) sleep 5; continue ;; esac
    if [ "$cl" -gt 2 ]; then echo 2 > /proc/sys/kernel/printk 2>/dev/null || true; fi
    sleep 2
  done
) &
# 硬盘 APM: 静止咔嗒 = 固件磁头停靠嫌疑, -B 254 禁停靠 + 读数入日志
if command -v hdparm >/dev/null 2>&1; then
  hdparm -B /dev/sda >>/var/log/hdparm.log 2>&1
  hdparm -B 254 -S 0 /dev/sda >>/var/log/hdparm.log 2>&1
fi
# swap: boot_hdd 内建 bootargs 只有 mem=255M (原厂自建 512MB; 转码/x264 编码需要更大余量 → 2048M)。
# 后台创建不阻塞启动, 首启约 1 分钟内自动 swapon。尺寸不符自动重建 (旧 512M → 升级路径)。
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
# aria2 RPC 自启 (桌面"下载中心" AriaNg 依赖; 局域网信任模型, 无 rpc-secret)
if command -v aria2c >/dev/null 2>&1; then
  mkdir -p /var/lib/aria2
  start-stop-daemon -S -q -b -m -p /run/aria2.pid -- \
    aria2c --enable-rpc --rpc-listen-all --rpc-allow-origin-all \
    --dir=/var/lib/aria2 --max-concurrent-downloads=4 \
    >>/var/log/aria2.log 2>&1 || true
fi
# WiFi 按需自启: 桌面「WiFi 设置」(api/wifi.sh) 写入真实 network{} 后, 开机自动重连
if [ -s /etc/wpa_supplicant/wpa_supplicant.conf ] && grep -q 'network={' /etc/wpa_supplicant/wpa_supplicant.conf; then
  IF=wlan0
  ip link set "$IF" up || true
  if ! pidof wpa_supplicant >/dev/null 2>&1; then
    wpa_supplicant -B -i "$IF" -c /etc/wpa_supplicant/wpa_supplicant.conf || true
  fi
  ( set +e
    i=0; st=""
    while [ $i -lt 15 ]; do
      st=$(wpa_cli -i "$IF" status 2>/dev/null | awk -F= '/^wpa_state=/{print $2; exit}')
      if [ "$st" = "COMPLETED" ]; then break; fi
      sleep 1; i=$((i+1))
    done
    if [ "$st" = "COMPLETED" ]; then
      if ! ip addr show "$IF" 2>/dev/null | grep -q 'inet '; then
        busybox udhcpc -i "$IF" -n -q -t 5 -T 3 >/dev/null 2>&1 \
          || dhclient "$IF" >/dev/null 2>&1 || true
      fi
    fi
  ) >/dev/null 2>&1 &
fi
# 开机校时: 板上无 RTC (1970 起步 → TLS "certificate is not yet valid")
# 服务器列表由桌面「系统设置」写入 /etc/gopro/ntp.servers (每行一个)
(
  SRV="pool.ntp.org"
  if [ -s /etc/gopro/ntp.servers ]; then SRV=$(tr '\n' ' ' < /etc/gopro/ntp.servers); fi
  ARGS=""
  for s in $SRV; do ARGS="$ARGS -p $s"; done
  ntpdate -u $SRV >>/var/log/ntp.log 2>&1 \
    || ntpd -q $ARGS >>/var/log/ntp.log 2>&1 \
    || busybox ntpd -q $ARGS >>/var/log/ntp.log 2>&1 \
    || echo "校时失败" >>/var/log/ntp.log
  echo "校时后: $(date)" >>/var/log/ntp.log
) &
exit 0
EOF
chmod +x /etc/rc.local

# 恢复服务启动策略, 移除构建期防护
rm -f /usr/sbin/policy-rc.d
rm -f /usr/bin/qemu-arm-static /usr/bin/qemu-arm
apt-get clean
CHROOT

# Web 界面资产 (宿主机下载, 尽力而为; 日志入 rootfs 供 CI 验收展示)
mkdir -p "$ROOTFS/root"
timeout 300 ./fetch_webui.sh "$ROOTFS" "$ROOTFS/var/www/html" \
  2>&1 | tee "$ROOTFS/root/webui-fetch.log" || true

# docroot 权限加固: lighttpd 以非 root 用户读取, 路径链不可遍历/文件
# 不可读 → 实机 403 Forbidden。a+rX 只加不减, 安全。
chmod -R a+rX "$ROOTFS/var/www" 2>/dev/null || true
chmod a+rX "$ROOTFS/var" 2>/dev/null || true

# --- Web 桌面 + CGI API + 自定义 lighttpd.conf ---
WEBROOT="$ROOTFS/var/www/html"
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
# 注意: @DOCROOT@ 必须替换成【设备上的绝对路径】, 不能用 $WEBROOT (宿主机构建路径 → 全站 404)
sed "s|@DOCROOT@|/var/www/html|" assets/lighttpd.conf.in > "$ROOTFS/etc/lighttpd/lighttpd.conf"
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
echo "gopro-debian $(date -u +%Y%m%d) ${SHA}" > "$ROOTFS/etc/gopro-release"
# /etc/mtab 强制符号链接 → /proc/mounts: 防出厂 load.sh 挂载时 busybox mount
# 把过期 "/mnt/esquash" 行写进普通文件 mtab → df stat 失败 abort → 存储 0/0。
ln -sfn /proc/mounts "$ROOTFS/etc/mtab"
echo "[stage] web-desktop ok (桌面 + AriaNg → /aria/ + CGI API)"

# --- 引导层 bootstrap squashfs (出厂 initramfs 要求盘上有 /supertube_rootfs.squash) ---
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
echo "完成: $OUT ($(du -h "$OUT" | cut -f1))  [Debian ${SUITE} armhf]"
echo "下一步: sudo ./prepare_disk.sh /dev/sdX rootfs-debian-armhf.tar.gz"
