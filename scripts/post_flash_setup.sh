#!/usr/bin/env bash
set -euo pipefail

ADB="${ADB:-/opt/homebrew/bin/adb}"

echo "=== Checking ADB device ==="
"$ADB" devices -l
"$ADB" get-state >/dev/null

echo "=== Setting domestic Captive Portal (generate_204) ==="
"$ADB" shell settings put global captive_portal_http_url http://connect.rom.miui.com/generate_204
"$ADB" shell settings put global captive_portal_https_url https://connect.rom.miui.com/generate_204

echo "=== Verifying settings ==="
"$ADB" shell '
  echo "captive_portal_http_url=$(settings get global captive_portal_http_url)"
  echo "captive_portal_https_url=$(settings get global captive_portal_https_url)"
  echo "custom_ver=$(getprop ro.custom.version)"
  echo "build_type=$(getprop ro.build.type) tags=$(getprop ro.build.tags)"
'
echo "POST_FLASH_SETUP_DONE"
