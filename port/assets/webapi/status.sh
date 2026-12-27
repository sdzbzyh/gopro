#!/bin/sh
# Supertube 桌面 — 状态 API (只读, 免鉴权头; 仅监听本机 lighttpd :80)
#   含内存划分字段 fb_size_bytes/mem_avail_kb (xcdrv fb 池实测/系统可达高端, 见交接内存证据链)
printf 'Content-Type: application/json\r\n\r\n'

# CGI 环境 PATH 兜底 (确保 awk/df/ip/pidof 等绝对可寻)
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
MT=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
MF=$(awk '/^MemFree:/{print $2}' /proc/meminfo)
MB=$(awk '/^Buffers:/{print $2}' /proc/meminfo)
MC=$(awk '/^Cached:/{print $2}' /proc/meminfo)
UP=$(awk '{printf "%d", $1}' /proc/uptime)
LOAD=$(cut -d' ' -f1-3 /proc/loadavg)
# xcdrv 驱动停泊线程存在计数 (xcdrv_msg/kdrv_kick 空闲按设计停泊并周期性唤醒处理,
# 计入 loadavg 约 +2.0 —— 非真实负载, 桌面据此标注; 按“存在”计数: 瞬时 D 状态采样
# 会随线程周期相位闪烁, 且 busybox awk 全表扫遇消失的 pid 文件会整体中断
# (END 不执行→空输出→误报 0, 标注闪烁的真主因), 故用对文件消失容忍的 grep -l;
# 根因见交接“静止负载 2.x 根因定案”与“负载标注闪烁修复”续记)
PARKED=$((0 + $(grep -lE '^Name:[[:space:]]+(xcdrv_msg|kdrv_kick)' /proc/[0-9]*/status 2>/dev/null | wc -l)))
case "$PARKED" in ''|*[!0-9]*) PARKED=0 ;; esac
# 磁盘首选 stat -f: 直接问根文件系统, 完全绕开挂载表 — /proc/mounts 里有
# 出厂 load.sh 的幽灵挂载 /dev/sda1@/mnt/esquash (目录不存在), busybox df
# stat 该路径失败即中止、不输出 / 行 (实机存储 0/0 最后一环)。df 只做回退。
DT=""
DSTAT=$(stat -f -c '%b %f %S' / 2>/dev/null)
if [ -n "$DSTAT" ]; then
  DFRAW="stat:$DSTAT"
  DU=$(printf '%s\n' "$DSTAT" | awk '{printf "%d", ($1-$2)*$3/1024}')
  DA=$(printf '%s\n' "$DSTAT" | awk '{printf "%d", $2*$3/1024}')
  DT=$(printf '%s\n' "$DSTAT" | awk '{printf "%d", $1*$3/1024}')
else
  DFOUT=$(df -P / 2>&1)
  DFRAW=$(printf '%s' "$DFOUT" | tr '\n' '|' | cut -c1-400 | sed 's/"/\\"/g')
  DK=$(printf '%s\n' "$DFOUT" | awk '$NF=="/"{u=$3; a=$4} END{print u, a}')
  if [ -z "${DK%% *}" ]; then DK=$(df / 2>/dev/null | awk '$NF=="/"{u=$3; a=$4} END{print u, a}'); fi
  DU=$(echo "$DK" | awk '{print $1}'); DA=$(echo "$DK" | awk '{print $2}')
fi
# 数值消毒: 非数字一律归零 — 实机曾因 df 解析空输出 "disk_used": 非法 JSON
# 导致桌面 API 离线; 此处保证 printf 出的 JSON 永远合法。
num() { case "$1" in ''|*[!0-9]*) echo 0 ;; *) echo "$1" ;; esac; }
MT=$(num "$MT"); MF=$(num "$MF"); MB=$(num "$MB"); MC=$(num "$MC")
UP=$(num "$UP"); DU=$(num "$DU"); DA=$(num "$DA")
MU=$((MT - MF - MB - MC))
if [ "$MU" -lt 0 ]; then MU=0; fi
[ -n "$DT" ] || DT=$((DU + DA))
DT=$(num "$DT")
IP=$(ip addr show eth0 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -n1)
[ -n "$IP" ] || IP=""
HOST=$(cat /etc/hostname 2>/dev/null || echo supertube)
if [ -f /etc/alpine-release ]; then VAR=alpine; else VAR=debian; fi
VER=$(cat /etc/gopro-release 2>/dev/null || echo unknown)
s(){ pidof "$1" >/dev/null 2>&1 && printf '1' || printf '0'; }
# ssh 服务: 内核无 SECCOMP 后 sshd 弃用换 dropbear, 任一活着即在线
sany(){ pidof "$1" >/dev/null 2>&1 && { printf '1'; return; }; pidof "$2" >/dev/null 2>&1 && { printf '1'; return; }; printf '0'; }
# 时区 / NTP 服务器列表 / swap (桌面「系统设置」表单回填用)
TZname=$(readlink /etc/localtime 2>/dev/null | sed 's|.*/zoneinfo/||')
NTPS=""
if [ -f /etc/gopro/ntp.servers ]; then
  NTPS=$(tr '\n' ',' < /etc/gopro/ntp.servers | sed 's/,$//')
