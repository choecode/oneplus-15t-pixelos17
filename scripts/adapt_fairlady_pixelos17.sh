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
    BuildDesc="qssi-user 17 CP2A.260605.016 1796216919023 release-keys" \
    BuildFingerprint=OnePlus/PLZ110/OP64DDL1:17/CP2A.260605.016/B.145b0e9_12ff6b0_13098b4:user/release-keys \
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

echo "=== [3.9/5] Applying BTI-safe LineageOS Gerrit #515645 (fairlady 50MP UHR camera.oemlayer.v2.so) ==="
OEMLAYER_SO="$ROOT_DIR/vendor/oneplus/fairlady/proprietary/odm/lib64/hw/camera.oemlayer.v2.so"
LLVM_OBJDUMP="$(ls -1 "$ROOT_DIR"/prebuilts/clang/host/linux-x86/clang-*/bin/llvm-objdump 2>/dev/null | sort -V | tail -n 1 || true)"
[ -z "$LLVM_OBJDUMP" ] && LLVM_OBJDUMP="$(command -v llvm-objdump || true)"
if [ -f "$OEMLAYER_SO" ] && [ -n "$LLVM_OBJDUMP" ] && [ -x "$LLVM_OBJDUMP" ]; then
  python3 - "$OEMLAYER_SO" "$LLVM_OBJDUMP" <<'PY'
import re, subprocess, sys

so_path, objdump = sys.argv[1], sys.argv[2]
sym = "_ZN8OemLayer19OStaticMetadataUtil27InitHiResSensorCapabilitiesEP11camera_info"

# SM8850 executes camera.oemlayer.v2.so with ARMv8.5-A BTI + PAC enabled.
# Upstream Gerrit #515645 replaced `paciasp` (+0) directly with `ret`, which triggers
# SIGILL (ILL_ILLOPC) on indirect branch entry because `ret` is not a BTI landing pad.
# BTI-safe patch: +0 = `bti c` (5f 24 03 d5), +4 = `ret` (c0 03 5f d6).
bti_word = "d503245f"
ret_word = "d65f03c0"
paciasp_word = "d503233f"
bti_ret_bytes = bytes.fromhex("5f 24 03 d5 c0 03 5f d6")

ph = subprocess.check_output([objdump, "-p", so_path], text=True)
segments = [
    (int(vaddr, 16), int(off, 16), int(filesz, 16))
    for off, vaddr, filesz in re.findall(
        r"LOAD off\s+(0x[0-9a-f]+) vaddr (0x[0-9a-f]+).*\n\s+filesz (0x[0-9a-f]+)",
        ph,
    )
]

dis = subprocess.check_output([objdump, f"--disassemble-symbols={sym}", so_path], text=True)
insns = []
for line in dis.splitlines():
    parts = line.split(maxsplit=2)
    if len(parts) >= 3 and re.fullmatch(r"[0-9a-fA-F]+:", parts[0]):
        insns.append((int(parts[0][:-1], 16), parts[1].lower()))

if len(insns) < 2:
    raise SystemExit("ERROR: Could not disassemble InitHiResSensorCapabilities")

va0, w0 = insns[0]
_, w1 = insns[1]
if w0 == bti_word and w1 == ret_word:
    print("camera.oemlayer.v2.so already patched (BTI-safe: bti c; ret).")
elif w0 in (paciasp_word, ret_word):
    file_off = next(
        va0 - vaddr + off
        for vaddr, off, filesz in segments
        if vaddr <= va0 < vaddr + filesz
    )
    with open(so_path, "rb+") as f:
        f.seek(file_off)
        f.write(bti_ret_bytes)
    print(f"Patched camera.oemlayer.v2.so at {hex(file_off)} (bti c; ret) for BTI-safe 50MP UHR.")
else:
    raise SystemExit(f"ERROR: Unexpected entry instructions {w0}, {w1} in InitHiResSensorCapabilities")
PY
fi

echo "=== [3.10/5] Restoring missing Qualcomm imsvtdaemon (ViLTE / CRBT deadlock fix) ==="
# Root cause: ColorOS 17 ims.apk calls ServiceManager.waitForService(
#   "vendor.qti.ImsVtService.IImsVtRequest/ImsVtService") on com.qti.phone's main thread
# whenever a VoLTE call's callType changes (e.g. CMCC CRBT / ViLTE capability negotiation).
# Without system_ext/bin/imsvtdaemon, waitForService() blocks forever and deadlocks
# com.android.phone -> Telecom hangup (VerifyCallStateChangeTransaction timeout).
# Note: All SELinux rules (vendor_imsvtdaemon, vendor_hal_imsvt_service, vendor_hal_imsrtphal_client)
# are already present in PixelOS/LineageOS device/qcom/sepolicy & sepolicy_vndr.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMSVT_SRC="${IMSVT_BLOBS_DIR:-}"
if [ -z "$IMSVT_SRC" ]; then
  for cand in "$SCRIPT_DIR/../vendor_blobs/imsvtdaemon" "$ROOT_DIR/vendor_blobs/imsvtdaemon"; do
    if [ -d "$cand/system_ext" ]; then
      IMSVT_SRC="$cand"
      break
    fi
  done
fi

if [ -f "$VENDOR_COMMON_DIR/proprietary/system_ext/bin/imsvtdaemon" ]; then
  echo "  imsvtdaemon already present in vendor/oneplus/sm8850-common (upstream merged)."
elif [ -n "$IMSVT_SRC" ] && [ -f "$IMSVT_SRC/system_ext/bin/imsvtdaemon" ]; then
  echo "  Injecting authentic OnePlus 15T PLZ110_17.0.2.301(CN01) imsvtdaemon blobs from $IMSVT_SRC..."
  python3 - "$IMSVT_SRC" "$VENDOR_COMMON_DIR" "$COMMON_DIR" <<'PY'
import hashlib, os, shutil, sys

src_root, vdir, cdir = sys.argv[1], sys.argv[2], sys.argv[3]
expected = {
    "system_ext/bin/imsvtdaemon": "1998bbabffc283fc0598a077fcf365b6f24f12dee89eff433b934d7c45dfd820",
    "system_ext/etc/init/imsvtdaemon.rc": "9fe5820341f02b26d35eed9cc7dc833d67ad483c4cbc3af628baf74095551ef0",
    "system_ext/etc/seccomp_policy/imsvtdaemon.policy": "e96b6c24a249505f23e7b5114c0c37a5e88c7d07d98afeb0c2a5ebe7fd860ed8",
    "system_ext/lib64/vendor.qti.ImsVtService-ndk.so": "56669fb09b232eb3c6627a6cd78e5927546303a02bb4ab154a5a384e5660c4e9",
}

for rel, sha in expected.items():
    sp = os.path.join(src_root, rel)
    if not os.path.isfile(sp):
        raise SystemExit(f"ERROR: Missing blob {sp}")
    got = hashlib.sha256(open(sp, "rb").read()).hexdigest()
    if got != sha:
        raise SystemExit(f"ERROR: SHA-256 mismatch for {rel}: got {got}, expected {sha}")
    dp = os.path.join(vdir, "proprietary", rel)
    os.makedirs(os.path.dirname(dp), exist_ok=True)
    shutil.copy2(sp, dp)
    os.chmod(dp, 0o755 if rel.endswith("/imsvtdaemon") else 0o644)

