#!/bin/sh
# Supertube 桌面 — 状态 API (只读, 免鉴权头; 仅监听本机 lighttpd :80)
printf 'Content-Type: application/json\r\n\r\n'

MT=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
MF=$(awk '/^MemFree:/{print $2}' /proc/meminfo)
MB=$(awk '/^Buffers:/{print $2}' /proc/meminfo)
MC=$(awk '/^Cached:/{print $2}' /proc/meminfo)
MU=$((MT - MF - MB - MC))
UP=$(awk '{printf "%d", $1}' /proc/uptime)
LOAD=$(cut -d' ' -f1-3 /proc/loadavg)
DK=$(df -P / 2>/dev/null | awk 'NR==2{print $3, $4}')
DU=$(echo "$DK" | awk '{print $1}'); DA=$(echo "$DK" | awk '{print $2}')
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
  LOG=$(tr '\n' '|' < /var/tmp/sysupgrade.log 2>/dev/null | tail -c 700)
fi

printf '{"hostname":"%s","uptime_s":%s,"load":"%s","mem_used":%s,"mem_total":%s,"disk_used":%s,"disk_total":%s,"ip":"%s","variant":"%s","version":"%s","svc":{"smb":%s,"minidlna":%s,"aria2":%s,"sshd":%s,"lighttpd":%s,"filebrowser":%s},"up_state":"%s","up_log":"%s"}\n' \
  "$HOST" "$UP" "$LOAD" "$MU" "$MT" "$DU" "$DT" "$IP" "$VAR" "$VER" \
  "$(s smbd)" "$(s minidlnad)" "$(s aria2c)" "$(s sshd)" "$(s lighttpd)" "$(s filebrowser)" \
  "$ST" "$LOG"
exit 0
