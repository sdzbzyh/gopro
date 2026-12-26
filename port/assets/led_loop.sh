#!/bin/sh
# LED 状态灯循环 v2 — 读 /var/lib/transcode/led.state (transcode-worker 写) 驱动指示灯
# 硬件 ABI: /sys/class/led_status_set/status_set 写 "id, a, b, c"; A 通道亮 = (1000,0,0)。
# 灯位含义 (webui 标注): id0..3 = DL_4..DL_1 (进度条组) / id4 = CLOUD / id5 = SD_ACT /
#   id6 = USB20 / id7 = USB30。
# 原厂语义 (用户确认): 系统正常运行 → LED4(CLOUD) 呼吸; 转码中 → DL 组 3→0 依次循环跑马。
# 本循环只管 DL 组(0-3) 与 CLOUD(4); SD_ACT/USB20/USB30 (5-7) 不碰, 留给各子系统/手动。
# 模式: idle = LED4 呼吸(值斜坡 0→1000→0; 驱动若只认亮/灭则退化为相位闪烁, 观感待验)
#       busy = DL 3→2→1→0 跑马 (LED4 定格全亮) / done = DL 全亮 (worker 数秒后回 idle)
#       error = DL 组整组慢闪 (LED4 熄)
# 注: 手动 sys.sh op=led 写 5-7 不受影响; 写 0-4 会被本循环在下个步进覆盖 (v1 已知取舍)。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
SYSLED=/sys/class/led_status_set/status_set
STATEF=/var/lib/transcode/led.state
[ -e "$SYSLED" ] || exit 0
on()  { printf '%s, 1000, 0, 0\n' "$1" > "$SYSLED" 2>/dev/null || true; }
off() { printf '%s, 0, 0, 0\n' "$1" > "$SYSLED" 2>/dev/null || true; }
val() { printf '%s, %s, 0, 0\n' "$1" "$2" > "$SYSLED" 2>/dev/null || true; }
dl_off() { off 0; off 1; off 2; off 3; }
readst() { awk '{print $1}' "$STATEF" 2>/dev/null; }
# 睡 $1 毫秒 (50ms 切片); 期间状态变化则返回 1 (调用方立即重读状态)
sleep_chk() {
  ms=$1; base=$(readst)
  while [ $ms -gt 0 ]; do
    usleep 50000; ms=$((ms - 50))
    [ "$(readst)" != "$base" ] && return 1
  done
  return 0
}
cur=""
while true; do
  st=$(readst); [ -n "$st" ] || st=idle
  case "$st" in
    busy)
      [ "$cur" != busy ] && { dl_off; val 4 1000; }
      for i in 3 2 1 0; do
        off 0; off 1; off 2; off 3; on $i
        sleep_chk 200 || break
      done
      ;;
    done)
      [ "$cur" != done ] && { on 0; on 1; on 2; on 3; val 4 1000; }
      sleep_chk 500 || true
      ;;
    error)
      [ "$cur" != error ] && { dl_off; val 4 0; }
      on 0; on 1; on 2; on 3; sleep_chk 300 || continue
      off 0; off 1; off 2; off 3; sleep_chk 300 || true
      ;;
    *)
      [ "$cur" != idle ] && dl_off
      v=0; dir=1
      while :; do
        val 4 $v
        sleep_chk 45 || break
        v=$((v + dir * 100))
        [ $v -ge 1000 ] && { v=1000; dir=-1; }
        [ $v -le 0 ] && { v=0; dir=1; }
      done
      ;;
  esac
  cur=$st
done