# 1. Update device/oneplus/sm8850-common/proprietary-files-phone.txt
pfp = os.path.join(cdir, "proprietary-files-phone.txt")
if os.path.isfile(pfp):
    s = open(pfp, "r", encoding="utf-8").read()
    if "system_ext/bin/imsvtdaemon" not in s:
        s = s.replace(
            "system_ext/app/ImsDataChannelService/ImsDataChannelService.apk\n",
            "system_ext/app/ImsDataChannelService/ImsDataChannelService.apk\n"
            "system_ext/bin/imsvtdaemon\n"
            "system_ext/etc/init/imsvtdaemon.rc\n"
            "system_ext/etc/seccomp_policy/imsvtdaemon.policy\n",
            1,
        )
        s = s.replace(
            "system_ext/lib64/vendor.qti.ImsRtpService-V2-ndk.so\n",
            "system_ext/lib64/vendor.qti.ImsRtpService-V2-ndk.so\n"
            "system_ext/lib64/vendor.qti.ImsVtService-ndk.so\n",
            1,
        )
        open(pfp, "w", encoding="utf-8").write(s)

# 2. Update vendor/oneplus/sm8850-common/Android.bp
bp = os.path.join(vdir, "Android.bp")
bp_txt = open(bp, "r", encoding="utf-8").read()
stanzas = []
if 'name: "vendor.qti.ImsVtService-ndk"' not in bp_txt:
    stanzas.append("""
cc_prebuilt_library_shared {
    name: "vendor.qti.ImsVtService-ndk",
    owner: "oneplus",
    strip: {
        none: true,
    },
    target: {
        android_arm64: {
            srcs: [
                "proprietary/system_ext/lib64/vendor.qti.ImsVtService-ndk.so",
            ],
            shared_libs: [
                "libbinder_ndk",
                "libnativewindow",
                "libc++",
                "libc",
                "libm",
                "libdl",
            ],
        },
    },
    compile_multilib: "64",
    ignore_max_page_size: true,
    prefer: true,
    system_ext_specific: true,
}
""")
if 'name: "imsvtdaemon"' not in bp_txt:
    stanzas.append("""
cc_prebuilt_binary {
    name: "imsvtdaemon",
    owner: "oneplus",
    target: {
        android_arm64: {
            srcs: [
                "proprietary/system_ext/bin/imsvtdaemon",
            ],
            shared_libs: [
                "liblog",
                "libcutils",
                "libdiag_system",
                "libutils",
                "libbinder_ndk",
                "libbinder",
                "vendor.qti.ImsVtService-ndk",
                "libavservices_minijail",
                "libnativewindow",
                "libgui",
                "lib-imsvt",
                "lib-imsvideocodec",
                "libmediandk",
                "libdmabufheap",
                "lib-imsvtutils",
                "libandroid",
                "libc++",
                "libc",
                "libm",
                "libdl",
            ],
        },
    },
    compile_multilib: "64",
    ignore_max_page_size: true,
    strip: {
        none: true,
    },
    prefer: true,
    system_ext_specific: true,
}
""")
if stanzas:
    open(bp, "w", encoding="utf-8").write(bp_txt.rstrip() + "\n" + "".join(stanzas))

# 3. Update vendor/oneplus/sm8850-common/sm8850-common-vendor.mk
vmk = os.path.join(vdir, "sm8850-common-vendor.mk")
vmk_txt = open(vmk, "r", encoding="utf-8").read()
if "imsvtdaemon.rc" not in vmk_txt:
    anchor_cf = "PRODUCT_COPY_FILES += \\\n"
    if anchor_cf not in vmk_txt:
        raise SystemExit("ERROR: PRODUCT_COPY_FILES anchor not found in sm8850-common-vendor.mk")
    vmk_txt = vmk_txt.replace(
        anchor_cf,
        anchor_cf
        + "    vendor/oneplus/sm8850-common/proprietary/system_ext/etc/init/imsvtdaemon.rc:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/init/imsvtdaemon.rc \\\n"
        + "    vendor/oneplus/sm8850-common/proprietary/system_ext/etc/seccomp_policy/imsvtdaemon.policy:$(TARGET_COPY_OUT_SYSTEM_EXT)/etc/seccomp_policy/imsvtdaemon.policy \\\n",
        1,
    )
if "    imsvtdaemon \\" not in vmk_txt:
    anchor_pk = "    vendor.qti.ImsRtpService-V2-ndk \\\n"
    if anchor_pk not in vmk_txt:
        raise SystemExit("ERROR: PRODUCT_PACKAGES anchor not found in sm8850-common-vendor.mk")
    vmk_txt = vmk_txt.replace(
        anchor_pk,
        anchor_pk
        + "    vendor.qti.ImsVtService-ndk \\\n"
        + "    imsvtdaemon \\\n",
        1,
    )
open(vmk, "w", encoding="utf-8").write(vmk_txt)
print("  Injected imsvtdaemon + vendor.qti.ImsVtService-ndk + rc + seccomp policy successfully.")
PY
else
  echo "  WARNING: vendor_blobs/imsvtdaemon not found; skipping imsvtdaemon injection."
  echo "  Extract the 4 files from OnePlus 15T PLZ110_17.0.2.301(CN01) system_ext into vendor_blobs/imsvtdaemon/."
fi

echo "=== [3.11/5] Fixing Android 17 QPR2 ImageReader controlledByApp=false deadlock (WB_MEDIA_MIGRATION) ==="
# Root cause: With libgui flag WB_MEDIA_MIGRATION enabled in Android 17 QPR2, ImageReader_init()
# creates BufferItemConsumer with controlledByApp=true, then wraps gbProducer via
# sp<Surface>::make(gbProducer) without passing controlledByApp (which defaults to false).
# BufferQueueProducer::connectCommonLocked() therefore leaves mDequeueBufferCannotBlock=false
# and mQueueBufferCanDrop=false (and drops the +1 buffer slot), causing apps using
# ImageReader(maxImages=1) + EGL (e.g. WeChat 8.0.80+ VideoWriter / libwxVcodec2 H.265 export)
# to deadlock permanently in BufferQueueProducer::waitForBufferRelease().
IMAGEREADER_CPP="$ROOT_DIR/frameworks/base/core/jni/android_media_ImageReader.cpp"
if [ -f "$IMAGEREADER_CPP" ]; then
  python3 - "$IMAGEREADER_CPP" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
old = "    ctx->setSurface(sp<Surface>::make(gbProducer));"
new = "    ctx->setSurface(sp<Surface>::make(gbProducer, controlledByApp));"
if old in s:
    s = s.replace(old, new, 1)
    open(p, "w", encoding="utf-8").write(s)
    print("Patched android_media_ImageReader.cpp (pass controlledByApp to Surface).")
elif new in s:
    print("android_media_ImageReader.cpp already patched.")
else:
    raise SystemExit("ERROR: android_media_ImageReader.cpp anchor not found")
PY
fi

