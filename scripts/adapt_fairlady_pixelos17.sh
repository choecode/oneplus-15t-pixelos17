#!/usr/bin/env bash
set -euo pipefail

# Adapt official LineageOS 24.0 OnePlus 15T (fairlady) + sm8850-common trees
# for PixelOS 17 QPR2 (seventeen-qpr2 / cp4a).
#
# Usage:
#   ./adapt_fairlady_pixelos17.sh [--revert-flicker-commits]
#
# Must be run from the PixelOS source root (e.g. ~/pixelos) AFTER `repo sync`.

REVERT_FLICKER=false
for arg in "$@"; do
  case "$arg" in
    --revert-flicker-commits)
      REVERT_FLICKER=true
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      echo "Usage: $0 [--revert-flicker-commits]" >&2
      exit 1
      ;;
  esac
done

ROOT_DIR="${ANDROID_BUILD_TOP:-$PWD}"
DEV_DIR="$ROOT_DIR/device/oneplus/fairlady"
COMMON_DIR="$ROOT_DIR/device/oneplus/sm8850-common"

if [ ! -d "$DEV_DIR" ] || [ ! -d "$COMMON_DIR" ]; then
  echo "ERROR: Expected $DEV_DIR and $COMMON_DIR to exist. Run this inside ~/pixelos after repo sync." >&2
  exit 1
fi

# Portable in-place sed (works on both GNU/Linux and BSD/macOS)
sed_inplace() {
  if sed --version >/dev/null 2>&1; then
    sed -i "$@"
  else
    sed -i '' "$@"
  fi
}

revert_commit_safely() {
  local repo_dir="$1"
  local commit="$2"
  local label="$3"
  if ! git -C "$repo_dir" merge-base --is-ancestor "$commit" HEAD 2>/dev/null; then
    echo "  $label already absent or not an ancestor."
    return 0
  fi
  # Idempotent check: if the forward patch applies cleanly, the commit is already reverted in working tree
  if git -C "$repo_dir" diff-tree -p "$commit" | git -C "$repo_dir" apply --check 2>/dev/null; then
    echo "  $label already reverted in working tree."
    return 0
  fi
  if [ -z "$(git -C "$repo_dir" status --porcelain --untracked-files=no)" ]; then
    git -C "$repo_dir" revert --no-commit "$commit"
  else
    git -C "$repo_dir" diff-tree -p "$commit" | git -C "$repo_dir" apply --reverse
  fi
  echo "  Reverted $label"
}

echo "=== [0/5] Optional: High-refresh flicker test (revert 2026-11-15 panel color mode commits on clean trees) ==="
if [ "$REVERT_FLICKER" = true ]; then
  echo "Reverting LineageOS Issue #1310 suspect commits BEFORE sed adaptations..."
  revert_commit_safely "$DEV_DIR" "844937fe11ad4df5f5261b1ee9053093cb63c87d" "fairlady 844937fe (Set the panel color effect for each color mode)"
  revert_commit_safely "$COMMON_DIR" "460a14098c432d41f77633292cd25415fda77a23" "sm8850-common 460a1409 (Use the wide color gamut calibration of color modes)"
else
  echo "Skipped (pass --revert-flicker-commits to revert 844937fe & 460a1409 for Issue #1310 testing)."
fi

echo "=== [1/5] Generating custom_fairlady.mk & updating AndroidProducts.mk ==="
cat <<'EOF' > "$DEV_DIR/custom_fairlady.mk"
#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

# Inherit from those products. Most specific first.
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit_only.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base_telephony.mk)

# Inherit from fairlady device
$(call inherit-product, device/oneplus/fairlady/device.mk)

# Inherit some common PixelOS stuff.
$(call inherit-product, vendor/custom/config/common_full_phone.mk)

PRODUCT_NAME := custom_fairlady
PRODUCT_DEVICE := fairlady
PRODUCT_MANUFACTURER := OnePlus
PRODUCT_BRAND := OnePlus
PRODUCT_MODEL := PLZ110

PRODUCT_GMS_CLIENTID_BASE := android-oneplus

PRODUCT_BUILD_PROP_OVERRIDES += \
    BuildDesc="qssi-user 17 CP2A.260605.016 1793717964218 release-keys" \
    BuildFingerprint=OnePlus/PLZ110/OP64DDL1:17/CP2A.260605.016/B.538ec70-2cc19a9-2cc2343:user/release-keys \
    DeviceName=OP64DDL1 \
    DeviceProduct=PLZ110 \
    SystemDevice=OP64DDL1 \
    SystemName=PLZ110
EOF

cat <<'EOF' > "$DEV_DIR/AndroidProducts.mk"
#
# SPDX-FileCopyrightText: The LineageOS Project
# SPDX-License-Identifier: Apache-2.0
#

