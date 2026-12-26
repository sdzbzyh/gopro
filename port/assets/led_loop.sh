#!/bin/sh
# LED 状态灯循环 v4 — 读 /var/lib/transcode/led.state (transcode-worker 写) 驱动指示灯
# 硬件 ABI (原厂驱动 supertube_led, 逆向确认): 写 "id, on, off, dimming" 到
#   /sys/class/led_status_set/status_set; 每灯状态 {on, off, dimming, remain, status},
#   内核 20ms timer 驱动:
#   - dimming=0, off=0: 静态 (on>0 常亮 / on=0 熄) — GPIO 开关, 值只看 >0 与否
#   - dimming=0, off>0: blink (on ms 亮 / off ms 灭循环) — 慎用: on>0&&off>0 的写入会
#     重置全部 8 灯的 remain/status, 勿在混用场景写 blink 模式
#   - dimming=1 且 id=4 (仅 LED4): 正弦呼吸 — 上升段 on ms / 下降段 off ms, 内核硬件
#     PWM 寄存器调光 (写一次即持续呼吸, 状态切换时改回静态模式)
#   本循环统一静态写法: 开 "id, 1, 0, 0" / 关 "id, 0, 0, 0"; 仅 LED4 idle 用调光写法。
# 灯位含义 (webui 标注): id0..3 = DL_4..DL_1 (进度条组) / id4 = CLOUD /
#   id5 = SD_ACT / id6 = USB20 / id7 = USB30。
# 语义: idle = LED4 呼吸 (驱动调光, 半周期 DIM_MS) / busy = DL 3→2→1→0 跑马 + LED4 常亮
#   done = DL 全亮 + LED4 常亮 / error = DL 整组慢闪 + LED4 熄
#   SD_ACT/USB20/USB30: 插入常亮、读写闪烁 (本循环静态开关模拟, 不用驱动 blink 以免
#   remain 复位干扰); 检测 = sdX sysfs 总线 speed 归类 + /proc/diskstats 扇区变化。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
SYSLED=/sys/class/led_status_set/status_set
STATEF=/var/lib/transcode/led.state
DIM_MS=1000   # LED4 呼吸半周期 (上升/下降各 DIM_MS); 设备实测后微调 (周期≈2*DIM_MS)
# 系统盘设备名 (如 sda/mmcblk0): USB 检测时排除, 否则系统盘(若走 USB 总线)会抢先占位
resolve_basename() { # $1=路径 → 逐跳 readlink 的最终 basename (相对目标取基名再拼 /dev/)
  _p=$1; _n=0
  while [ -L "$_p" ] && [ $_n -lt 10 ]; do
    _t=$(readlink "$_p" 2>/dev/null) || break
    [ -n "$_t" ] || break
    case "$_t" in /*) _p=$_t ;; *) _p=${_t##*/} ;; esac
    case "$_p" in /*) : ;; *) _p=/dev/$_p ;; esac
    _n=$((_n+1))
  done
  printf '%s' "${_p##*/}"
}
find_rootdev() { # 输出 "<分区名> <整盘名>": mounts 根源逐跳解链接; 整盘不在 /sys/block 时再用
               # 根 fs 设备号经 /sys/dev/block 反查分区名兜底 (源为 by-label//dev/root 等形态时)
  _src=$(awk '$2=="/"{s=$1} END{print s}' /proc/mounts)
  [ -n "$_src" ] || _src=$(df / 2>/dev/null | awk 'NR==2{print $1}')
  _part=$(resolve_basename "$_src")
  _rd=$(printf '%s' "$_part" | sed 's/[0-9]*$//; s/p$//')
  if [ ! -e "/sys/block/$_rd" ]; then
    _mm=$(stat -c '%t %T' / 2>/dev/null); _maj=${_mm%% *}; _min=${_mm##* }
    case "$_maj" in ''|*[!0-9a-fA-F]*) : ;;
      *) case "$_min" in ''|*[!0-9a-fA-F]*) : ;;
           *) _tgt=$(readlink "/sys/dev/block/$((0x$_maj)):$((0x$_min))" 2>/dev/null)
              if [ -n "$_tgt" ]; then
                _part=${_tgt##*/}
                _rd=$(printf '%s' "$_part" | sed 's/[0-9]*$//; s/p$//')
              fi ;;
         esac ;;
    esac
  fi
  printf '%s %s' "$_part" "$_rd"
}
_rootline=$(find_rootdev)
ROOTPART=${_rootline%% *}
ROOTDEV=${_rootline##* }
[ -e "$SYSLED" ] || exit 0

# 输出缓存 ("o"=亮/"x"=灭/"d"=调光中), 状态没变不重复写 sysfs
L0="-"; L1="-"; L2="-"; L3="-"; L4="-"; L5="-"; L6="-"; L7="-"
setled() { # $1=id $2=1|0 (静态模式)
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
  if [ "$2" = 1 ]; then printf '%s, 1, 0, 0\n' "$1" > "$SYSLED" 2>/dev/null || true;
  else printf '%s, 0, 0, 0\n' "$1" > "$SYSLED" 2>/dev/null || true; fi
}
dim4() { # LED4 进入驱动正弦呼吸 (只写一次, 驱动持续)
  [ "$L4" = d ] && return; L4=d
  printf '4, %s, %s, 1\n' "$DIM_MS" "$DIM_MS" > "$SYSLED" 2>/dev/null || true
}
# 启动同步全灭 (缓存对齐, 顺带把 LED4 从可能的调光模式切回静态)
for i in 0 1 2 3 4 5 6 7; do printf '%s, 0, 0, 0\n' "$i" > "$SYSLED" 2>/dev/null || true; done
L0=0; L1=0; L2=0; L3=0; L4=0; L5=0; L6=0; L7=0

# 状态读取已内联主循环 (builtin read 取首字段, 零 fork)

# --- 插入/活跃检测 (每 tick; tick 计数驱动闪烁相位) ---
tick=0
u20_dev=""; u30_dev=""; u20_prev=""; u30_prev=""; u20_act=-99; u30_act=-99
sd_prev=""; sd_act=-99
ds_sum() { # $1=dev → diskstats 第6+10字段和 (builtin read 逐行扫, 零 fork)
  while read -r _a _b _c _d _e _f _g _h _i _j _rest; do # _rest 吃尾部多余字段 (第11+个都是丢弃域)
    if [ "$_c" = "$1" ]; then echo $((_f + _j)); return; fi
  done < /proc/diskstats
}
scan_usb() {
  u20_dev=""; u30_dev=""
  for d in /sys/block/sd*; do
    [ -e "$d" ] || continue
    link=$(readlink "$d" 2>/dev/null)
    case "$link" in *usb*) ;; *) continue ;; esac
    n=$(printf '%s' "$link" | sed 's|.*/usb\([0-9][0-9]*\)/.*|\1|')
    spd=$(cat "/sys/bus/usb/devices/usb$n/speed" 2>/dev/null)
    dev=${d##*/}
    [ -n "$ROOTDEV" ] && [ "$dev" = "$ROOTDEV" ] && continue
    case "$ROOTPART" in "$dev"|"$dev"[0-9]*|"$dev"p[0-9]*) continue ;; esac
    if [ "$spd" = 5000 ]; then
      [ -z "$u30_dev" ] && u30_dev=$dev
    elif [ -z "$u20_dev" ]; then
      u20_dev=$dev
    fi
  done
}
# 目标电平: 活跃宽限内 200ms 方波闪烁, 否则插入=1/未插入=0
lvl() { # $1=act_tick → LVLRET (免 $() 子壳)
  if [ $((tick - $1)) -lt 6 ]; then LVLRET=$((1 - tick / 4 % 2)); else LVLRET=1; fi
}
upd_sdi() {
  [ $((tick % 20)) = 0 ] && scan_usb   # USB 扫描节流至 1s 一次 (readlink/sed/cat 各一次, 免每 tick fork)
  if [ -n "$u20_dev" ]; then
    cur=$(ds_sum "$u20_dev")
    if [ -n "$cur" ] && [ "$cur" != "$u20_prev" ] && [ -n "$u20_prev" ]; then u20_act=$tick; fi
    u20_prev=$cur; lvl $u20_act; setled 6 "$LVLRET"
  else u20_prev=""; setled 6 0; fi
  if [ -n "$u30_dev" ]; then
    cur=$(ds_sum "$u30_dev")
    if [ -n "$cur" ] && [ "$cur" != "$u30_prev" ] && [ -n "$u30_prev" ]; then u30_act=$tick; fi
    u30_prev=$cur; lvl $u30_act; setled 7 "$LVLRET"
  else u30_prev=""; setled 7 0; fi
  if [ -e /sys/block/mmcblk0 ]; then
    cur=$(ds_sum mmcblk0)
    if [ -n "$cur" ] && [ "$cur" != "$sd_prev" ] && [ -n "$sd_prev" ]; then sd_act=$tick; fi
    sd_prev=$cur; lvl $sd_act; setled 5 "$LVLRET"
  else sd_prev=""; setled 5 0; fi
}