echo "=== [3.12/5] Adapting OplusParts for fairlady (Plus Key + Bypass Charging + Force OTG) ==="
# Live hardware verification on OnePlus 15T (fairlady / PLZ110):
#   - Plus Key: /dev/input/event0 (gpio-keys) scancode 0x02df (735) -> KEYCODE_ASSIST (SUPPORTED)
#   - Bypass Charging: /sys/class/oplus_chg/battery/mmi_charging_enable + lineagehealth IChargingControl (SUPPORTED)
#   - Force OTG: /sys/class/oplus_chg/usb/otg_switch (SUPPORTED)
#   - LTPO toggle: /sys/kernel/oplus_display/ltpo_enable missing (PRUNED)
#   - Performance Mode: requires Pixel IPowerExt + /vendor/etc/powerhint.json, absent on QTI Power HAL (PRUNED)
OPLUSPARTS_DIR="$ROOT_DIR/packages/apps/OplusParts"
if [ -d "$OPLUSPARTS_DIR" ]; then
  # 1. Prune unsupported LTPO and Pixel-IPowerExt PerformanceMode modules
  rm -rf "$OPLUSPARTS_DIR/src/org/lineageos/settings/ltpo" \
         "$OPLUSPARTS_DIR/src/org/lineageos/settings/power"

  python3 - "$OPLUSPARTS_DIR" "$DEV_DIR" <<'PY'
import os, re, sys

op_dir, dev_dir = sys.argv[1], sys.argv[2]

# 2. Android.bp: drop unused pixel-power-ext-V1-java dependency
bp_path = os.path.join(op_dir, "Android.bp")
bp = open(bp_path, "r", encoding="utf-8").read()
bp_new = re.sub(r'^\s*"//hardware/google/interfaces:pixel-power-ext-V1-java",\n', "", bp, flags=re.M)
if bp_new != bp:
    open(bp_path, "w", encoding="utf-8").write(bp_new)

# 3. AndroidManifest.xml: remove PerformanceMode and Ltpo services/providers
mf_path = os.path.join(op_dir, "AndroidManifest.xml")
mf = open(mf_path, "r", encoding="utf-8").read()
for pat in [
    r'\s*<service[^>]*android:name="\.power\.PerformanceModeTileService"[\s\S]*?</service>',
    r'\s*<provider[^>]*android:name="\.power\.PerformanceModeEntriesProvider"[\s\S]*?</provider>',
    r'\s*<service[^>]*android:name="\.ltpo\.LtpoTileService"[\s\S]*?</service>',
    r'\s*<provider[^>]*android:name="\.ltpo\.LtpoSwitchesProvider"[\s\S]*?</provider>',
]:
    mf = re.sub(pat, "", mf)
open(mf_path, "w", encoding="utf-8").write(mf)

# 4. BootCompletedReceiver.java: keep only BypassCharging, ForceOtg, SettingsEntries
bcr_path = os.path.join(op_dir, "src/org/lineageos/settings/BootCompletedReceiver.java")
open(bcr_path, "w", encoding="utf-8").write("""/*
 * Copyright (C) 2015 The CyanogenMod Project
 *               2017-2026 The LineageOS Project
 *
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

import org.lineageos.settings.battery.BypassChargingUtils;
import org.lineageos.settings.otg.ForceOtgUtils;
import org.lineageos.settings.utils.SettingsEntries;

public class BootCompletedReceiver extends BroadcastReceiver {

    private static final boolean DEBUG = false;
    private static final String TAG = "OplusParts";

    @Override
    public void onReceive(final Context context, Intent intent) {
        if (DEBUG)
            Log.d(TAG, "Received boot completed intent");
        BypassChargingUtils.restoreBypassCharging(context);
        ForceOtgUtils.restoreForceOtg(context);
        SettingsEntries.update(context);
    }
}
""")

# 5. SettingsEntries.kt: keep only PlusKey, BypassCharging, ForceOtg
se_path = os.path.join(op_dir, "src/org/lineageos/settings/utils/SettingsEntries.kt")
open(se_path, "w", encoding="utf-8").write("""/*
 * SPDX-FileCopyrightText: 2026 The LineageOS Project
 * SPDX-License-Identifier: Apache-2.0
 */

package org.lineageos.settings.utils

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.util.Log
import org.lineageos.settings.battery.BypassChargingSwitchesProvider
import org.lineageos.settings.battery.BypassChargingTileService
import org.lineageos.settings.battery.BypassChargingUtils
import org.lineageos.settings.otg.ForceOtgSwitchesProvider
import org.lineageos.settings.otg.ForceOtgTileService
import org.lineageos.settings.otg.ForceOtgUtils
import org.lineageos.settings.pluskey.PlusKeySettingsActivity

object SettingsEntries {
    private const val TAG = "SettingsEntries"
    private const val PLUS_KEY_HANDLER = "org.lineageos.settings.pluskey.KeyHandler"

    @JvmStatic
    fun update(context: Context) {
        setEnabled(
            context, PlusKeySettingsActivity::class.java,
            context.resources.getStringArray(
                com.android.internal.R.array.config_deviceKeyHandlerClasses
            ).contains(PLUS_KEY_HANDLER)
        )
        val bypassCharging = BypassChargingUtils.isSupported(context)
        setEnabled(context, BypassChargingSwitchesProvider::class.java, bypassCharging)
        setEnabled(context, BypassChargingTileService::class.java, bypassCharging)
        val forceOtg = ForceOtgUtils.isSupported()
        setEnabled(context, ForceOtgSwitchesProvider::class.java, forceOtg)
        setEnabled(context, ForceOtgTileService::class.java, forceOtg)
    }

    private fun setEnabled(context: Context, cls: Class<*>, enabled: Boolean) {
        val component = ComponentName(context, cls)
        val state = if (enabled) {
            PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        } else {
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        }
        val pm = context.packageManager
        if (pm.getComponentEnabledSetting(component) == state) return
        Log.i(TAG, "${cls.simpleName}: ${if (enabled) "shown" else "hidden"}")
        pm.setComponentEnabledSetting(component, state, PackageManager.DONT_KILL_APP)
    }
}
""")

# 6. init.oplusparts.rc: keep only otg_switch chown (mmi_charging_enable is already system:system)
rc_path = os.path.join(op_dir, "init/init.oplusparts.rc")
open(rc_path, "w", encoding="utf-8").write("""# The charger driver may create its usb nodes after on boot
on property:sys.boot_completed=1
    chown system system /sys/class/oplus_chg/usb/otg_switch
""")

# 7. sepolicy/vendor/system_app.te: keep only vendor_sysfs_usb_supply
te_path = os.path.join(op_dir, "sepolicy/vendor/system_app.te")
open(te_path, "w", encoding="utf-8").write("""rw_dir_file(system_app, vendor_sysfs_usb_supply)
""")

# 8. Add Simplified Chinese translations
zh_dir = os.path.join(op_dir, "res/values-zh-rCN")
os.makedirs(zh_dir, exist_ok=True)
open(os.path.join(zh_dir, "strings.xml"), "w", encoding="utf-8").write("""<?xml version="1.0" encoding="utf-8"?>
<resources>
    <string name="bypass_charging_title">旁路供电</string>
    <string name="bypass_charging_summary">插电时绕过电池直接为主板供电，减少发热与损耗。开启后将关闭系统充电上限控制。</string>
    <string name="bypass_charging_not_supported">此设备不支持旁路供电</string>
    <string name="bypass_charging_tile_title">旁路供电</string>
    <string name="force_otg_tile_title">强制 OTG</string>
    <string name="force_otg_summary">当自动检测失效时强制保持 OTG 供电开启</string>
    <string name="force_otg_not_supported">此设备不支持强制 OTG</string>

    <string name="plus_key_title">快捷键 (Plus 键)</string>
    <string name="plus_key_summary">自定义机身左侧物理按键的触发动作</string>
    <string name="plus_key_single_press_title">单击</string>
    <string name="plus_key_long_press_title">长按</string>

    <string name="button_general_category_title">反馈</string>
    <string name="button_vibration_feedback_title">震动反馈</string>
    <string name="button_vibration_feedback_summary">触发按键动作时提供触感震动</string>

    <string name="action_none">无动作</string>
    <string name="action_default">启动语音助手</string>
    <string name="action_cycle_ringer">切换响铃模式（响铃 / 震动 / 静音）</string>
    <string name="action_torch">开关手电筒</string>
    <string name="action_dnd">开关勿扰模式</string>
    <string name="action_camera">打开相机</string>
    <string name="action_screenshot">截屏</string>
    <string name="action_mute_media">切换媒体静音</string>
</resources>
""")

