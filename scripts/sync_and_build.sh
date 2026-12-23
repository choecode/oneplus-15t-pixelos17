#!/usr/bin/env bash
set -euo pipefail

# Sync PixelOS 17 QPR2 + fairlady sources, adapt device trees, and build PixelOS.
# Run INSIDE tmux on the GCP VM:
#   tmux new -s build
#   ~/scripts/sync_and_build.sh [--user] [--revert-flicker-commits] [--sync-only] [--build-only]

BUILD_VARIANT="userdebug"
REVERT_FLAG=""
DO_SYNC=true
DO_BUILD=true

for arg in "$@"; do
  case "$arg" in
    --user) BUILD_VARIANT="user" ;;
    --userdebug) BUILD_VARIANT="userdebug" ;;
    --revert-flicker-commits) REVERT_FLAG="--revert-flicker-commits" ;;
    --sync-only) DO_BUILD=false ;;
    --build-only) DO_SYNC=false ;;
    *)
      echo "Unknown option: $arg" >&2
      echo "Usage: $0 [--user|--userdebug] [--revert-flicker-commits] [--sync-only|--build-only]" >&2
      exit 1
      ;;
  esac
done

export PATH="$HOME/bin:$PATH"
export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
export CCACHE_DIR="$HOME/.ccache"

# Kleaf 6.12 kernel cache (safe cap for 500GB disk; speeds up repeat device-tree/flicker builds)
export KERNEL_CACHE_DIR="$HOME/.kernel-cache"
export KERNEL_CACHE_MAX_GB=35
mkdir -p "$KERNEL_CACHE_DIR"

# Keep soong_build comfortably inside 128GB RAM
export GOMEMLIMIT=96GiB

# Verify Ubuntu 24.04 nsjail sysctl is active
if [ "$(sysctl -n kernel.apparmor_restrict_unprivileged_userns 2>/dev/null || echo 1)" != "0" ]; then
  echo "Applying nsjail sysctl fix..."
  sudo sysctl -w kernel.apparmor_restrict_unprivileged_userns=0
fi

cd "$HOME/pixelos"

if [ "$DO_SYNC" = true ]; then
  echo "=== [1/3] Syncing PixelOS 17 QPR2 + fairlady trees ==="
  if ! repo sync -c -j"$(nproc --all)" --force-sync --no-clone-bundle --no-tags; then
    echo "Retrying repo sync with -j8..."
    repo sync -c -j8 --force-sync --no-clone-bundle --no-tags
  fi

  echo "=== [2/3] Adapting fairlady & sm8850-common for PixelOS 17 QPR2 ==="
  "$HOME/scripts/adapt_fairlady_pixelos17.sh" $REVERT_FLAG
fi

if [ "$DO_BUILD" = true ]; then
  echo "=== [3/3] Starting PixelOS 17 QPR2 build (custom_fairlady-cp4a-${BUILD_VARIANT}) ==="
  set +u
  source build/envsetup.sh
  breakfast fairlady "$BUILD_VARIANT"
  set -u

  m pixelos -j"$(nproc --all)"

  echo "=== Build finished! Artifacts: ==="
  ls -lh out/target/product/fairlady/PixelOS_*.zip out/target/product/fairlady/{boot,init_boot,vendor_boot,dtbo,vbmeta,recovery,super_empty}.img 2>/dev/null || true
  sha256sum out/target/product/fairlady/PixelOS_*.zip 2>/dev/null || true
fi
