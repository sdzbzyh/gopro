#!/bin/sh
# load_probe.sh — 只读负载取证探针 (在设备串口 shell 上运行, 不改任何状态)
# 背景: 静止时 load average ~2.x 但 top 全进程 0% CPU → 区分三种可能:
#   (a) 开机突发后均值衰减 (1m>5m>15m 且持续下降, 无 R/D 任务常驻)
#   (b) 内核线程卡在 D 状态 (不可中断睡眠, top 默认不显示内核线程)
#   (c) 某用户进程高频 fork/exec tick (ctxt/processes 暴涨 + 该进程 utime 暴涨)
# 用法: sh load_probe.sh [quick]    # quick=约15s; 默认=约2分钟序列采样
# 环境: LP_SECS=120 可调序列总时长(秒, 10s 一采)
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
MODE=${1:-full}
SECS=${LP_SECS:-120}
case "$MODE" in quick) STEP=5; DELTA=5 ;; *) STEP=10; DELTA=10 ;; esac
[ "$MODE" = quick ] && SECS=15

echo "===== load_probe $(date) ====="
echo "--- uptime / loadavg 起点 ---"
cat /proc/uptime 2>/dev/null
cat /proc/loadavg

echo "--- 在册进程状态普查 (Name/State) ---"
awk '/^Name:/{n=$2} /^State:/{c[$2"\t"n]++} END{for(k in c) print c[k], k}' /proc/[0-9]*/status 2>/dev/null | sort -rn | head -30
echo "State 计数汇总:"
awk '/^State:/{c[$2]++} END{for(k in c) printf "%s=%d ", k, c[k]; print ""}' /proc/[0-9]*/status 2>/dev/null

echo "--- 处于 R 或 D 状态的任务 (pid name state wchan cmdline) ---"
for p in /proc/[0-9]*; do
  [ -r "$p/status" ] || continue
  st=$(awk '/^State:/{print $2; exit}' "$p/status" 2>/dev/null)
  case "$st" in R|D)
    nm=$(awk '/^Name:/{print $2; exit}' "$p/status" 2>/dev/null)
    wc=$(cat "$p/wchan" 2>/dev/null | tr -d '\r\n')
    cl=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null | cut -c1-80)
    echo "${p##*/} $nm $st wchan=$wc cmd=[$cl]"
    if [ "$st" = D ]; then
      echo "  stack:"; head -8 "$p/stack" 2>/dev/null | sed 's/^/    /'
      grep -E '^(voluntary|nonvoluntary)_ctxt_switches' "$p/status" 2>/dev/null | sed 's/^/    /'
    fi
    ;;
  esac
done

echo "--- led-loop/worker 部署核对 ---"
md5sum /usr/local/libexec/led-loop 2>/dev/null
ls -l /proc/[0-9]*/exe 2>/dev/null | grep -E "led-loop|transcode" | head -5
for p in $(pidof led-loop transcode-worker 2>/dev/null); do
  echo "pid=$p exe=$(readlink /proc/$p/exe 2>/dev/null) cmd=[$(tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null | cut -c1-90)]"
done

echo "--- CPU 时间增量采样 (${DELTA}s 窗口): 各进程 utime+stime 增量 TOP ---"
snap() { # $1=输出文件
  : > "$1"
  for p in /proc/[0-9]*; do
    [ -r "$p/stat" ] || continue
    awk -v pid="${p##*/}" '{
      s=$0; sub(/^.*\) /,"",s); n=split(s,a," ")
      nm=$0; sub(/^.*\(/,"",nm); sub(/\).*/,"",nm)
      print pid, a[12]+a[13], nm
    }' "$p/stat" 2>/dev/null >> "$1"
  done
}
snap /tmp/lp_a.txt
awk '/^cpu /{print "cpu",$2+$3+$4+$5+$6+$7+$8} /^intr /{print "intr",$2} /^ctxt/{print "ctxt",$2} /^processes/{print "proc",$2}' /proc/stat > /tmp/lp_sa.txt 2>/dev/null
cp /proc/interrupts /tmp/lp_ia.txt 2>/dev/null
sleep $DELTA
snap /tmp/lp_b.txt
awk '/^cpu /{print "cpu",$2+$3+$4+$5+$6+$7+$8} /^intr /{print "intr",$2} /^ctxt/{print "ctxt",$2} /^processes/{print "proc",$2}' /proc/stat > /tmp/lp_sb.txt 2>/dev/null
awk 'NR==FNR{a[$1]=$2; next} {d=$2-a[$1]; if (d>0) print $1, "=", d}' /tmp/lp_sa.txt /tmp/lp_sb.txt
echo "(增量单位: /proc/stat tick; cpu=用户+系统+idle 总步数, ctxt=上下文切换, proc=新进程数, intr=中断数)"
awk 'NR==FNR{c[$1]=$2; n[$1]=$3; next} {d=$2-c[$1]; if (d>=5) print d, $1, n[$1]}' /tmp/lp_a.txt /tmp/lp_b.txt | sort -rn | head -15
echo "(jiffies 增量 TOP15; 内核线程新旧 pid 对不上会自动缺席 —— 名单见上方 R/D 普查)"

echo "--- 中断增量 TOP (/proc/interrupts, ${DELTA}s) ---"
awk 'NR==FNR{for(i=2;i<=NF;i++) s[i]+=$i; next}
     {for(i=2;i<=NF;i++){d=$i-s[i]; if(d>0) printf "%d %s\n", d, $1}}' /tmp/lp_ia.txt /proc/interrupts 2>/dev/null | sort -rn | head -8

echo "--- loadavg 时间序列 (${SECS}s, 每 ${STEP}s) ---"
t=0
while [ $t -le $SECS ]; do
  printf 't=%3ds uptime=%s load=%s\n' "$t" "$(cut -d' ' -f1 /proc/uptime 2>/dev/null)" "$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null)"
  t=$((t + STEP)); [ $t -le $SECS ] && sleep $STEP
done

echo "--- thermal zones (功耗对照用) ---"
for z in /sys/class/thermal/thermal_zone*; do
  [ -e "$z/temp" ] && echo "$z type=$(cat $z/type 2>/dev/null) temp=$(cat $z/temp 2>/dev/null)"
done
echo "--- dmesg 近尾重复行 TOP (计数>2 的行) ---"
dmesg 2>/dev/null | tail -200 | sort | uniq -c | sort -rn | head -10
rm -f /tmp/lp_a.txt /tmp/lp_b.txt /tmp/lp_sa.txt /tmp/lp_sb.txt /tmp/lp_ia.txt
echo "===== load_probe done ====="