cur=""; chase=3; chase_t=0; err_t=0; err_phase=0
while true; do
  tick=$((tick + 1))
  upd_sdi
  st=""; { IFS= read -r _line < "$STATEF"; } 2>/dev/null || true
  set -- $_line; [ -n "$1" ] && st=$1; [ -n "$st" ] || st=idle
  if [ "$st" != "$cur" ]; then
    cur=$st; chase=3; chase_t=0; err_t=0; err_phase=0
    case "$st" in
      busy)  setled 0 0; setled 1 0; setled 2 0; setled 3 0; setled 4 1 ;;
      done)  setled 0 1; setled 1 1; setled 2 1; setled 3 1; setled 4 1 ;;
      error) setled 4 0 ;;
      *)     setled 0 0; setled 1 0; setled 2 0; setled 3 0; dim4 ;;
    esac
  fi
  case "$cur" in
    busy)
      chase_t=$((chase_t + 1))
      if [ $chase_t -ge 4 ]; then
        chase_t=0
        setled 0 0; setled 1 0; setled 2 0; setled 3 0
        chase=$((chase - 1)); [ $chase -lt 0 ] && chase=3
        setled $chase 1
      fi
      ;;
    error)
      err_t=$((err_t + 1))
      if [ $err_t -ge 6 ]; then
        err_t=0; err_phase=$((1 - err_phase))
        setled 0 $err_phase; setled 1 $err_phase; setled 2 $err_phase; setled 3 $err_phase
      fi
      ;;
    *)
      : # idle/done: LED4 由驱动调光或静态保持, 无事可做
      ;;
  esac
  usleep 50000
done