# 9. Wire BOARD_VENDOR_SEPOLICY_DIRS in fairlady/BoardConfig.mk
bc_path = os.path.join(dev_dir, "BoardConfig.mk")
bc = open(bc_path, "r", encoding="utf-8").read()
se_line = "BOARD_VENDOR_SEPOLICY_DIRS += packages/apps/OplusParts/sepolicy/vendor"
if se_line not in bc:
    open(bc_path, "w", encoding="utf-8").write(bc.rstrip() + "\n\n# OplusParts sepolicy\n" + se_line + "\n")

# 10. Wire PRODUCT_PACKAGES in fairlady/device.mk
dmk_path = os.path.join(dev_dir, "device.mk")
dmk = open(dmk_path, "r", encoding="utf-8").read()
if "OplusParts" not in dmk:
    open(dmk_path, "w", encoding="utf-8").write(
        dmk.rstrip()
        + "\n\n# OplusParts (Plus Key, Bypass Charging, Force OTG)\n"
        + "PRODUCT_PACKAGES += \\\n"
        + "    OplusParts \\\n"
        + "    init.oplusparts.rc\n"
    )

# 11. Register Plus Key DeviceKeyHandler in OPlusFrameworksResTarget static overlay
cfg_path = os.path.join(dev_dir, "overlay/OPlusFrameworksResTarget/res/values/config.xml")
cfg = open(cfg_path, "r", encoding="utf-8").read()
if "config_deviceKeyHandlerClasses" not in cfg:
    snippet = """
    <!-- OplusParts Plus Key DeviceKeyHandler (scancode 735 / gpio-keys) -->
    <string-array name="config_deviceKeyHandlerLibs" translatable="false">
        <item>/system_ext/priv-app/OplusParts/OplusParts.apk</item>
    </string-array>
    <string-array name="config_deviceKeyHandlerClasses" translatable="false">
        <item>org.lineageos.settings.pluskey.KeyHandler</item>
    </string-array>
</resources>"""
    if "</resources>" not in cfg:
        raise SystemExit("ERROR: </resources> not found in OPlusFrameworksResTarget config.xml")
    cfg = cfg.replace("</resources>", snippet, 1)
    open(cfg_path, "w", encoding="utf-8").write(cfg)

print("Adapted OplusParts (Plus Key + Bypass Charging + Force OTG + zh-rCN) for fairlady.")
PY
else
  echo "  WARNING: packages/apps/OplusParts not found; update .repo/local_manifests/fairlady.xml and re-sync to include OplusParts."
fi

echo "=== [3.13/5] Relaxing outdoor HBM thresholds in displayconfig.xml ==="
# Default displayconfig.xml triggers HBM only at >=10000 lux and caps it to 300s (5 min)
# per 30-min window, causing noticeable outdoor brightness drop in sunlight.
# Relax to 6000 lux / 1200s max / 15s min while preserving timeWindowSecs=1800 and thermal limits.
DISPLAYCFG="$DEV_DIR/configs/display/displayconfig.xml"
if [ -f "$DISPLAYCFG" ]; then
  python3 - "$DISPLAYCFG" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
repls = [
    ("<minimumLux>10000</minimumLux>", "<minimumLux>6000</minimumLux>"),
    ("<timeMaxSecs>300</timeMaxSecs>", "<timeMaxSecs>1200</timeMaxSecs>"),
    ("<timeMinSecs>60</timeMinSecs>", "<timeMinSecs>15</timeMinSecs>"),
]
changed = False
for old, new in repls:
    if old in s:
        s = s.replace(old, new, 1)
        changed = True
if changed:
    open(p, "w", encoding="utf-8").write(s)
    print("Patched displayconfig.xml HBM (minimumLux=6000, timeMaxSecs=1200, timeMinSecs=15).")
else:
    print("displayconfig.xml HBM already patched.")
PY
fi

echo "=== [3.14/5] Fixing Dual-SIM stale activeSubId status bar '!' / missing 5G icon ==="
# On DSDS QTI modems, TelephonyCallback.onActiveDataSubscriptionIdChanged() can report a
# stale non-default subId whose data is disabled/disconnected while defaultDataSubId is
# enabled and connected. Fall back to defaultDataSubId in both Legacy and Kairos repos.
SYSUI_MOBILE_DIR="$ROOT_DIR/frameworks/base/packages/SystemUI/src/com/android/systemui/statusbar/pipeline/mobile/data/repository/prod"
if [ -d "$SYSUI_MOBILE_DIR" ]; then
  python3 - "$SYSUI_MOBILE_DIR" <<'PY'
import os, sys

d = sys.argv[1]

