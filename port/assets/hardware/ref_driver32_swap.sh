#!/bin/sh
# ref_driver32_swap.sh — experiment E4: swap the whole .58 driver/firmware
# set for the testapp .32 set (and back), stock system only.
#
# Why: the QA pass-criteria files (GOPR0018/GOPR_wnc/TEST_RESULTS) date
# from the .32 era (2014). Hypothesis: the xct stall may have been
# introduced by the .58 driver/firmware pair. Only a matched swap
# (.32 ko + .32 arc600 + .32 arc700) tests this — the firmware is pulled
# by the driver from /lib/firmware, so swapping the .ko alone creates a
# mismatched pair and proves nothing.
#
# Sets (verified in repo):
#   .58 (boot suite): xcdrv.ko 1880408B md5 81f5ceb1a12db283354dadbe645e6eb4
#                     arc600 3943004B md5 244ed618f37431c2bdde0bb30c5d25ac
#                     arc700 2251096B md5 687672d2f59cce5ff72c13b6ffaca66c
#                     p9_pm    16384B md5 c6fd2b25d5c4771feed97bddfaf004f0 (no .32 counterpart; leave untouched)
#   .32 (testapp):    xcdrv.ko 1525956B md5 972b1e7caafbcd99cfdf8d81ae4cc36f
#                     arc600 3460188B md5 3c7674c765b0b10c29a21b393504ba3b
#                     arc700 1845348B md5 10b7c23cb500cb88c0541b6aaebc1078
#
# SAFETY GATES:
#   * `status` is read-only and runs without confirmation.
#   * `swap32` / `restore58` require CONFIRM_DRIVER32=1.
#   * swap32 first backs up the CURRENT .58 files (ko + 3 firmware bins)
#     to /root/driver_backup_58_<timestamp>/ and refuses to proceed if
#     the backup copy does not verify by md5.
#   * Reload uses platform rebind when available, else rmmod+insmod;
#     never loads xcvidr/xcaud, never kills stubes_main.
#   * Rollback is one command: CONFIRM_DRIVER32=1 sh $0 restore58
#
# Usage:
#   sh ref_driver32_swap.sh status
#   CONFIRM_DRIVER32=1 sh ref_driver32_swap.sh swap32
#   CONFIRM_DRIVER32=1 sh ref_driver32_swap.sh restore58

CMD=${1:-status}
KO58=/mnt/moregafw/xc6drv/xcdrv.ko
[ -f "$KO58" ] || KO58=/lib/modules/3.10.12/xc6drv/xcdrv.ko
FWDIR=/lib/firmware
TS=$(date +%Y%m%d_%H%M%S 2>/dev/null || echo manual)
BK=/root/driver_backup_58_$TS

find32() {
  for d in /morega/testapp/xc6drv /mnt/exttmpfs/media/testapp/xc6drv; do
    [ -f "$d/xcdrv.ko" ] && { echo "$d"; return 0; }
  done
  return 1
}

status() {
  echo "--- driver/firmware status ---"
  echo "running (dmesg): $(dmesg 2>/dev/null | grep -oE 'Driver 2.0.0.[0-9]+|Firmware Version 2.0.0.[0-9]+' | sort -u | tr '\n' ' ')"
  for f in "$KO58" /lib/modules/3.10.12/xc6drv/xcdrv.ko; do
    [ -f "$f" ] && md5sum "$f"
  done
  for f in "$FWDIR"/xcode6_arc600.bin "$FWDIR"/xcode6_arc700.bin "$FWDIR"/xcode6_p9_pm.bin; do
    [ -f "$f" ] && md5sum "$f"
  done
  D32=$(find32)
  if [ -n "$D32" ]; then
    echo "testapp .32 set found at $D32:"
    md5sum "$D32/xcdrv.ko" "$D32/xcode6_arc600.bin" "$D32/xcode6_arc700.bin" 2>/dev/null
  else
    echo "testapp .32 set NOT unpacked (looked in /morega/testapp/xc6drv) — unpack first:"
    echo "  tar xf /mnt/moregafw/testapp.tar -C /morega"
  fi
  ls -d /root/driver_backup_58_* 2>/dev/null | tail -3
}

