#!/bin/sh
# Supertube 桌面 — 状态 API (只读, 免鉴权头; 仅监听本机 lighttpd :80)
printf 'Content-Type: application/json\r\n\r\n'

MT=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
MF=$(awk '/^MemFree:/{print $2}' /proc/meminfo)
MB=$(awk '/^Buffers:/{print $2}' /proc/meminfo)
MC=$(awk '/^Cached:/{print $2}' /proc/meminfo)
UP=$(awk '{printf "%d", $1}' /proc/uptime)
LOAD=$(cut -d' ' -f1-3 /proc/loadavg)
# df 解析: 取最后一个数据行 (兼容 busybox/GNU, 不依赖表头行号); 失败回退裸 df
DK=$(df -P / 2>/dev/null | awk 'NR>1{u=$3; a=$4} END{print u, a}')
if [ -z "${DK%% *}" ]; then DK=$(df / 2>/dev/null | awk 'END{print $3, $4}'); fi
DU=$(echo "$DK" | awk '{print $1}'); DA=$(echo "$DK" | awk '{print $2}')
# 数值消毒: 非数字一律归零 — 实机曾因 df 解析空输出 "disk_used": 非法 JSON
# 导致桌面 API 离线; 此处保证 printf 出的 JSON 永远合法。
num() { case "$1" in ''|*[!0-9]*) echo 0 ;; *) echo "$1" ;; esac; }
MT=$(num "$MT"); MF=$(num "$MF"); MB=$(num "$MB"); MC=$(num "$MC")
UP=$(num "$UP"); DU=$(num "$DU"); DA=$(num "$DA")
MU=$((MT - MF - MB - MC))
if [ "$MU" -lt 0 ]; then MU=0; fi
DT=$((DU + DA))
IP=$(ip addr show eth0 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -n1)
[ -n "$IP" ] || IP=""
HOST=$(cat /etc/hostname 2>/dev/null || echo supertube)
if [ -f /etc/alpine-release ]; then VAR=alpine; else VAR=debian; fi
VER=$(cat /etc/gopro-release 2>/dev/null || echo unknown)
s(){ pidof "$1" >/dev/null 2>&1 && printf '1' || printf '0'; }

ST=$(cat /var/tmp/sysupgrade.state 2>/dev/null || echo idle)
LOG=""
if [ -f /var/tmp/sysupgrade.log ]; then
  # 转义双引号, 防日志内容破坏 JSON
  LOG=$(tr '\n' '|' < /var/tmp/sysupgrade.log 2>/dev/null | tail -c 700 | sed 's/"/\\"/g')
fi

printf '{"hostname":"%s","uptime_s":%s,"load":"%s","mem_used":%s,"mem_total":%s,"disk_used":%s,"disk_total":%s,"ip":"%s","variant":"%s","version":"%s","svc":{"smb":%s,"minidlna":%s,"aria2":%s,"sshd":%s,"lighttpd":%s,"filebrowser":%s},"up_state":"%s","up_log":"%s"}\n' \
  "$HOST" "$UP" "$LOAD" "$MU" "$MT" "$DU" "$DT" "$IP" "$VAR" "$VER" \
  "$(s smbd)" "$(s minidlnad)" "$(s aria2c)" "$(s sshd)" "$(s lighttpd)" "$(s filebrowser)" \
  "$ST" "$LOG"
exit 0