# 1. Legacy MobileConnectionsRepositoryImpl.kt
p1 = os.path.join(d, "MobileConnectionsRepositoryImpl.kt")
s1 = open(p1, "r", encoding="utf-8").read()
if "rawActiveMobileDataSubscriptionId" not in s1:
    s1 = s1.replace(
        "import com.android.systemui.statusbar.pipeline.mobile.data.model.NetworkNameModel\n",
        "import com.android.systemui.statusbar.pipeline.mobile.data.model.NetworkNameModel\n"
        "import com.android.systemui.statusbar.pipeline.mobile.data.model.DataConnectionState\n",
        1,
    )
    s1 = s1.replace(
        "import kotlinx.coroutines.flow.distinctUntilChanged\n",
        "import kotlinx.coroutines.flow.distinctUntilChanged\n"
        "import kotlinx.coroutines.flow.flatMapLatest\n"
        "import kotlinx.coroutines.flow.flowOf\n",
        1,
    )
    old_default = """    override val defaultDataSubId: StateFlow<Int?> =
        broadcastDispatcher
            .broadcastFlow(
                IntentFilter(TelephonyManager.ACTION_DEFAULT_DATA_SUBSCRIPTION_CHANGED)
            ) { intent, _ ->
                val subId =
                    intent.getIntExtra(PhoneConstants.SUBSCRIPTION_KEY, INVALID_SUBSCRIPTION_ID)
                if (subId == INVALID_SUBSCRIPTION_ID) {
                    null
                } else {
                    subId
                }
            }
            .distinctUntilChanged()
            .logDiffsForTable(
                tableLogger,
                LOGGING_PREFIX,
                columnName = "defaultSubId",
                initialValue = null,
            )
            .onStart {
                val subId = subscriptionManagerProxy.getDefaultDataSubscriptionId()
                emit(if (subId == INVALID_SUBSCRIPTION_ID) null else subId)
            }
            .stateIn(scope, SharingStarted.WhileSubscribed(), null)"""
    assert old_default in s1, "defaultDataSubId block not found in MobileConnectionsRepositoryImpl.kt"
    s1 = s1.replace("\n\n" + old_default, "", 1)

    old_active_hdr = "    override val activeMobileDataSubscriptionId: StateFlow<Int?> =\n"
    assert old_active_hdr in s1, "activeMobileDataSubscriptionId header not found"
    s1 = s1.replace(
        old_active_hdr,
        old_default + "\n\n    private val rawActiveMobileDataSubscriptionId: StateFlow<Int?> =\n",
        1,
    )
    old_mid = """            .flowOn(bgDispatcher)
            .distinctUntilChanged()
            .logDiffsForTable("""
    new_mid = """            .flowOn(bgDispatcher)
            .distinctUntilChanged()
            .stateIn(scope, started = SharingStarted.WhileSubscribed(), null)

    override val activeMobileDataSubscriptionId: StateFlow<Int?> =
        combine(rawActiveMobileDataSubscriptionId, defaultDataSubId) { activeSubId, defaultSubId ->
                Pair(activeSubId, defaultSubId)
            }
            .flatMapLatest { (activeSubId, defaultSubId) ->
                if (
                    activeSubId != null &&
                        defaultSubId != null &&
                        activeSubId != defaultSubId
                ) {
                    val activeRepo = getOrCreateRepoForSubId(activeSubId)
                    val defaultRepo = getOrCreateRepoForSubId(defaultSubId)
                    combine(
                        activeRepo.dataEnabled,
                        activeRepo.dataConnectionState,
                        defaultRepo.dataEnabled,
                        defaultRepo.dataConnectionState,
                    ) { activeEnabled, activeState, defaultEnabled, defaultState ->
                        if (
                            !activeEnabled &&
                                activeState != DataConnectionState.Connected &&
                                defaultEnabled &&
                                defaultState == DataConnectionState.Connected
                        ) {
                            defaultSubId
                        } else {
                            activeSubId
                        }
                    }
                } else {
                    flowOf(activeSubId)
                }
            }
            .distinctUntilChanged()
            .logDiffsForTable("""
    assert old_mid in s1, "rawActive tail anchor not found in MobileConnectionsRepositoryImpl.kt"
    s1 = s1.replace(old_mid, new_mid, 1)
    open(p1, "w", encoding="utf-8").write(s1)
    print("Patched MobileConnectionsRepositoryImpl.kt (Dual-SIM activeSubId fallback).")
else:
    print("MobileConnectionsRepositoryImpl.kt already patched.")

# 2. Kairos MobileConnectionsRepositoryKairosImpl.kt
p2 = os.path.join(d, "MobileConnectionsRepositoryKairosImpl.kt")
s2 = open(p2, "r", encoding="utf-8").read()
if "rawActiveMobileDataSubscriptionId" not in s2:
    s2 = s2.replace(
        "import com.android.systemui.statusbar.pipeline.mobile.data.model.NetworkNameModel\n",
        "import com.android.systemui.statusbar.pipeline.mobile.data.model.NetworkNameModel\n"
        "import com.android.systemui.statusbar.pipeline.mobile.data.model.DataConnectionState\n",
        1,
    )
    old_kairos_active = """    override val activeMobileDataSubscriptionId: State<Int?> =
        telephonyManagerState
            .map { it.first }
            .also {
                builder.onActivated {
                    logDiffsForTable(
                        name =
                            nameTag(
                                "MobileConnectionsRepositoryKairosImpl.activeMobileDataSubscriptionId"
                            ),
                        it,
                        tableLogger,
                        LOGGING_PREFIX,
                        columnName = "activeSubId",
                    )
                }
            }

    override val activeMobileDataRepository: State<MobileConnectionRepositoryKairos?> =
        combine(activeMobileDataSubscriptionId, mobileConnectionsBySubId) { id, cache -> cache[id] }

"""
    assert old_kairos_active in s2, "Kairos activeMobileDataSubscriptionId block not found"
    s2 = s2.replace(old_kairos_active, "", 1)

    kairos_anchor = "    private val carrierConfigChangedEvent: Events<Unit> ="
    assert kairos_anchor in s2, "Kairos carrierConfigChangedEvent anchor not found"
    new_kairos_active = """    private val rawActiveMobileDataSubscriptionId: State<Int?> =
        telephonyManagerState.map { it.first }

    override val activeMobileDataSubscriptionId: State<Int?> =
        combine(rawActiveMobileDataSubscriptionId, defaultDataSubId, mobileConnectionsBySubId) {
                activeSubId,
                defaultSubId,
                cache ->
                Triple(activeSubId, defaultSubId, cache)
            }
            .flatMap { (activeSubId, defaultSubId, cache) ->
                val activeRepo = activeSubId?.let { cache[it] }
                val defaultRepo = defaultSubId?.let { cache[it] }
                if (
                    activeSubId != null &&
                        defaultSubId != null &&
                        activeSubId != defaultSubId &&
                        activeRepo != null &&
                        defaultRepo != null
                ) {
                    combine(
                        activeRepo.dataEnabled,
                        activeRepo.dataConnectionState,
                        defaultRepo.dataEnabled,
                        defaultRepo.dataConnectionState,
                    ) { activeEnabled, activeState, defaultEnabled, defaultState ->
                        if (
                            !activeEnabled &&
                                activeState != DataConnectionState.Connected &&
                                defaultEnabled &&
                                defaultState == DataConnectionState.Connected
                        ) {
                            defaultSubId
                        } else {
                            activeSubId
                        }
                    }
                } else {
                    stateOf(activeSubId)
                }
            }
            .also {
                builder.onActivated {
                    logDiffsForTable(
                        name =
                            nameTag(
                                "MobileConnectionsRepositoryKairosImpl.activeMobileDataSubscriptionId"
                            ),
                        it,
                        tableLogger,
                        LOGGING_PREFIX,
                        columnName = "activeSubId",
                    )
                }
            }

    override val activeMobileDataRepository: State<MobileConnectionRepositoryKairos?> =
        combine(activeMobileDataSubscriptionId, mobileConnectionsBySubId) { id, cache -> cache[id] }

"""
    s2 = s2.replace(kairos_anchor, new_kairos_active + kairos_anchor, 1)
    open(p2, "w", encoding="utf-8").write(s2)
    print("Patched MobileConnectionsRepositoryKairosImpl.kt (Dual-SIM activeSubId fallback).")
else:
    print("MobileConnectionsRepositoryKairosImpl.kt already patched.")
PY
fi

echo "=== [3.15/5] Wiring native OnePlus 15T Stock Camera (OplusCamera) when vendor/oplus/fairlady-camera exists ==="
if [ -f "$ROOT_DIR/vendor/oplus/fairlady-camera/fairlady-camera.mk" ]; then
  grep -q "vendor/oplus/fairlady-camera/fairlady-camera.mk" "$DEV_DIR/device.mk" || cat >> "$DEV_DIR/device.mk" <<'EOF'

# OnePlus 15T Stock Camera (PLZ110_17.0.2.301)
$(call inherit-product-if-exists, vendor/oplus/fairlady-camera/fairlady-camera.mk)
EOF
  grep -q "ro.vendor.camera.res.fmq.size" "$DEV_DIR/properties/vendor.prop" || cat >> "$DEV_DIR/properties/vendor.prop" <<'EOF'

