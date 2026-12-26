#!/bin/sh
# build_device_tools.sh — PC-side builder for the on-device tool bundle.
#
# Builds (cross, arm-linux-gnueabihf):
#   sps_scan        SPS/PPS parser for GOPR*.mp4/.avc on the box
#   xc6_probe       /dev/vixs/xcodedrv health + gated raw-ioctl probe
#   xc_pod_replay   openclose health + gated stubes-POD replay
# and packs them with the ref_*.sh device scripts into
#   port/tools/out/device-tools.tar.gz   (contents: bin/ + scripts/ + MANIFEST.txt)
#
# Copy that tarball to the device (USB stick / scp / serial) and unpack:
#   tar xzf device-tools.tar.gz -C /root/device-tools
#
# Fallbacks when no cross compiler exists on this PC:
#   * syntax-checks every .c with $CC-or-gcc -fsyntax-only (loud failure = real bug)
#   * builds x86_64 host copies under out/host/ so the code paths can be
#     smoke-tested on the PC (sps_scan on GoPro/contents/GOPR0088_out.avc)
# The device bundle is NOT produced without a cross compiler — the script
# says so explicitly instead of silently shipping x86 binaries.
#
# Usage:  sh port/tools/build_device_tools.sh
# Env:    CC=path/to/gcc (default arm-linux-gnueabihf-gcc, then gcc)

set -eu
cd "$(dirname "$0")/../.."
OUT=port/tools/out
mkdir -p "$OUT/bin" "$OUT/scripts" "$OUT/host"

CCX=${CC:-}
if [ -z "$CCX" ]; then
  if command -v arm-linux-gnueabihf-gcc >/dev/null 2>&1; then CCX=arm-linux-gnueabihf-gcc; fi
fi

echo "== syntax check (all three tools) =="
for c in sps_scan xc6_probe xc_pod_replay; do
  ${CCX:-gcc} -fsyntax-only -Wall -Wextra "port/tools/$c.c"
  echo "  $c.c OK"
done

if [ -n "$CCX" ]; then
  echo "== cross build with $CCX =="
  for c in sps_scan xc6_probe xc_pod_replay; do
    "$CCX" -O2 -Wall -Wextra -static -o "$OUT/bin/$c" "port/tools/$c.c"
    echo "  built $OUT/bin/$c"
  done
else
  echo "WARNING: no arm-linux-gnueabihf-gcc on this PC — device bundle will be SKIPPED."
  echo "Install: sudo apt install gcc-arm-linux-gnueabihf   (then re-run)"
fi

echo "== host builds (PC smoke tests only — NOT for the device) =="
for c in sps_scan xc6_probe xc_pod_replay; do
  gcc -O2 -Wall -Wextra -o "$OUT/host/$c" "port/tools/$c.c" && echo "  built $OUT/host/$c"
done
if [ -f GoPro/contents/GOPR0088_out.avc ]; then
  echo "== host smoke: sps_scan on the verified factory input =="
  "$OUT/host/sps_scan" GoPro/contents/GOPR0088_out.avc 2>&1 | sed -n '1,14p'
fi

cp port/assets/hardware/ref_health_check.sh \
   port/assets/hardware/ref_driver_repair.sh \
   port/assets/hardware/ref_transcode_baseline.sh \
   port/assets/hardware/ref_test_mode.sh \
   port/assets/hardware/ref_driver32_swap.sh \
   port/assets/hardware/ref_collect.sh \
   "$OUT/scripts/"
chmod +x "$OUT/scripts/"*.sh "$OUT/host/"* 2>/dev/null || true
[ -d "$OUT/bin" ] && chmod +x "$OUT/bin/"* 2>/dev/null || true

{
  echo "device-tools bundle built $(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || echo unknown)"
  echo "cross compiler: ${CCX:-<none — bin/ empty, install gcc-arm-linux-gnueabihf>}"
  echo "git HEAD: $(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
  echo "--- bin (ARM) ---"; ls -l "$OUT/bin" 2>/dev/null
  echo "--- scripts ---";   ls -l "$OUT/scripts"
  echo "--- md5 ---";       (cd "$OUT" && md5sum bin/* scripts/* 2>/dev/null || true)
} > "$OUT/MANIFEST.txt"

if [ -n "$CCX" ] && ls "$OUT/bin/"sps_scan >/dev/null 2>&1; then
  tar czf "$OUT/device-tools.tar.gz" -C "$OUT" bin scripts MANIFEST.txt
  echo "== bundle: $OUT/device-tools.tar.gz =="
  md5sum "$OUT/device-tools.tar.gz"
  echo "Deploy: copy to device, tar xzf, then /root/device-tools/scripts/ref_health_check.sh"
else
  echo "== no device bundle (no cross compiler). Host builds in $OUT/host/ =="
fi