PRODUCT_MAKEFILES := \
    $(LOCAL_DIR)/custom_fairlady.mk
EOF

echo "=== [2/5] Applying QPR2 NXP Weaver2 HAL migration (fairlady + sm8850-common) ==="
# 2a. fairlady/device.mk: weaver-service.nxp -> weaver2-service.nxp (matches PixelOS infiniti a046bfe)
sed_inplace 's/android\.hardware\.weaver-service\.nxp/android.hardware.weaver2-service.nxp/g' "$DEV_DIR/device.mk"

# 2b. sm8850-common/config.fs: update binary path (matches PixelOS sm8650-common e87d96b10ede)
sed_inplace 's|\[vendor/bin/hw/android\.hardware\.weaver-service\.nxp\]|[vendor/bin/hw/android.hardware.weaver2-service.nxp]|g' "$COMMON_DIR/config.fs"

# 2c. sm8850-common/sepolicy/vendor/file_contexts + BoardConfigCommon.mk
mkdir -p "$COMMON_DIR/sepolicy/vendor"
WEAVER2_FC='/vendor/bin/hw/android\.hardware\.weaver2-service\.nxp    u:object_r:vendor_hal_weaver_default_exec:s0'
if [ ! -f "$COMMON_DIR/sepolicy/vendor/file_contexts" ] || ! grep -q 'weaver2-service' "$COMMON_DIR/sepolicy/vendor/file_contexts"; then
  echo "$WEAVER2_FC" >> "$COMMON_DIR/sepolicy/vendor/file_contexts"
fi

if ! grep -q 'BOARD_VENDOR_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/vendor' "$COMMON_DIR/BoardConfigCommon.mk"; then
  python3 - "$COMMON_DIR/BoardConfigCommon.mk" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
anchor = "include hardware/oplus/sepolicy/qti/SEPolicy.mk"
line = "BOARD_VENDOR_SEPOLICY_DIRS += $(COMMON_PATH)/sepolicy/vendor"
if anchor in s:
    s = s.replace(anchor, f"{anchor}\n{line}", 1)
else:
    s = s.rstrip() + f"\n{line}\n"
open(p, "w", encoding="utf-8").write(s)
PY
fi

echo "=== [3/5] Adapting overlay-lineage -> overlay-custom (removing LineageSDK-only XMLs) ==="
# In fairlady: keep Aperture zoom ratio overlay, drop lineage-sdk overlay
if [ -d "$DEV_DIR/overlay-lineage" ]; then
  rm -rf "$DEV_DIR/overlay-custom"
  cp -r "$DEV_DIR/overlay-lineage" "$DEV_DIR/overlay-custom"
  rm -rf "$DEV_DIR/overlay-custom/lineage-sdk"
  sed_inplace 's|$(LOCAL_PATH)/overlay-lineage|$(LOCAL_PATH)/overlay-custom|g' "$DEV_DIR/device.mk"
fi

# In sm8850-common: keep Settings & SystemUI overlays, drop lineage-sdk overlay
if [ -d "$COMMON_DIR/overlay-lineage" ]; then
  rm -rf "$COMMON_DIR/overlay-custom"
  cp -r "$COMMON_DIR/overlay-lineage" "$COMMON_DIR/overlay-custom"
  rm -rf "$COMMON_DIR/overlay-custom/lineage-sdk"
  sed_inplace 's|$(LOCAL_PATH)/overlay-lineage|$(LOCAL_PATH)/overlay-custom|g' "$COMMON_DIR/common.mk"
fi

echo "=== [3.5/5] Fixing QPR2 libwfdservice audio.common.types V5->V6 & libaudiofoundation_system ==="
VENDOR_COMMON_DIR="$ROOT_DIR/vendor/oneplus/sm8850-common"
WFD_SO="$VENDOR_COMMON_DIR/proprietary/system_ext/lib64/libwfdservice.so"
PATCHELF="$ROOT_DIR/prebuilts/extract-tools/linux-x86/bin/patchelf-0_18"
if [ -f "$VENDOR_COMMON_DIR/Android.bp" ]; then
  sed_inplace 's|"libaudiofoundation",|"libaudiofoundation_system",|g' "$VENDOR_COMMON_DIR/Android.bp"
  sed_inplace 's|"android.media.audio.common.types-V5-cpp",|"android.media.audio.common.types-V6-cpp",|g' "$VENDOR_COMMON_DIR/Android.bp"
fi
if [ -f "$WFD_SO" ] && [ -x "$PATCHELF" ]; then
  if readelf -d "$WFD_SO" | grep -q 'android\.media\.audio\.common\.types-V5-cpp\.so'; then
    "$PATCHELF" --replace-needed android.media.audio.common.types-V5-cpp.so android.media.audio.common.types-V6-cpp.so "$WFD_SO"
  fi