# OnePlus Camera (OplusCamera)
ro.vendor.camera.res.fmq.size=8388608
persist.vendor.camera.privapp.list=com.oplus.camera
EOF
  grep -q "fairlady/sepolicy/vendor" "$DEV_DIR/BoardConfig.mk" || cat >> "$DEV_DIR/BoardConfig.mk" <<'EOF'

# OplusCamera sepolicy
BOARD_VENDOR_SEPOLICY_DIRS += device/oneplus/fairlady/sepolicy/vendor
SYSTEM_EXT_PUBLIC_SEPOLICY_DIRS += device/oneplus/fairlady/sepolicy/public
SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += device/oneplus/fairlady/sepolicy/private
EOF
  echo "  OplusCamera vendor wiring verified."
else
  echo "  vendor/oplus/fairlady-camera not present; skipping native OplusCamera wiring."
fi

echo "=== [3.16/5] Applying v6 OnePlus 15T hardware tuning (1210 nits HBM, Ultra HDR, 0809 vibrator, boostCeiling thermal, GPS XTRA, BT sepolicy) ==="
V6_PATCH_DIR="$(cd "$(dirname "$0")/.." && pwd)/patches/v6"

# 1. Kernel DTSI: unlock stock 15T 4333 DBV (1210.25 nits, panel calibrated to 4674 / 1798 nits)
for dtsi in \
  "$ROOT_DIR/kernel/oneplus/sm8850-devicetrees/qcom/display/oplus/panel/dsi-panel-AA616-P-7-A0020-dsc-cmd.dtsi" \
  "$ROOT_DIR/kernel/oneplus/sm8850-devicetrees/qcom/display/oplus/panel/dsi-panel-AC285-P-7-A0020-dsc-cmd.dtsi"; do
  if [ -f "$dtsi" ]; then
    sed -i \
      -e 's/qcom,mdss-dsi-bl-max-level = <4094>;/qcom,mdss-dsi-bl-max-level = <4333>;/' \
      -e 's/qcom,mdss-brightness-max-level = <4094>;/qcom,mdss-brightness-max-level = <4333>;/' \
      "$dtsi"
    echo "  Patched DTSI max DBV 4094->4333: $(basename "$dtsi")"
  fi
done

# 2. displayconfig.xml: 1210.25 nits curve + thermalThrottling + Ultra HDR sdrHdrRatioMap + HBM 6000/1200/15
if [ -f "$V6_PATCH_DIR/displayconfig_4333.xml" ] && [ -f "$DEV_DIR/configs/display/displayconfig.xml" ]; then
  cp "$V6_PATCH_DIR/displayconfig_4333.xml" "$DEV_DIR/configs/display/displayconfig.xml"
  echo "  Installed v6 displayconfig.xml (4333 DBV / 1210.25 nits + Ultra HDR + thermal throttling)."
fi

# 3. OPlusFrameworksResTarget: rescale floats for 4333 DBV and extend auto-brightness lux/nits up to 1210 nits
OPLUS_FW_CFG="$DEV_DIR/overlay/OPlusFrameworksResTarget/res/values/config.xml"
if [ -f "$OPLUS_FW_CFG" ]; then
  python3 - "$OPLUS_FW_CFG" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
repls = [
    ("<item type=\"dimen\" name=\"config_screenBrightnessSettingMinimumFloat\">0.001954079</item>",
     "<item type=\"dimen\" name=\"config_screenBrightnessSettingMinimumFloat\">0.001846296</item>"),
    ("<item type=\"dimen\" name=\"config_screenBrightnessSettingDefaultFloat\">0.398730</item>",
     "<item type=\"dimen\" name=\"config_screenBrightnessSettingDefaultFloat\">0.376737</item>"),
    ("<item type=\"dimen\" name=\"config_screenBrightnessDozeFloat\">0.13334</item>",
     "<item type=\"dimen\" name=\"config_screenBrightnessDozeFloat\">0.125984</item>"),
    ("<integer name=\"config_screenBrightnessDim\">16</integer>",
     "<integer name=\"config_screenBrightnessDim\">15</integer>"),
]
for old, new in repls:
    s = s.replace(old, new, 1)
if "<item>121000</item>" not in s:
    s = s.replace(
        "        <item>40000</item>\n    </integer-array>",
        "        <item>40000</item>\n        <item>65000</item>\n        <item>90000</item>\n        <item>115000</item>\n        <item>121000</item>\n    </integer-array>",
        1,
    )
if "<item>1210.0</item>" not in s:
    s = s.replace(
        "        <item>800.0</item>     <!--  40000 lux -->\n    </array>",
        "        <item>800.0</item>     <!--  40000 lux -->\n        <item>900.0</item>     <!--  65000 lux -->\n        <item>1000.0</item>    <!--  90000 lux -->\n        <item>1100.0</item>    <!-- 115000 lux -->\n        <item>1210.0</item>    <!-- 121000 lux -->\n    </array>",
        1,
    )
open(p, "w", encoding="utf-8").write(s)
print("  Updated OPlusFrameworksResTarget config.xml for 4333 DBV / 1210 nits.")
PY
fi

# 4. 15T stock 0809 linear vibrator waveform tables
if [ -f "$V6_PATCH_DIR/standard_effect.h" ] && [ -d "$DEV_DIR/vibrator/effect" ]; then
  cp "$V6_PATCH_DIR/standard_effect.h" "$DEV_DIR/vibrator/effect/standard_effect.h"
  cp "$V6_PATCH_DIR/primitive_effect.h" "$DEV_DIR/vibrator/effect/primitive_effect.h"
  echo "  Installed 15T stock 0809 vibrator standard_effect.h & primitive_effect.h."
fi

# 5. 15T stock boostCeiling thermal-engine.conf
THERMAL_CONF="$ROOT_DIR/vendor/oneplus/fairlady/proprietary/vendor/etc/thermal-engine.conf"
if [ -f "$V6_PATCH_DIR/thermal-engine.conf" ] && [ -f "$THERMAL_CONF" ]; then
  cp "$V6_PATCH_DIR/thermal-engine.conf" "$THERMAL_CONF"
  echo "  Installed 15T boostCeiling thermal-engine.conf."
fi

# 6. GPS XTRA via QCC + user-build Bluetooth ramdump sepolicy
SYSEXT_PROP="$COMMON_DIR/properties/system_ext.prop"
if [ -f "$SYSEXT_PROP" ] && ! grep -q "persist.vendor.sys.location.xtra.native_download" "$SYSEXT_PROP"; then
  printf '\n# GPS XTRA via QCC\npersist.vendor.sys.location.xtra.native_download=false\n' >> "$SYSEXT_PROP"
  echo "  Added persist.vendor.sys.location.xtra.native_download=false to system_ext.prop."
fi

BT_TE="$COMMON_DIR/sepolicy/vendor/hal_bluetooth_default.te"
if [ -f "$BT_TE" ] && ! grep -q "vendor_ramdump_vendor_data_file" "$BT_TE"; then
  printf '\nallow hal_bluetooth_default vendor_ramdump_vendor_data_file:dir rw_dir_perms;\nallow hal_bluetooth_default vendor_ramdump_vendor_data_file:file { create getattr w_file_perms };\n' >> "$BT_TE"
  echo "  Added hal_bluetooth_default ramdump sepolicy rules."
