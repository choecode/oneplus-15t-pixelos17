#!/usr/bin/env bash
set -euo pipefail

# Flash all 41 Android 17 (PLZ110_17.0.1.200(CN01)) firmware partitions to BOTH A/B slots (--slot=all)
# per official LineageOS Wiki for OnePlus 15T (fairlady):
#   https://wiki.lineageos.org/devices/fairlady/fw_update/
#
# PREREQUISITES:
#   1. Bootloader MUST already be unlocked on OnePlus 15T (fairlady / PLZ110).
#   2. Device MUST be in **fastbootd** (Recovery -> Advanced -> Enter fastboot),
#      NOT plain bootloader fastboot mode!
#
# Usage:
#   ./scripts/flash_fw_17_slot_all.sh [firmware_dir]
#   (defaults to ./out_fairlady/firmware_17.0.1.200)

FW_DIR="${1:-./out_fairlady/firmware_17.0.1.200}"

PARTITIONS=(
  abl
  aop
  aop_config
  bluetooth
  cpucp
  cpucp_dtb
  dcp
  devcfg
  dsp
  engineering_cdt
  featenabler
  hyp
  hyp_ac_config
  imagefv
  keymaster
  modem
  multiimgoem
  multiimgqti
  oplus_sec
  pdp
  pdp_cdb
  qupfw
  secretkeeper
  shrm
  soccp
  soccp_dcd
  soccp_debug
  splash
  spuservice
  tme_config
  tme_fw
  tme_seq_patch
  tz
  tz_ac_config
  tz_qti_config
  uefi
  uefisecapp
  xbl
  xbl_ac_config
  xbl_config
  xbl_ramdump
)

if ! command -v fastboot >/dev/null 2>&1; then
  echo "ERROR: fastboot not found. Install via: brew install --cask android-platform-tools" >&2
  exit 1
fi

if [ ! -d "$FW_DIR" ]; then
  echo "ERROR: Firmware directory not found: $FW_DIR" >&2
  exit 1
fi

echo "=== [1/3] Checking all ${#PARTITIONS[@]} firmware images exist ==="
for p in "${PARTITIONS[@]}"; do
  if [ ! -s "$FW_DIR/${p}.img" ]; then
    echo "ERROR: Missing or empty image: $FW_DIR/${p}.img" >&2
    exit 1
  fi
done
echo "All ${#PARTITIONS[@]} firmware images verified in $FW_DIR."

echo "=== [2/3] Verifying device is in fastbootd (userspace fastboot) ==="
IS_USERSPACE="$(fastboot getvar is-userspace 2>&1 | awk -F': ' '/is-userspace:/ {print $2}' | tr -d '\r\n')"
if [ "$IS_USERSPACE" != "yes" ]; then
  echo "ERROR: Device is NOT in fastbootd (is-userspace='${IS_USERSPACE:-unknown}')." >&2
  echo "Boot into Recovery -> Advanced -> Enter fastboot, then re-run this script." >&2
  exit 1
fi

echo "Device confirmed in fastbootd. Flashing ${#PARTITIONS[@]} partitions to --slot=all..."
read -r -p "Type FLASH_FAIR_17 to proceed: " confirm
if [ "$confirm" != "FLASH_FAIR_17" ]; then
  echo "Aborted."
  exit 1
fi

echo "=== [3/3] Flashing Android 17 firmware to --slot=all ==="
SKIPPED_PARTITIONS=()
for p in "${PARTITIONS[@]}"; do
  echo ">>> fastboot flash --slot=all $p $FW_DIR/${p}.img"
  if [ "$p" = "modem" ]; then
    if ! output="$(fastboot flash --slot=all "$p" "$FW_DIR/${p}.img" 2>&1)"; then
      echo "$output"
      if printf '%s\n' "$output" | grep -qi "Operation not permitted"; then
        echo "WARNING: 'modem' is write-protected in stock fastbootd (Operation not permitted) — skipping and continuing remaining partitions."
        SKIPPED_PARTITIONS+=("$p")
        continue
      fi
      echo "ERROR: fastboot flash failed on $p (unexpected error)." >&2
      exit 1
    else
      [ -n "$output" ] && echo "$output"
    fi
  else
    fastboot flash --slot=all "$p" "$FW_DIR/${p}.img"
  fi
done

if [ "${#SKIPPED_PARTITIONS[@]}" -eq 0 ]; then
  echo "ALL ${#PARTITIONS[@]} ANDROID 17 FIRMWARE PARTITIONS FLASHED SUCCESSFULLY!"
else
  FLASHED_COUNT=$(( ${#PARTITIONS[@]} - ${#SKIPPED_PARTITIONS[@]} ))
  echo "${FLASHED_COUNT}/${#PARTITIONS[@]} ANDROID 17 FIRMWARE PARTITIONS FLASHED SUCCESSFULLY (skipped: ${SKIPPED_PARTITIONS[*]})."
  echo "NOTE: Update 'modem' afterwards via PixelOS Recovery -> Apply update -> adb sideload."
fi
