#!/bin/sh
# LED 状态灯循环 — 读 /var/lib/transcode/led.state 驱动 8 颗指示灯
# 硬件 ABI (实证): /sys/class/led_status_set/status_set 写 "id, a, b, c";
#   本机型 A 通道 (1000,0,0) = 白灯亮, 无亮度层次 (与 sys.sh op=led 既有结论一致)。
# 模式: idle=仅 LED0 常亮(电源位) / busy=跑马灯 0→7 (原厂 led_all 产测式) /
#       done=全亮 (worker 数秒后回 idle) / error=LED7 慢闪
# 注: 手动 sys.sh op=led 的写入会被本循环在 ~1s 内覆盖 (v1 已知取舍)。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
SYSLED=/sys/class/led_status_set/status_set
STATEF=/var/lib/transcode/led.state
[ -e "$SYSLED" ] || exit 0
on()  { printf '%s, 1000, 0, 0\n' "$1" > "$SYSLED" 2>/dev/null || true; }
off() { printf '%s, 0, 0, 0\n' "$1" > "$SYSLED" 2>/dev/null || true; }
alloff() { for i in 0 1 2 3 4 5 6 7; do off $i; done; }
cur=""
while true; do
  st=$(awk '{print $1}' "$STATEF" 2>/dev/null)
  [ -n "$st" ] || st=idle
  case "$st" in
    busy)
      [ "$cur" != busy ] && alloff
      i=0
      while [ $i -lt 8 ]; do on $i; usleep 150000; off $i; i=$((i+1)); done
      ;;
    done)
      for i in 0 1 2 3 4 5 6 7; do on $i; done
      sleep 1
      ;;
    error)
      [ "$cur" != error ] && alloff
      on 7; usleep 600000; off 7; usleep 600000
      ;;
    *)
      [ "$cur" != idle ] && { alloff; on 0; }
      sleep 1
      ;;
  esac
  cur=$st
done
