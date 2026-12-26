#!/bin/sh
# LED 状态灯循环 v3 — 读 /var/lib/transcode/led.state (transcode-worker 写) 驱动指示灯
# 硬件 ABI: /sys/class/led_status_set/status_set 写 "id, a, b, c"。
#   v2 实测: 驱动二值化 (非零值恒全亮, 无亮度层次) → 呼吸必须软件 PWM (本循环实现)。
# 灯位含义 (webui 标注): id0..3 = DL_4..DL_1 (进度条组) / id4 = CLOUD /
#   id5 = SD_ACT / id6 = USB20 / id7 = USB30。
# 语义 (用户确认原厂逻辑 + 本机约定):
#   系统正常 (idle): LED4(CLOUD) 呼吸 (PWM 三角波, 周期 ~2s)
#   转码中 (busy): DL 组 3→2→1→0 依次循环跑马, LED4 定格亮
#   完成 (done): DL 全亮 (worker 数秒后回 idle) / 出错 (error): DL 整组慢闪 + LED4 熄
#   SD_ACT/USB20/USB30: 对应接口有设备插入 → 常亮; 读写活跃 → 闪烁; 无设备 → 熄。
#     检测: sdX 块设备 (排除系统盘 sda) 的 sysfs 路径含 usb 总线号 + 根集线器 speed
#           (480=USB2 / 5000=USB3); 活跃 = /proc/diskstats 该盘扇区计数变化。
#     SD: /sys/block/mmcblk0 存在与否。手动 sys.sh 写 5-7 会被本循环按上行规则覆盖。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
SYSLED=/sys/class/led_status_set/status_set
STATEF=/var/lib/transcode/led.state
[ -e "$SYSLED" ] || exit 0

# 输出缓存: 状态没变不重复写 sysfs
L0=-1; L1=-1; L2=-1; L3=-1; L4=-1; L5=-1; L6=-1; L7=-1
setled() { # $1=id $2=value(0|1000)
  case $1 in
    0) [ "$L0" = "$2" ] && return; L0=$2 ;;
    1) [ "$L1" = "$2" ] && return; L1=$2 ;;
    2) [ "$L2" = "$2" ] && return; L2=$2 ;;
    3) [ "$L3" = "$2" ] && return; L3=$2 ;;
    4) [ "$L4" = "$2" ] && return; L4=$2 ;;
    5) [ "$L5" = "$2" ] && return; L5=$2 ;;
    6) [ "$L6" = "$2" ] && return; L6=$2 ;;
    7) [ "$L7" = "$2" ] && return; L7=$2 ;;
  esac
  printf '%s, %s, 0, 0\n' "$1" "$2" > "$SYSLED" 2>/dev/null || true
}
# 启动同步: 先全灭一次再进循环 (缓存与真实状态对齐)
for i in 0 1 2 3 4 5 6 7; do printf '%s, 0, 0, 0\n' "$i" > "$SYSLED" 2>/dev/null || true; done
L0=0; L1=0; L2=0; L3=0; L4=0; L5=0; L6=0; L7=0

readst() { awk '{print $1}' "$STATEF" 2>/dev/null; }

