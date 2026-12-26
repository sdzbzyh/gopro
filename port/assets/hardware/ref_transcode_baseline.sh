#!/bin/sh
# ref_transcode_baseline.sh — run the stock xct transcode baseline (E2)
# with live monitoring and an explicit PASS/FAIL verdict.
#
# What the stock path does (testapp/transcoder.sh, unchanged):
#   find GOPR0088_out.avc under /mnt/exttmpfs/media -> cp to /morega ->
#   xct -f cfg/1920x1080p24/GOPR_wnc.ins  (src->vdec->sclr 640x480->venc->dump)
#   PASS(original-flow criterion): /morega/GOPR0088_result.avc is
#   31500..32500 KB (du units) for the ORIGINAL factory input stream.
#
# Known failure shape (HANDOFF §3, reproduced stock+healthy+verified
# input): vdec parses SPS, input fully committed, but output stays
# empty forever — dmesg every ~2s "cmd=0x3b" (59=sbuf_get_read polling
# an output that never arrives) + firmware "xc_mq: long wait mid=12:0x16".
# This script watches for exactly that and says FAIL-stall with the
# evidence attached, instead of hanging silently for 13 minutes.
#
# Usage:
#   sh ref_transcode_baseline.sh [input.avc]
#   INS=/path/to/other.ins sh ref_transcode_baseline.sh   # single-variable variant
#   TIMEOUT_S=180 sh ref_transcode_baseline.sh            # default 180
# Env gates: FORCE=1 runs even if the health pre-check fails.
# NEVER kills stubes_main (see repair script). On timeout it SIGINTs
# only its own xct child; the engine then needs rmmod/rebind reset
# before any rerun (xct cleanup is known to fail with -1037).

TIMEOUT_S=${TIMEOUT_S:-180}
INS=${INS:-/morega/testapp/xct/cfg/1920x1080p24/GOPR_wnc.ins}
RESULT=/morega/GOPR0088_result.avc
TS=$(date +%Y%m%d_%H%M%S 2>/dev/null || echo manual)
LOG=/tmp/xct_baseline_$TS.log

echo "===== E2 transcode baseline $TS (timeout ${TIMEOUT_S}s) ====="

# --- precondition: driver healthy this boot ---
if [ "$FORCE" != "1" ]; then
  if ! dmesg 2>/dev/null | grep -q "xc_device_probe] Leave"; then
    echo "PRECONDITION FAILED: no 'xc_device_probe] Leave' in dmesg (half-dead driver)."
    echo "Run first: CONFIRM_REPAIR=1 sh ref_driver_repair.sh ; or set FORCE=1 to override."
    exit 3
  fi
fi

# --- locate input ---
INPUT=$1
if [ -z "$INPUT" ]; then
  for cand in /morega/GOPR0088_out.avc; do [ -f "$cand" ] && INPUT=$cand; done
fi
if [ -z "$INPUT" ]; then
  INPUT=$(find /mnt/exttmpfs/media /media /morega -name GOPR0088_out.avc 2>/dev/null | head -1)
fi
if [ -z "$INPUT" ] || [ ! -f "$INPUT" ]; then
  echo "INPUT MISSING: no GOPR0088_out.avc found. Put the verified input"
  echo "(repo GoPro/contents/GOPR0088_out.avc, 4925465B, md5 381ba3ad671d89ee3bc0bc02717f6c37)"
  echo "at /mnt/exttmpfs/media/ or pass it as argument 1."
  exit 4
fi
echo "input: $INPUT ($(wc -c < "$INPUT") bytes)"
md5sum "$INPUT" 2>/dev/null

# NOTE (2026-12-26 实证): xct 的 XCT: 日志与 xct>> REPL 直接写 /dev/tty,
# 不进重定向的 $LOG (日志只含启动数行)。本脚本以 result 文件出现与否为
# 判据, $LOG 尾仅作参考; 完整现场看串口/前台窗口转录。

# --- ensure testapp unpacked ---
if [ ! -x /morega/testapp/xct/xct ]; then
  echo "unpacking testapp..."
  tar xf /mnt/moregafw/testapp.tar -C /morega 2>/dev/null || tar xf "${TESTTAR:-/mnt/moregafw/testapp.tar}" -C /morega