fi

echo "=== [3.17/5] Applying v7 Camera HAL stability + OplusCamera NPU/SELinux/thumbnail latency fixes ==="
# 1. Disable OplusHMonitor watchdog false-positive HAL SIGABRT
CAM_HW_CFG="$ROOT_DIR/vendor/oneplus/fairlady/proprietary/odm/etc/camera/CameraHWConfiguration.config"
if [ -f "$CAM_HW_CFG" ] && grep -qE "AllowOplusHealthMoniterAbort[[:space:]]*=[[:space:]]*TRUE;" "$CAM_HW_CFG"; then
  sed -i -E 's/(AllowOplusHealthMoniterAbort[[:space:]]*=[[:space:]]*)TRUE;/\1FALSE;/' "$CAM_HW_CFG"
  echo "  Disabled AllowOplusHealthMoniterAbort in CameraHWConfiguration.config."
fi

# 2. Label OplusCamera DSP skeleton libs (same_process_hal_file) and vendor camera data dirs (vendor_camera_data_file)
CAM_FC="$DEV_DIR/sepolicy/vendor/file_contexts"
if [ -f "$CAM_FC" ] && ! grep -q "/odm/lib/rfsa/adsp" "$CAM_FC"; then
  cat >> "$CAM_FC" <<'EOF'

# v7: OplusCamera DSP/NPU skeleton libraries loaded via FastRPC / sphal
/odm/lib/rfsa/adsp(/.*)?                                                u:object_r:same_process_hal_file:s0
/odm/lib64/aiframe/cdsp(/.*)?                                           u:object_r:same_process_hal_file:s0

# v7: OplusCamera vendor data directories (fixes 8s->2s thumbnail latency and cam_alog denials)
/data/vendor/camera_process(/.*)?                                       u:object_r:vendor_camera_data_file:s0
/data/vendor/camera_rus(/.*)?                                           u:object_r:vendor_camera_data_file:s0
/data/vendor/cam_alog(/.*)?                                             u:object_r:vendor_camera_data_file:s0
EOF
  echo "  Updated fairlady sepolicy/vendor/file_contexts for DSP libs & camera_process."
fi

# 3. Grant opluscamera_app FastRPC NPU/DSP chr_file & skeleton/shell read perms
CAM_TE="$DEV_DIR/sepolicy/vendor/opluscamera_app.te"
if [ -f "$CAM_TE" ] && ! grep -q "vendor_qdsp_device" "$CAM_TE"; then
  cat >> "$CAM_TE" <<'EOF'

# v7: OplusCamera FastRPC NPU/DSP access & skeleton/shell dir/lnk reads
allow opluscamera_app same_process_hal_file:dir r_dir_perms;
allow opluscamera_app same_process_hal_file:lnk_file r_file_perms;
allow opluscamera_app vendor_qdsp_device:chr_file r_file_perms;
allow opluscamera_app vendor_xdsp_device:chr_file r_file_perms;
dontaudit opluscamera_app adsprpcd_file:file r_file_perms;
EOF
  echo "  Updated fairlady sepolicy/vendor/opluscamera_app.te."
fi

# 4. Exempt opluscamera_app from QCOM sm8850 domain.te qdsp/xdsp neverallows
QCOM_DOM_TE="$ROOT_DIR/device/qcom/sepolicy_vndr/sm8850/generic/vendor/common/domain.te"
if [ -f "$QCOM_DOM_TE" ] && ! grep -q "opluscamera_app" "$QCOM_DOM_TE"; then
  python3 - "$QCOM_DOM_TE" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
old1 = "- hal_audio_default\nuserdebug_or_eng(` -vendor_usta_app')"
new1 = "- hal_audio_default\n- opluscamera_app\nuserdebug_or_eng(` -vendor_usta_app')"
assert old1 in s, "xdsp neverallow anchor not found in sm8850 domain.te"
s = s.replace(old1, new1, 1)

old2 = "neverallow { appdomain - shell userdebug_or_eng(`-vendor_sysmonapp_app_test') } vendor_qdsp_device:chr_file ~{ioctl read};"
new2 = "neverallow { appdomain - shell - opluscamera_app userdebug_or_eng(`-vendor_sysmonapp_app_test') } vendor_qdsp_device:chr_file ~{ioctl read};"
assert old2 in s, "qdsp appdomain neverallow anchor not found in sm8850 domain.te"
s = s.replace(old2, new2, 1)
open(p, "w", encoding="utf-8").write(s)
print("  Exempted opluscamera_app in sm8850 domain.te qdsp/xdsp neverallows.")
PY
fi

# 5. Suppress OplusCamera APS_ALOG debug busy-loop via MP retail build properties
FAIR_SYSEXT_PROP="$DEV_DIR/properties/system_ext.prop"
if [ -f "$FAIR_SYSEXT_PROP" ] && ! grep -q "ro.build.release_type" "$FAIR_SYSEXT_PROP"; then
  cat >> "$FAIR_SYSEXT_PROP" <<'EOF'

# v7: OplusCamera MP retail flags (suppress APS_ALOG debug busy-loop)
ro.build.release_type=true
ro.version.confidential=false
persist.sys.assert.panic=false
EOF
  echo "  Added OplusCamera MP retail flags to fairlady system_ext.prop."
fi

echo "=== [3.18/5] Applying v8 upstream LineageOS & crDroid polish (FusionLight, SSR, NRModeSwitcher, Vibrator AIDL v2 + ramps, 135px cutout status bar, HFR & readahead) ==="
# 1. LineageOS #522653 (hardware/oplus): FusionLight waitForService when ISensorFeature is declared
FUSION_H="$ROOT_DIR/hardware/oplus/sensors/fusionlight/FusionLightUtils.h"
if [ -f "$FUSION_H" ] && grep -q "AServiceManager_checkService" "$FUSION_H"; then
  python3 - "$FUSION_H" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
old = "    ndk::SpAIBinder binder(AServiceManager_checkService(instance.c_str()));"
new = """    if (!AServiceManager_isDeclared(instance.c_str())) {
        return nullptr;
    }
    ndk::SpAIBinder binder(AServiceManager_waitForService(instance.c_str()));"""
if old in s:
    s = s.replace(old, new, 1)
    open(p, "w", encoding="utf-8").write(s)
    print("  Patched FusionLightUtils.h (LineageOS #522653).")
PY
fi

# 2. LineageOS #524560 (hardware/oplus): Start nrmodeswitcher after sys.boot_completed=1
NR_RC="$ROOT_DIR/hardware/oplus/nrmodeswitcher/nrmodeswitcher.rc"
if [ -f "$NR_RC" ] && ! grep -q "sys.boot_completed=1" "$NR_RC"; then
  cat > "$NR_RC" <<'EOF'
service vendor.nrmodeswitcher /vendor/bin/nrmodeswitcher
    user radio
    group radio
    oneshot
    disabled

on property:sys.boot_completed=1
    start vendor.nrmodeswitcher
EOF
  echo "  Updated nrmodeswitcher.rc to start on sys.boot_completed=1 (LineageOS #524560)."
fi

