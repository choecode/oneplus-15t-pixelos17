#!/usr/bin/env bash
set -euo pipefail

# Local Mac helper to manage the GCP PixelOS build VM cleanly.
# Usage: ./scripts/vm_ctl.sh {start|stop|status|ssh|pull|pull-fw|delete}

PROJECT="${GCP_PROJECT:?Please export GCP_PROJECT=<your-gcp-project-id>}"
ZONE="asia-southeast1-b"
VM_NAME="pixelos-fairlady-builder"

case "${1:-status}" in
  start)
    gcloud compute instances start "$VM_NAME" --project="$PROJECT" --zone="$ZONE"
    gcloud compute instances list --project="$PROJECT" --filter="name=$VM_NAME"
    ;;
  stop)
    gcloud compute instances stop "$VM_NAME" --project="$PROJECT" --zone="$ZONE" --quiet
    gcloud compute instances list --project="$PROJECT" --filter="name=$VM_NAME"
    ;;
  status)
    gcloud compute instances list --project="$PROJECT"
    echo "--- Disks ---"
    gcloud compute disks list --project="$PROJECT"
    ;;
  ssh)
    gcloud compute ssh "$VM_NAME" --project="$PROJECT" --zone="$ZONE"
    ;;
  pull)
    OUT_DIR="${2:-./out_fairlady}"
    mkdir -p "$OUT_DIR"
    gcloud compute scp --project="$PROJECT" --zone="$ZONE" \
      "$VM_NAME":~/pixelos/out/target/product/fairlady/PixelOS_*.zip \
      "$VM_NAME":~/pixelos/out/target/product/fairlady/boot.img \
      "$VM_NAME":~/pixelos/out/target/product/fairlady/init_boot.img \
      "$VM_NAME":~/pixelos/out/target/product/fairlady/vendor_boot.img \
      "$VM_NAME":~/pixelos/out/target/product/fairlady/dtbo.img \
      "$VM_NAME":~/pixelos/out/target/product/fairlady/vbmeta.img \
      "$VM_NAME":~/pixelos/out/target/product/fairlady/recovery.img \
      "$VM_NAME":~/pixelos/out/target/product/fairlady/super_empty.img \
      "$OUT_DIR/"
    echo "Downloaded ROM & partition artifacts to $OUT_DIR"
    shasum -a 256 "$OUT_DIR"/PixelOS_*.zip 2>/dev/null || true
    ;;
  pull-fw)
    FW_OUT="${2:-./out_fairlady/firmware_17.0.1.200}"
    mkdir -p "$FW_OUT"
    gcloud compute scp --project="$PROJECT" --zone="$ZONE" \
      "$VM_NAME":~/pixelos/vendor/oneplus/fairlady/radio/*.img \
      "$FW_OUT/"
    echo "Downloaded $(ls -1 "$FW_OUT"/*.img | wc -l | tr -d ' ') Android 17 firmware images to $FW_OUT"
    ;;
  delete)
    echo "WARNING: This permanently deletes VM $VM_NAME and its 500GB boot disk!"
    read -r -p "Type DELETE to confirm: " confirm
    if [ "$confirm" = "DELETE" ]; then
      gcloud compute instances delete "$VM_NAME" --project="$PROJECT" --zone="$ZONE" --quiet
      gcloud compute disks list --project="$PROJECT"
    else
      echo "Aborted."
    fi
    ;;
  *)
    echo "Usage: $0 {start|stop|status|ssh|pull [out_dir]|delete}" >&2
    exit 1
    ;;
esac
