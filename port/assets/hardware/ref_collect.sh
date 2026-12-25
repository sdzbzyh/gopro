#!/bin/sh
# ref_collect.sh — READ-ONLY evidence bundle for one experiment run.
#
# Writes /tmp/gopro_collect_<timestamp>/ with plain-text captures, then
# tars it to /tmp/gopro_collect_<timestamp>.tar.gz and prints its md5.
# Pull it off the box (scp on Alpine; stock has no scp client side —
# use the serial log, an http server, or paste key files) and drop it
# in the repo under analysis/logs/ for the next analysis round.
#
# Usage:  sh ref_collect.sh [label]     # e.g. sh ref_collect.sh E2-stock-58
# NEVER modifies system state (dmesg read, ls, cat, md5sum only).

LABEL=${1:-run}
TS=$(date +%Y%m%d_%H%M%S 2>/dev/null || echo manual)
OUTDIR=/tmp/gopro_collect_${TS}_${LABEL}
mkdir -p "$OUTDIR"
echo "collecting into $OUTDIR ..."

{ uname -a; cat /proc/cmdline 2>/dev/null; echo; cat /etc/os-release 2>/dev/null; cat /etc/gopro-release 2>/dev/null; hostname 2>/dev/null; } > "$OUTDIR/00-identity.txt" 2>&1
{ free 2>/dev/null; echo; head -20 /proc/meminfo; echo; cat /proc/loadavg; } > "$OUTDIR/01-memory.txt" 2>&1
{ df -h 2>/dev/null || df; echo; mount; echo; cat /proc/partitions; } > "$OUTDIR/02-mounts.txt" 2>&1
{ lsmod 2>/dev/null; echo; grep -i xc /proc/devices; echo; ls -l /dev/vixs/ 2>/dev/null; } > "$OUTDIR/03-driver.txt" 2>&1
dmesg > "$OUTDIR/04-dmesg-full.txt" 2>&1
{ ps 2>/dev/null || ps w; echo; ifconfig 2>/dev/null || ip addr 2>/dev/null; } > "$OUTDIR/05-process-net.txt" 2>&1
{ ls -la /morega/ /mnt/moregafw/ /mnt/moregafw/xc6drv/ /lib/firmware/xcode6* 2>/dev/null; echo; md5sum /mnt/moregafw/xc6drv/xcdrv.ko /lib/modules/3.10.12/xc6drv/xcdrv.ko /morega/testapp/xc6drv/xcdrv.ko /lib/firmware/xcode6_*.bin 2>/dev/null; } > "$OUTDIR/06-files.txt" 2>&1
for f in /system/morega.log /system/1210sheppard_debug.log /morega/morega.log; do
  [ -f "$f" ] && tail -300 "$f" > "$OUTDIR/07-$(basename "$f").tail" 2>&1
done
{ ls -la /tmp/*.log 2>/dev/null; for f in /tmp/xct_baseline_*.log; do [ -f "$f" ] && { echo "===== $f ====="; tail -50 "$f"; }; done; } > "$OUTDIR/08-xct-logs.txt" 2>&1
[ -f /morega/GOPR0088_result.avc ] && { ls -l /morega/GOPR0088_result.avc; md5sum /morega/GOPR0088_result.avc; } >> "$OUTDIR/06-files.txt" 2>&1

cd /tmp && tar czf "${OUTDIR}.tar.gz" "$(basename "$OUTDIR")" 2>/dev/null
echo "bundle: ${OUTDIR}.tar.gz"
md5sum "${OUTDIR}.tar.gz" 2>/dev/null
ls -l "${OUTDIR}.tar.gz"
echo "files inside: $(ls "$OUTDIR" | tr '\n' ' ')"
echo "Copy this tarball into the repo (analysis/logs/) with the experiment label from the manual."