fi

echo "=== [3.6/5] Fixing OplusDoze PickupSensor wakeUpWithProximityCheck -> wakeUp (PixelOS PowerManager API) ==="
PICKUP_KT="$ROOT_DIR/hardware/oplus/packages/Doze/src/org/lineageos/settings/doze/PickupSensor.kt"
if [ -f "$PICKUP_KT" ]; then
  sed_inplace 's/powerManager\.wakeUpWithProximityCheck(/powerManager.wakeUp(/g' "$PICKUP_KT"
fi

echo "=== [3.7/5] Fixing QPR2 protobuf SONAME in horae (6.33.5 -> 6.33.5-absl20260526) ==="
HORAE_BIN="$VENDOR_COMMON_DIR/proprietary/system_ext/bin/horae"
if [ -f "$HORAE_BIN" ] && [ -x "$PATCHELF" ]; then
  if readelf -d "$HORAE_BIN" | grep -q 'libprotobuf-cpp-lite-6\.33\.5\.so'; then
    "$PATCHELF" --replace-needed libprotobuf-cpp-lite-6.33.5.so libprotobuf-cpp-lite-6.33.5-absl20260526.so "$HORAE_BIN"
  fi
fi

echo "=== [3.8/5] Fixing PixelOS 17 QPR2 WifiDisplayController lazy-P2P deadlock (Miracast/WFD) ==="
WFD_CTRL="$ROOT_DIR/frameworks/base/services/core/java/com/android/server/display/WifiDisplayController.java"
if [ -f "$WFD_CTRL" ]; then
  python3 - "$WFD_CTRL" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()

old_1 = """        // Channel is created lazily - only when a scan is requested (user opens Cast screen).
        // Return early if scan is not requested or channel already exists.
        if (!mScanRequested || mWifiP2pChannel != null) {
            return;
        }

        // Lazily retrieve the P2P manager service if not already available
        if (mWifiP2pManager == null) {
            mWifiP2pManager = (WifiP2pManager)mContext.getSystemService(Context.WIFI_P2P_SERVICE);
            if (mWifiP2pManager == null) {
                Slog.e(TAG, "Failed to retrieve WifiP2pManager service.");
                return;
            }
        }"""

new_1 = """        // Lazily retrieve the P2P manager service before early-return so updateWfdEnableState()
        // can set mWfdInfoSetOnChannelReady=true without initializing the P2P channel at boot.
        if (mWifiP2pManager == null) {
            mWifiP2pManager = (WifiP2pManager)mContext.getSystemService(Context.WIFI_P2P_SERVICE);
            if (mWifiP2pManager == null) {
                Slog.e(TAG, "Failed to retrieve WifiP2pManager service.");
                return;
            }
        }

        // Channel is created lazily - only when a scan is requested (user opens Cast screen).
        // Return early if scan is not requested or channel already exists.
        if (!mScanRequested || mWifiP2pChannel != null) {
            return;
        }"""

old_2 = """                if (mWifiP2pChannel != null
                        && (mNetworkInfo == null || !mNetworkInfo.isConnectedOrConnecting())) {
                    destroyWifiP2pChannel();
                }"""

new_2 = """                if (mWifiP2pChannel != null
                        && (mNetworkInfo == null || !mNetworkInfo.isConnectedOrConnecting())) {
                    destroyWifiP2pChannel();
                    if (mWfdEnabled) {
                        mWfdEnabled = false;
                        mWfdInfoSetOnChannelReady = true;
                    }
                }"""

changed = False
if old_1 in s:
    s = s.replace(old_1, new_1, 1)
    changed = True
elif new_1 not in s:
    raise SystemExit("ERROR: WifiDisplayController patch 1 anchor not found")

if old_2 in s:
    s = s.replace(old_2, new_2, 1)
    changed = True
elif new_2 not in s:
    raise SystemExit("ERROR: WifiDisplayController patch 2 anchor not found")

if changed:
    open(p, "w", encoding="utf-8").write(s)
    print("Patched WifiDisplayController.java successfully.")
else:
    print("WifiDisplayController.java already patched.")
PY
fi

SYS_EXT_PROP="$COMMON_DIR/properties/system_ext.prop"
if [ -f "$SYS_EXT_PROP" ] && ! grep -q '^persist\.debug\.wfd\.enable=' "$SYS_EXT_PROP"; then
  printf '\n# WFD / Miracast\npersist.debug.wfd.enable=1\n' >> "$SYS_EXT_PROP"
fi

echo "=== [5/5] Summary of modified files ==="
git -C "$DEV_DIR" status -s
echo "---"
git -C "$COMMON_DIR" status -s
echo "ADAPTATION_DONE"