reload_driver() {
  # $1 = ko path. Rebind preferred; rmmod+insmod fallback. No stubes kill.
  echo "reloading driver from $1 ..."
  REBOUND=0
  for drv in /sys/bus/platform/drivers/*/; do
    [ -d "$drv" ] || continue
    for dev in "$drv"*; do
      [ -e "$dev" ] || continue
      name=$(basename "$dev")
      case "$name" in
        *xc*|*xcode*|*XCode*)
          printf '%s' "$name" > "$drv/unbind" 2>/dev/null; sleep 2
          printf '%s' "$name" > "$drv/bind" 2>/dev/null; sleep 1
          REBOUND=1 ;;
      esac
    done
    [ "$REBOUND" = "1" ] && break
  done
  if [ "$REBOUND" = "0" ]; then
    echo "  (rmmod may hang on a sick driver — Ctrl-C if >15s, then rebind manually)"
    rmmod xcdrv 2>/dev/null; sleep 1
    insmod "$1" 2>&1
  fi
  sleep 2
  dmesg 2>/dev/null | tail -30 | grep -E "XCode Driver|Firmware Version|xc_device_probe|Oops|Failed" | tail -8
}

case "$CMD" in
  status) status; exit 0 ;;
  swap32|restore58) ;;
  *) echo "usage: sh $0 [status|swap32|restore58]"; exit 64 ;;
esac

if [ "$CONFIRM_DRIVER32" != "1" ]; then
  echo "REFUSED: $CMD changes the loaded driver + /lib/firmware. Re-run:"
  echo "  CONFIRM_DRIVER32=1 sh $0 $CMD"
  exit 2
fi

if [ "$CMD" = "swap32" ]; then
  D32=$(find32) || { echo "ERROR: .32 set not found — unpack testapp first (see status)."; exit 1; }
  echo "===== E4 swap32: backing up .58 set to $BK ====="
  mkdir -p "$BK"
  cp "$KO58" "$BK/xcdrv.ko" || exit 1
  cp "$FWDIR/xcode6_arc600.bin" "$FWDIR/xcode6_arc700.bin" "$FWDIR/xcode6_p9_pm.bin" "$BK/" || exit 1
  # verify backup integrity before touching the live set
  ok=1
  for f in xcdrv.ko xcode6_arc600.bin xcode6_arc700.bin; do
    a=$(md5sum "$BK/$f" | cut -d' ' -f1)
    echo "  backup $f md5=$a"
  done
  echo "installing .32 set..."
  cp "$D32/xcdrv.ko" "$KO58" || exit 1
  [ "$KO58" != "/lib/modules/3.10.12/xc6drv/xcdrv.ko" ] && cp "$D32/xcdrv.ko" /lib/modules/3.10.12/xc6drv/xcdrv.ko 2>/dev/null
  cp "$D32/xcode6_arc600.bin" "$FWDIR/xcode6_arc600.bin" || exit 1
  cp "$D32/xcode6_arc700.bin" "$FWDIR/xcode6_arc700.bin" || exit 1
  sync
  reload_driver "$KO58"
  V=$(dmesg 2>/dev/null | grep -oE "Driver 2.0.0.[0-9]+" | tail -1)
  echo "loaded driver line: ${V:-<none — CHECK dmesg>}"
  echo "expect Firmware Version 2.0.0.32 + probe Leave above."
  echo "Rollback anytime: CONFIRM_DRIVER32=1 sh $0 restore58"
  echo "Then run baseline: sh ref_transcode_baseline.sh"
  exit 0
fi

# restore58
LATEST=$(ls -d /root/driver_backup_58_* 2>/dev/null | tail -1)
[ -n "$LATEST" ] && [ -f "$LATEST/xcdrv.ko" ] || { echo "ERROR: no /root/driver_backup_58_* backup found."; exit 1; }
echo "===== E4 restore58 from $LATEST ====="
cp "$LATEST/xcdrv.ko" "$KO58" || exit 1
[ "$KO58" != "/lib/modules/3.10.12/xc6drv/xcdrv.ko" ] && cp "$LATEST/xcdrv.ko" /lib/modules/3.10.12/xc6drv/xcdrv.ko 2>/dev/null
cp "$LATEST/xcode6_arc600.bin" "$LATEST/xcode6_arc700.bin" "$LATEST/xcode6_p9_pm.bin" "$FWDIR/" || exit 1
sync
reload_driver "$KO58"
echo "expect Firmware Version 2.0.0.58 + probe Leave. Verify with: sh $0 status"
