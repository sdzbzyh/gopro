#!/bin/sh
# ref_health_check.sh — READ-ONLY ViXS XCode6 driver health check.
#
# Evidence-oriented: prints the lines you must eyeball, then a heuristic
# verdict. Healthy-boot evidence (com13_running.log, HANDOFF §1):
#   "Firmware Version 2.0.0.58" (or 2.0.0.32 for the testapp suite)
#   "[xc_device_probe] Leave" + "Loaded xcode6" (no "Failed to load")
# Half-dead evidence (com13_recovery.log): PROC0 done -> order:8
# page-allocation failure -> Oops:817 -> open gives EPERM.
#
# Run FIRST after every power-on, on BOTH stock and our Alpine systems:
#   sh ref_health_check.sh
# Exit code: 0=looks healthy, 1=looks broken, 2=cannot tell (no dmesg
# access). This script never modifies anything.

echo "===== ref_health_check $(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) ====="
echo "--- identity ---"
uname -a 2>/dev/null
cat /etc/os-release 2>/dev/null | head -3
cat /etc/gopro-release 2>/dev/null
hostname 2>/dev/null
echo "--- memory ---"
free 2>/dev/null || head -5 /proc/meminfo
echo "--- dmesg (xcode evidence, tail 25) ---"
DM=$(dmesg 2>/dev/null | grep -E "Firmware Version|xc_device_probe|PROC0|Going to upload|Uploaded|Oops|page allocation failure|Loaded xcode6|Failed to load|Cannot open" | tail -25)
if [ -n "$DM" ]; then echo "$DM"; else echo "(no xcode lines in dmesg — driver never probed this boot?)"; fi
echo "--- module / device registration ---"
lsmod 2>/dev/null | grep -i xc || echo "xcdrv not in lsmod"
grep -i xc /proc/devices 2>/dev/null || echo "no xc* in /proc/devices"
echo "--- device nodes ---"
ls -l /dev/vixs/ 2>/dev/null || echo "/dev/vixs MISSING (mknod never ran or probe failed)"
echo "--- open test (non-blocking, no ioctl) ---"
for n in /dev/vixs/xcodedrv; do
  [ -e "$n" ] || continue
  if (exec 3<"$n") 2>/dev/null; then echo "open($n) OK"; exec 3<&- 3>&- 2>/dev/null; else echo "open($n) FAILED (EPERM = half-dead driver, see HANDOFF §2.5)"; fi
done
echo "--- driver/firmware files ---"
for f in /mnt/moregafw/xc6drv/xcdrv.ko /lib/modules/3.10.12/xc6drv/xcdrv.ko /morega/testapp/xc6drv/xcdrv.ko; do
  [ -f "$f" ] && md5sum "$f" 2>/dev/null
done
echo "  (.58 ko md5 81f5ceb1a12db283354dadbe645e6eb4 / .32 ko md5 972b1e7caafbcd99cfdf8d81ae4cc36f)"
ls -l /lib/firmware/xcode6_*.bin 2>/dev/null || echo "no /lib/firmware/xcode6_*.bin"
echo "--- stubes (stock only; idle = not holding the engine) ---"
ps 2>/dev/null | grep -E "stubes_main|overheat" | grep -v grep || echo "(no stubes_main — expected on our Alpine system)"
echo "===== verdict (heuristic — eyeball the evidence above) ====="
DMALL=$(dmesg 2>/dev/null)
case "$DMALL" in
  *"xc_device_probe] Leave"*)
    case "$DMALL" in
      *Oops*) echo "HEALTH: UNCERTAIN — probe Leave seen but an Oops also exists in dmesg (may be an older boot line? dmesg is per-boot). Check the tail timestamps above."; exit 2;;
      *) echo "HEALTH: OK — probe completed this boot. Safe to run transcode baseline E2."; exit 0;;
    esac;;
  *"page allocation failure"*)
    echo "HEALTH: BAD — order-8 failure this boot (half-dead driver). Run: CONFIRM_REPAIR=1 sh ref_driver_repair.sh"; exit 1;;
  *) echo "HEALTH: UNKNOWN — no probe-complete line. If xcdrv is loaded, run the repair script; if not loaded, insmod path is in the manual (E1)."; exit 2;;
esac
