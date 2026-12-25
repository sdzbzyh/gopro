#!/bin/sh
# ref_driver_repair.sh — recover a half-dead xcdrv (order-8 Oops) probe.
#
# Root cause (HANDOFF §1/§2.5): at insmod time the box is fragmented
# (page cache ~191MB, max contiguous block 0), init_log_buf's order-8
# (1MB) allocation fails, the driver never checks the return, NULL
# deref -> probe aborts -> every open() returns EPERM. Reboot does NOT
# fix it deterministically; freeing+compacting then re-running probe does.
#
# Preferred path: platform rebind (unbind/bind) — avoids rmmod, which
# HANGS on the half-dead driver (Ctrl-C interrupts it, but rebind is
# cleaner). Fallback: rmmod (Ctrl-C if stuck >15s) + insmod.
#
# SAFETY GATES (by design):
#   * Refuses to run unless CONFIRM_REPAIR=1.
#   * NEVER runs rc.xcode6 wholesale (its rmmod segment hangs).
#   * NEVER loads xcvidr.ko / xcaud.ko (unloadable on this SKU, stock
#     also never loads them).
#   * NEVER kills stubes_main (overheat watchdog revives it in 5s and
#     feeds the hardware watchdog; killing both resets the box ~60s).
#     Idle stubes holds no engine session (RUNNING_JOBS=0).
#
# Usage:
#   CONFIRM_REPAIR=1 sh ref_driver_repair.sh
#   KO=/path/to/xcdrv.ko CONFIRM_REPAIR=1 sh ref_driver_repair.sh   # override module
# Env: KO (default: first existing of the stock locations below)

if [ "$CONFIRM_REPAIR" != "1" ]; then
  echo "ref_driver_repair: REFUSED — this unbinds/rebinds (or rmmods) xcdrv."
  echo "Re-run as:  CONFIRM_REPAIR=1 sh $0"
  echo "Read HANDOFF §4 [下次继续] first. Serial console attached recommended."
  exit 2
fi

echo "===== ref_driver_repair $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ====="

# --- 1) free memory: drop caches + compact (the actual fix) ---
echo "[1/4] sync + drop_caches + compact_memory"
sync
echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
if [ -f /proc/sys/vm/compact_memory ]; then echo 1 > /proc/sys/vm/compact_memory 2>/dev/null; fi
free 2>/dev/null || head -3 /proc/meminfo
echo "  (want a free line well above the boot-time ~5MB, and ideally >100MB)"

healthy() { dmesg 2>/dev/null | grep -q "xc_device_probe] Leave"; }

# --- 2) re-run probe: rebind preferred, rmmod+insmod fallback ---
echo "[2/4] re-running probe (rebind preferred)..."
BOUND=0
for drv in /sys/bus/platform/drivers/*/; do
  [ -d "$drv" ] || continue
  for dev in "$drv"*; do
    [ -e "$dev" ] || continue
    name=$(basename "$dev")
    case "$name" in
      *xc*|*xcode*|*XCode*)
        echo "  unbind $name from $drv"
        printf '%s' "$name" > "$drv/unbind" 2>/dev/null
        sleep 2
        echo "  bind $name"
        printf '%s' "$name" > "$drv/bind" 2>/dev/null
        sleep 1
        BOUND=1
        ;;
    esac
  done
  [ "$BOUND" = "1" ] && break
done

if ! healthy; then
  if [ -z "$KO" ]; then
    for cand in /mnt/moregafw/xc6drv/xcdrv.ko /lib/modules/3.10.12/xc6drv/xcdrv.ko /morega/testapp/xc6drv/xcdrv.ko; do
      [ -f "$cand" ] && { KO="$cand"; break; }
    done
  fi
  echo "[2/4] rebind unavailable/failed -> rmmod+insmod fallback (KO=${KO:-NONE})"
  echo "  NOTE: rmmod on a half-dead xcdrv can hang. If it runs >15s, Ctrl-C and use rebind instead."
  rmmod xcdrv 2>/dev/null
  sleep 1
  [ -n "$KO" ] && insmod "$KO" 2>&1
  sleep 2
else
  echo "[2/4] probe Leave present after rebind"
fi

# --- 3) verify ---
echo "[3/4] verify:"
dmesg 2>/dev/null | tail -80 | grep -E "Oops|page allocation|Going to upload|PROC0|Firmware Version|xc_device_probe" | tail -15
if healthy; then
  echo "  VERIFY: probe completed (Firmware Version + probe Leave)."
else
  echo "  VERIFY: STILL BROKEN — do not run transcode. Save full dmesg (ref_collect.sh) and retry step 1 once."
  exit 1
fi

# --- 4) device nodes (rc.xcode6's mknod segment is unreliable) ---
echo "[4/4] ensuring /dev/vixs nodes..."
MAJOR=$(awk '/xcodedrv/{print $1; exit}' /proc/devices 2>/dev/null)
[ -n "$MAJOR" ] || MAJOR=120
echo "  major=$MAJOR"
mkdir -p /dev/vixs
i=0
for n in xcodedrv xcodedrv2 xcodedrv3 xcodedrv4; do
  [ -e "/dev/vixs/$n" ] || mknod "/dev/vixs/$n" c "$MAJOR" $i
  chmod 666 "/dev/vixs/$n" 2>/dev/null
  i=$((i+1))
done
[ -e /dev/vixs/xcodeio ]    || mknod /dev/vixs/xcodeio    c "$MAJOR" 4;  chmod 666 /dev/vixs/xcodeio 2>/dev/null
[ -e /dev/vixs/xcodevideo ] || mknod /dev/vixs/xcodevideo c "$MAJOR" 8;  chmod 666 /dev/vixs/xcodevideo 2>/dev/null
[ -e /dev/vixs/xcodeaud ]   || mknod /dev/vixs/xcodeaud   c "$MAJOR" 12; chmod 666 /dev/vixs/xcodeaud 2>/dev/null
ls -l /dev/vixs/
echo "REPAIR DONE — next: sh ref_health_check.sh, then the transcode baseline (E2)."