# --- 插入/活跃检测 (每 tick 调用; 计数 tick 驱动闪烁相位) ---
tick=0
u20_dev=""; u30_dev=""; u20_prev=""; u30_prev=""; u20_act=-99; u30_act=-99
sd_prev=""; sd_act=-99
ds_sum() { # $1=设备名 → 输出 读写扇区和, 无则空
  awk -v d="$1" '$3==d {print $6+$10}' /proc/diskstats 2>/dev/null
}
scan_usb() { # 按总线速度归类当前 sdX 存储设备到 u20_dev/u30_dev
  u20_dev=""; u30_dev=""
  for d in /sys/block/sd*; do
    [ -e "$d" ] || continue
    link=$(readlink "$d" 2>/dev/null)
    case "$link" in *usb*) ;; *) continue ;; esac
    n=$(printf '%s' "$link" | sed 's|.*/usb\([0-9][0-9]*\)/.*|\1|')
    spd=$(cat "/sys/bus/usb/devices/usb$n/speed" 2>/dev/null)
    dev=${d##*/}
    if [ "$spd" = 5000 ]; then
      [ -z "$u30_dev" ] && u30_dev=$dev
    elif [ -z "$u20_dev" ]; then
      u20_dev=$dev  # 480 或 speed 读不到时保守归 USB2
    fi
  done
}
# $1=led id $2=设备名(空=无) $3=上次计数(全局变量名间接) — 用专属变量避免 POSIX 间接引用麻烦, 展开写:
upd_usb() { # 分别更新 USB20(id6)/USB30(id7)
  scan_usb
  # USB20
  if [ -n "$u20_dev" ]; then
    cur=$(ds_sum "$u20_dev")
    if [ -n "$cur" ] && [ "$cur" != "$u20_prev" ] && [ -n "$u20_prev" ]; then u20_act=$tick; fi
    u20_prev=$cur
    if [ $((tick - u20_act)) -lt 6 ]; then
      [ $((tick / 4 % 2)) = 0 ] && setled 6 1000 || setled 6 0
    else setled 6 1000; fi
  else u20_prev=""; setled 6 0; fi
  # USB30
  if [ -n "$u30_dev" ]; then
    cur=$(ds_sum "$u30_dev")
    if [ -n "$cur" ] && [ "$cur" != "$u30_prev" ] && [ -n "$u30_prev" ]; then u30_act=$tick; fi
    u30_prev=$cur
    if [ $((tick - u30_act)) -lt 6 ]; then
      [ $((tick / 4 % 2)) = 0 ] && setled 7 1000 || setled 7 0
    else setled 7 1000; fi
  else u30_prev=""; setled 7 0; fi
  # SD_ACT(id5): mmcblk0
  if [ -e /sys/block/mmcblk0 ]; then
    cur=$(ds_sum mmcblk0)
    if [ -n "$cur" ] && [ "$cur" != "$sd_prev" ] && [ -n "$sd_prev" ]; then sd_act=$tick; fi
    sd_prev=$cur
    if [ $((tick - sd_act)) -lt 6 ]; then
      [ $((tick / 4 % 2)) = 0 ] && setled 5 1000 || setled 5 0
    else setled 5 1000; fi
  else sd_prev=""; setled 5 0; fi
}

cur=""; bp=0; acc=0; chase=3; chase_t=0; err_t=0
while true; do
  tick=$((tick + 1))
  upd_usb
  st=$(readst); [ -n "$st" ] || st=idle
  if [ "$st" != "$cur" ]; then
    cur=$st; bp=0; acc=0; chase=3; chase_t=0; err_t=0
    case "$st" in
      busy)  setled 0 0; setled 1 0; setled 2 0; setled 3 0; setled 4 1000 ;;
      done)  setled 0 1000; setled 1 1000; setled 2 1000; setled 3 1000; setled 4 1000 ;;
      error) setled 4 0 ;;
      *)     setled 0 0; setled 1 0; setled 2 0; setled 3 0 ;;
    esac
  fi
  case "$cur" in
    busy)
      chase_t=$((chase_t + 1))
      if [ $chase_t -ge 4 ]; then
        chase_t=0
        setled 0 0; setled 1 0; setled 2 0; setled 3 0
        chase=$((chase - 1)); [ $chase -lt 0 ] && chase=3
        setled $chase 1000
      fi
      ;;
    error)
      err_t=$((err_t + 1))
      if [ $err_t -ge 6 ]; then
        err_t=0
        if [ "$L0" = 1000 ]; then setled 0 0; setled 1 0; setled 2 0; setled 3 0;
        else setled 0 1000; setled 1 1000; setled 2 1000; setled 3 1000; fi
      fi
      ;;
    done)
      : # DL 全亮已在入口点亮, 等 worker 回 idle
      ;;
    *)
      # LED4 呼吸: 三角波占空比 (周期 40 tick≈2s) + sigma-delta 调制到 50ms tick
      bp=$((bp + 1)); [ $bp -ge 40 ] && bp=0
      if [ $bp -lt 20 ]; then duty=$((bp * 5)); else duty=$((195 - bp * 5)); fi
      acc=$((acc + duty))
      if [ $acc -ge 100 ]; then setled 4 1000; acc=$((acc - 100)); else setled 4 0; fi
      ;;
  esac
  usleep 50000
done
