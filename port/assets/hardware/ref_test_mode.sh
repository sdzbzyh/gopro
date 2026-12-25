#!/bin/sh
# ref_test_mode.sh — prepare the stock TEST MODE trigger (experiment E3).
#
# Mechanism (morega_init.sh check_test_mode, read on disk):
#   boot -> find /media/[ms][md][b-z]* -name GoProTRANSCODERTESTTRIGGER.txt
#   (case-insensitive glob, first hit) -> write <media>/<chip_id>_<time>.log
#   -> tar xf testapp.tar -C /morega -> testapp_init.sh (stops S95morega,
#      kills udhcpc/sshd/get_overheat, starts telnetd, eth0=192.168.0.100)
#   -> sleep 30 -> reboot.
#   Loop guard: on later boots the <chip_id>_*.log already exists in the
#   same media dir, so TEST MODE does not re-enter. Removing the trigger
#   file afterwards is still recommended.
#   Unlock key: /home/tools/getStKeys.sh verifies GoPro-ST-Unlock-Keys.txt
#   on the key media (signed per-chip; content is NOT something we can
#   fabricate). Without a valid key the signatures check fails; the
#   untar/testapp_init path is what we actually want, so VERIFY on the
#   device which branch morega_init took (/system/1210sheppard_debug.log +
#   the <chip_id>_*.log contents) before assuming.
#
# SAFETY: dry-run by default (prints the plan, writes nothing).
# Execute only with CONFIRM_TESTMODE=1 AND the user physically present:
# testapp_init changes network services and reboots the box.
# This script never reboots by itself.
#
# Usage:
#   sh ref_test_mode.sh                      # dry run, plan only
#   MEDIA_DIR=/media/sdb1 CONFIRM_TESTMODE=1 sh ref_test_mode.sh
# Env: MEDIA_DIR (default: first writable /media/sd*|usb* mount found)

echo "===== E3 TEST MODE preparation ====="
ls -l /media/ 2>/dev/null
mount 2>/dev/null | grep -E "/media" || echo "(no /media mounts visible — mount the USB/SD stick first)"

TARGET_DIR=$MEDIA_DIR
if [ -z "$TARGET_DIR" ]; then
  for d in /media/sd* /media/usb* /media/mmc* /media; do
    if [ -d "$d" ] && [ -w "$d" ]; then TARGET_DIR=$d; break; fi
  done
fi
TRIGGER=${TARGET_DIR:-/media}/GoProTRANSCODERTESTTRIGGER.txt
KEYFILE=${TARGET_DIR:-/media}/GoPro-ST-Unlock-Keys.txt

echo "target media dir : ${TARGET_DIR:-<none found — mount media first>}"
echo "trigger file     : $TRIGGER"
echo "unlock key file  : $KEYFILE $([ -f "$KEYFILE" ] && echo '(present)' || echo '(ABSENT — signature check will fail; see header)')"

if [ "$CONFIRM_TESTMODE" != "1" ]; then
  echo ""
  echo "DRY RUN — nothing written. To execute:"
  echo "  CONFIRM_TESTMODE=1 sh $0"
  echo "Then REBOOT manually (the script will not):  reboot"
  echo "After reboot, TEST MODE runs testapp_init and reboots again (~30s)."
  echo "Verify in /system/1210sheppard_debug.log and <media>/<chipid>_*.log."
  exit 0
fi

[ -n "$TARGET_DIR" ] && [ -d "$TARGET_DIR" ] || { echo "ERROR: MEDIA_DIR $TARGET_DIR not a writable directory. Mount media first."; exit 1; }
echo "writing trigger: $TRIGGER"
printf 'ViXS XCode6 transcoder factory test trigger (E3)\n' > "$TRIGGER" || exit 1
ls -l "$TRIGGER"
echo ""
echo "NEXT (manual, deliberate):  reboot"
echo "After the box comes back in TEST MODE (telnetd up, eth0 192.168.0.100):"
echo "  - transcode baseline:  sh /morega/testapp/transcoder.sh   (or ref_transcode_baseline.sh)"
echo "  - cleanup trigger:     rm $TRIGGER"
echo "  - exit TEST MODE:      reboot WITHOUT the trigger file present"