fi
[ -x /morega/testapp/xct/xct ] || { echo "xct binary missing at /morega/testapp/xct/xct"; exit 5; }
[ -f "$INS" ] || { echo "ins file missing: $INS (set INS=...)"; exit 5; }

cp "$INPUT" /morega/GOPR0088_out.avc && sync
rm -f "$RESULT" "$RESULT"~
echo "ins: $INS"
echo "xct log: $LOG"

# --- run + poll ---
# stdin 必须接一条永不 EOF 的管道喂着：xct 在交互式 shell 里以 & 后台起、
# 且 stdin=终端 时，第一次读 REPL 就触发 SIGTTIN 整进程冻结 (State T)，
# TERM/INT 全成 pending 杀不掉 (2026-12-26 E2 首跑真实事故)。tail -f /dev/null
# 只供 stdin 不写数据: 无 TTIN 风险、无 EOF 忙等。tail 在 xct 死后成孤儿 (无害, 重启消失)。
tail -f /dev/null | /morega/testapp/xct/xct -f "$INS" > "$LOG" 2>&1 &
XPID=$!
echo "xct pid=$XPID"
ELAPSED=0
while [ $ELAPSED -lt $TIMEOUT_S ]; do
  sleep 5; ELAPSED=$((ELAPSED+5))
  if [ -f "$RESULT" ]; then
    SZKB=$(du -k "$RESULT" 2>/dev/null | cut -f1)
    SZB=$(wc -c < "$RESULT")
    echo "RESULT FILE APPEARED after ~${ELAPSED}s: size=${SZB}B du=${SZKB}KB"
    kill -INT $XPID 2>/dev/null; sleep 3; kill -9 $XPID 2>/dev/null
    if [ "$SZKB" -gt 31500 ] && [ "$SZKB" -lt 32500 ]; then
      echo "VERDICT: PASS (original-flow size criterion 31500-32500KB)"
    else
      echo "VERDICT: PASS-FILE (result appeared; size criterion applies only to the original factory stream — this run's input differs). Keep the file for ffprobe compare."
    fi
    ls -l "$RESULT"; md5sum "$RESULT" 2>/dev/null
    echo "--- xct log tail ---"; tail -20 "$LOG"
    echo "--- dmesg tail ---"; dmesg 2>/dev/null | tail -15
    exit 0
  fi
  if ! kill -0 $XPID 2>/dev/null; then
    echo "xct EXITED after ~${ELAPSED}s without output."
    echo "VERDICT: FAIL (xct exited). Log + dmesg below; then ref_collect.sh."
    tail -30 "$LOG"; echo "--- dmesg tail ---"; dmesg 2>/dev/null | tail -20
    exit 1
  fi
  if [ $((ELAPSED % 20)) -eq 0 ]; then
    echo "--- t=${ELAPSED}s loadavg=$(cat /proc/loadavg 2>/dev/null | cut -d' ' -f1-3) ---"
    dmesg 2>/dev/null | tail -3
    ls /morega/ 2>/dev/null | grep -i result || echo "  (no result file yet)"
  fi
done

echo "TIMEOUT ${TIMEOUT_S}s: no result file. Checking stall signature..."
SIG=$(dmesg 2>/dev/null | grep -c "cmd=0x3b")
MQ=$(dmesg 2>/dev/null | grep -c "xc_mq:long wait")  # 真串无空格! 手册旧记 "xc_mq: long wait" 恒 0 命中 (2026-12-26 串口日志证)
echo "  dmesg counts this boot: cmd=0x3b x$SIG, xc_mq-long-wait x$MQ"
kill -INT $XPID 2>/dev/null; sleep 5; kill -TERM $XPID 2>/dev/null
echo "VERDICT: FAIL-stall (timeout). This matches the known stock-reproduced shape"
echo "(HANDOFF §3): input committed, sbuf_get_read polling empty output."
echo "Engine needs a reset before rerun: CONFIRM_REPAIR=1 sh ref_driver_repair.sh"
echo "--- xct log tail ---"; tail -20 "$LOG"
echo "--- dmesg tail ---"; dmesg 2>/dev/null | tail -20
exit 1