fi
SWT=$(awk '/^SwapTotal:/{print $2}' /proc/meminfo 2>/dev/null)
SWF=$(awk '/^SwapFree:/{print $2}' /proc/meminfo 2>/dev/null)
SWT=$(num "$SWT"); SWF=$(num "$SWF")
SWU=$((SWT - SWF))
if [ "$SWU" -lt 0 ]; then SWU=0; fi

ST=$(cat /var/tmp/sysupgrade.state 2>/dev/null || echo idle)
LOG=""
if [ -f /var/tmp/sysupgrade.log ]; then
  # 转义双引号, 防日志内容破坏 JSON
  LOG=$(tr '\n' '|' < /var/tmp/sysupgrade.log 2>/dev/null | tail -c 700 | sed 's/"/\\"/g')
fi

ROOTSRC=$(awk '$2=="/"{s=$1} END{print s}' /proc/mounts)   # 末条 / 为准 (堆叠挂载首条是 initramfs 空根 rootfs)
DDEV=$(printf '%s' "$ROOTSRC" | sed 's|.*/||')
DDISK=$(printf '%s' "$DDEV" | sed 's/[0-9]*$//;s/p$//')
if [ ! -e "/sys/block/$DDISK" ]; then   # 源为符号链别名时再解一次 (解不出则保持原基名显示)
  _rr=$(readlink -f "$ROOTSRC" 2>/dev/null)
  if [ -n "$_rr" ]; then
    DDEV=$(printf '%s' "$_rr" | sed 's|.*/||')
    DDISK=$(printf '%s' "$DDEV" | sed 's/[0-9]*$//;s/p$//')
  fi
fi
DMODEL=$( { cat "/sys/block/$DDISK/device/vendor" 2>/dev/null; cat "/sys/block/$DDISK/device/model" 2>/dev/null; } | tr '\n' ' ' | sed 's/  */ /g; s/^ //; s/ $//' | tr -d '"\\')
DLABEL=$(blkid -o value -s LABEL "/dev/$DDEV" 2>/dev/null | head -n1 | tr -d '"\\ \r\n')
DFST=$(blkid -o value -s TYPE "/dev/$DDEV" 2>/dev/null | head -n1 | tr -d '"\\ \r\n')
# xcdrv fb 池: 日志 total_fb_size=0x30000000 (768MiB); 无日志时 0
FBSIZE=$(grep -ao 'total_fb_size=0x[0-9a-fA-F]*' /var/log/dmesg /var/log/messages /var/log/syslog /var/log/*.log 2>/dev/null | tail -n1 | sed 's/.*=0x//')
case "$FBSIZE" in ''|*[!0-9a-fA-F]*) FB=0 ;; *) FB=$((0x$FBSIZE)) ;; esac
MAV=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null); case "$MAV" in ''|*[!0-9]*) MAV=0 ;; esac
printf '{"hostname":"%s","uptime_s":%s,"load":"%s","mem_used":%s,"mem_total":%s,"disk_used":%s,"disk_total":%s,"df_dbg":"%s","ip":"%s","variant":"%s","version":"%s","svc":{"smb":%s,"minidlna":%s,"aria2":%s,"sshd":%s,"lighttpd":%s,"filebrowser":%s},"up_state":"%s","up_log":"%s","tz":"%s","ntp_servers":"%s","swap_total":%s,"swap_used":%s,"disk_dev":"%s","disk_model":"%s","disk_label":"%s","disk_fst":"%s","fb_size_bytes":%s,"mem_avail_kb":%s,"parked_drv":%s}\n' \
  "$HOST" "$UP" "$LOAD" "$MU" "$MT" "$DU" "$DT" "$DFRAW" "$IP" "$VAR" "$VER" \
  "$(s smbd)" "$(s minidlnad)" "$(s aria2c)" "$(sany sshd dropbear)" "$(s lighttpd)" "$(s filebrowser)" \
  "$ST" "$LOG" "$TZname" "$NTPS" "$SWT" "$SWU" \
  "$DDEV" "$DMODEL" "$DLABEL" "$DFST" "$FB" "$MAV" "$PARKED"
exit 0
