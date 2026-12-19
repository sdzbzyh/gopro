#!/bin/sh
# Supertube 在线自升级 (覆盖式 v1) — 由 action.sh 以后台方式调用
# 流程: 下载 rootfs + sha256 → 校验 → 备份 /etc,/root → 解包覆盖 / → 重启
# 内核(uImage, 裸扇区)不在覆盖范围: 内核变更仍需重刷。
STATE=/var/tmp/sysupgrade.state
LOG=/var/tmp/sysupgrade.log
BASE=https://github.com/sdzbzyh/gopro/releases/download/rootfs-latest
D=/var/tmp/sysupgrade
say(){ echo "[$(date '+%H:%M:%S')] $*"; }
setst(){ echo "$1" > "$STATE"; }

setst running
say "=== Supertube 在线升级开始 ==="

# 校时: 板上无 RTC (1970 起步), 时间错则 curl TLS 报 "certificate is not yet valid"
say "校时 …"
ntpd -q -p time.cloudflare.com -p pool.ntp.org -p ntp.aliyun.com >>"$LOG" 2>&1 \
  || busybox ntpd -q -p pool.ntp.org >>"$LOG" 2>&1 \
  || true
say "当前时间: $(date 2>&1)"

if [ -f /etc/alpine-release ]; then VARIANT=alpine; FILE=rootfs-alpine-armv7.tar.gz
else VARIANT=debian; FILE=rootfs-debian-armhf.tar.gz; fi
SUMS=SHA256SUMS-$VARIANT.txt
say "变体: $VARIANT  资产: $FILE"

rm -rf "$D"; mkdir -p "$D" || { setst failed; say "无法创建 $D"; exit 1; }

# --- 下载 (curl 优先, 其次 wget) ---
dl(){ # $1=url $2=out
  if command -v curl >/dev/null 2>&1; then curl -fsSL --retry 3 -o "$2" "$1"
  elif command -v wget >/dev/null 2>&1; then wget -q -O "$2" "$1"
  else say "无 curl/wget"; return 1; fi
}
say "下载 $FILE …"
dl "$BASE/$FILE" "$D/$FILE" || { setst failed; say "下载失败 (网络/URL; 若 SSL 报 not yet valid = 时间未同步, 先 ntpd -q 校时)"; exit 1; }
say "下载 $SUMS …"
dl "$BASE/$SUMS" "$D/$SUMS" || { setst failed; say "校验和文件下载失败"; exit 1; }

# --- 校验 ---
say "sha256 校验 …"
(cd "$D" && grep "  $FILE\$" "$SUMS" | sha256sum -c -) || { setst failed; say "校验失败, 中止 (文件可能损坏)"; exit 1; }

# --- 备份可改配置 ---
BK=/var/tmp/etc-backup-$(date +%Y%m%d-%H%M%S).tgz
say "备份 /etc /root → $BK"
tar -czf "$BK" -C / etc root 2>/dev/null || say "警告: 备份不完整, 继续"

# --- 覆盖安装 ---
say "解包覆盖 / (勿断电) …"
if ! tar -xzf "$D/$FILE" -C /; then setst failed; say "解包失败! 系统可能不完整, 请重刷"; exit 1; fi
# /etc/mtab 强制符号链接: busybox tar 覆盖普通文件可能失败, 过期 esquash 行
# 会让 df 中止 (存储 0/0); 符号链接下 mount 写入无效, 永不复发
rm -f /etc/mtab 2>/dev/null; ln -sfn /proc/mounts /etc/mtab 2>/dev/null || true

# --- 收尾 ---
sync
rm -rf "$D"
say "=== 升级完成, 3 秒后重启 ==="
setst done
sleep 3
reboot