# 3. LineageOS #524585 (sm8850-common): Enable Qualcomm subsystem restart (SSR)
COM_VPROP="$COMMON_DIR/properties/vendor.prop"
if [ -f "$COM_VPROP" ] && ! grep -q "^persist\.vendor\.ssr\.restart_level=" "$COM_VPROP"; then
  printf '\n# SSR (LineageOS #524585)\npersist.vendor.ssr.restart_level=ALL_ENABLE\n' >> "$COM_VPROP"
  echo "  Added persist.vendor.ssr.restart_level=ALL_ENABLE to sm8850-common vendor.prop."
fi

# 4. crDroid fairlady b2d72774: Align status bar height (168px -> 135px) with camera cutout
FW_DIMENS="$DEV_DIR/overlay/OPlusFrameworksResTarget/res/values/dimens.xml"
if [ -f "$FW_DIMENS" ]; then
  sed_inplace \
    -e 's|<dimen name="status_bar_height_default">168px</dimen>|<dimen name="status_bar_height_default">135px</dimen>|' \
    -e 's|<dimen name="status_bar_height_portrait">168px</dimen>|<dimen name="status_bar_height_portrait">135px</dimen>|' \
    "$FW_DIMENS"
fi
SYSUI_DIMENS="$DEV_DIR/overlay/OPlusSystemUIResTarget/res/values/dimens.xml"
if [ -f "$SYSUI_DIMENS" ] && ! grep -q "status_bar_padding_top" "$SYSUI_DIMENS"; then
  python3 - "$SYSUI_DIMENS" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
snippet = """<resources>
    <!-- Keep the status bar content centered on the camera hole (y=84px): (135 + 33) / 2 -->
    <dimen name="status_bar_padding_top">33px</dimen>

    <!-- Keep the lock screen clock in place with the shorter status bar. The margin is applied
         twice: 135 + 2 * 73 -->
    <dimen name="keyguard_clock_top_margin">73px</dimen>

    <!-- Keep the shade header centered on the camera hole: 84 * 2 -->
    <dimen name="large_screen_shade_header_min_height">168px</dimen>
"""
s = s.replace("<resources>\n", snippet + "\n", 1)
open(p, "w", encoding="utf-8").write(s)
PY
  mkdir -p "$DEV_DIR/overlay/OPlusSystemUIResTarget/res/values-land"
  cat > "$DEV_DIR/overlay/OPlusSystemUIResTarget/res/values-land/dimens.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<!--
     SPDX-FileCopyrightText: The LineageOS Project
     SPDX-License-Identifier: Apache-2.0
-->
<resources>
    <!-- The camera hole is on the side in landscape, use the default values -->
    <dimen name="status_bar_padding_top">0dp</dimen>
    <dimen name="keyguard_clock_top_margin">16dp</dimen>
    <dimen name="large_screen_shade_header_min_height">@*android:dimen/status_bar_height</dimen>
</resources>
EOF
  echo "  Aligned status bar height (135px) with camera cutout (crDroid b2d72774)."
fi

# 5. crDroid marketname, HFR privapp.list, and UFS 128KB readahead
DEV_VPROP="$DEV_DIR/properties/vendor.prop"
if [ -f "$DEV_VPROP" ]; then
  if ! grep -q "^ro\.product\.marketname=" "$DEV_VPROP"; then
    printf '\n# Device market name\nro.product.marketname=OnePlus 15T\n' >> "$DEV_VPROP"
  fi
  sed_inplace 's|^persist\.vendor\.camera\.privapp\.list=.*|persist.vendor.camera.privapp.list=org.lineageos.aperture,com.oplus.camera,com.ss.android.ugc.aweme,org.codeaurora.snapcam|' "$DEV_VPROP"
fi
MEM_SH="$COMMON_DIR/init/init.kernel.post_boot-memory.sh"
if [ -f "$MEM_SH" ]; then
  python3 - "$MEM_SH" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
old = "\t# Set 128 for <= 4GB &\n\t# set 512 for >= 5GB targets.\n\tif [ $MemTotal -le 4194304 ]; then\n\t\tra_kb=128\n\telse\n\t\tra_kb=512\n\tfi"
if old in s:
    s = s.replace(old, "\tra_kb=128", 1)
    open(p, "w", encoding="utf-8").write(s)
    print("  Set UFS readahead to 128KB in init.kernel.post_boot-memory.sh.")
PY
fi

# 6. LineageOS Gerrit #518473 / #518474 / #518660 (hardware/oplus QTI vibrator AIDL v2 + compositions + ramps)
echo "  Note: Apply LineageOS Gerrit #518473, #518474, #518660 in hardware/oplus if not yet merged upstream."

echo "=== [3.19/5] Applying v9 fixes (Android 17 PCC WRITE_SECURE_SETTINGS for ASI C.10+ At a Glance + system_ext marketname) ==="
# 1. Fix Android 17 QPR2 Private Compute Core (PCC) UID 30000+ SecurityException when
#    Play Store updates Android System Intelligence (com.google.android.as C.10+, pccId=30154)
#    and user toggles At a Glance / SmartspaceSettingsActivity (Settings.Secure.putInt).
#    PermissionService.kt checks permission.isAllowedInPrivateComputeCore after verifying
#    the main privileged app holds WRITE_SECURE_SETTINGS, matching DUMP right below it.
FW_MANIFEST="$ROOT_DIR/frameworks/base/core/res/AndroidManifest.xml"
if [ -f "$FW_MANIFEST" ]; then
  python3 - "$FW_MANIFEST" <<'PY'
import sys
p = sys.argv[1]
s = open(p, "r", encoding="utf-8").read()
old = """    <permission android:name="android.permission.WRITE_SECURE_SETTINGS"
        android:protectionLevel="signature|privileged|development|role|installer" />"""
new = """    <permission android:name="android.permission.WRITE_SECURE_SETTINGS"
        android:protectionLevel="signature|privileged|development|role|installer"
        android:permissionFlags="allowedInPrivateComputeCore" />"""
if old in s:
    s = s.replace(old, new, 1)
    open(p, "w", encoding="utf-8").write(s)
    print("  Patched frameworks/base/core/res/AndroidManifest.xml: added allowedInPrivateComputeCore to WRITE_SECURE_SETTINGS.")
elif 'name="android.permission.WRITE_SECURE_SETTINGS"' in s and 'allowedInPrivateComputeCore' in s.split('name="android.permission.WRITE_SECURE_SETTINGS"', 1)[1][:220]:
    print("  WRITE_SECURE_SETTINGS already has allowedInPrivateComputeCore, skipping.")
else:
    print("  WARNING: WRITE_SECURE_SETTINGS anchor changed in AndroidManifest.xml; please inspect manually.")
PY
fi

# 2. Place ro.product.marketname in system_ext.prop (Treble init blocks ro.product.* in vendor.prop)
if [ -f "$FAIR_SYSEXT_PROP" ] && ! grep -q "^ro\.product\.marketname=" "$FAIR_SYSEXT_PROP"; then
  printf '\n# v9: Device market name (must live outside vendor.prop on Treble)\nro.product.marketname=OnePlus 15T\n' >> "$FAIR_SYSEXT_PROP"
  echo "  Added ro.product.marketname=OnePlus 15T to fairlady system_ext.prop."
fi

echo "=== [5/5] Summary of modified files ==="
git -C "$DEV_DIR" status -s
echo "---"
git -C "$COMMON_DIR" status -s
echo "ADAPTATION_DONE"
