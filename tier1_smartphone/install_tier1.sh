#!/usr/bin/env bash
# =============================================================================
# HemaPath Tier 1 — Android Sideload Bulk-Deploy Script
# For MoH field teams distributing to multiple phones over USB
# =============================================================================
# Usage:   ./install_tier1.sh [PATH_TO_APK]
# Default APK: ./hemapath-tier1-v2.0.apk
# =============================================================================

set -euo pipefail

APK_PATH="${1:-./hemapath-tier1-v2.0.apk}"
VERSION="2.0"
APP_ID="org.eehlss.hemapath"

echo "============================================================"
echo "  HemaPath Tier 1 Bulk Sideload  —  v${VERSION}"
echo "  EEHLSS MedLabAI-LIS"
echo "============================================================"

# --- 1. Check adb ---
if ! command -v adb &> /dev/null; then
  echo "[ERROR] adb not found. Install Android platform-tools:"
  echo "        sudo apt install adb          # Ubuntu/Debian"
  echo "        brew install android-platform-tools   # macOS"
  exit 1
fi

# --- 2. Check APK ---
if [ ! -f "${APK_PATH}" ]; then
  echo "[ERROR] APK not found at ${APK_PATH}"
  echo "        Provide the APK path as first argument or place it at ./hemapath-tier1-v2.0.apk"
  exit 1
fi

APK_SHA256=$(sha256sum "${APK_PATH}" | awk '{print $1}')
echo "[INFO]  APK:    ${APK_PATH}"
echo "[INFO]  SHA256: ${APK_SHA256}"
echo

# --- 3. Detect connected phones ---
echo "[INFO] Detecting connected devices..."
adb devices
DEVICES=$(adb devices | tail -n +2 | grep -v '^$' | awk '{print $1}' | grep -v 'unauthorized' || true)

if [ -z "${DEVICES}" ]; then
  echo "[ERROR] No authorized devices found."
  echo "        On each phone: enable Developer Options → USB debugging → allow fingerprint"
  exit 1
fi

DEVICE_COUNT=$(echo "${DEVICES}" | wc -l)
echo "[INFO] Found ${DEVICE_COUNT} device(s)"
echo

# --- 4. Install APK on each device ---
for SERIAL in ${DEVICES}; do
  echo "------------------------------------------------------------"
  echo "Installing on device: ${SERIAL}"
  echo "------------------------------------------------------------"

  DEVICE_MODEL=$(adb -s "${SERIAL}" shell getprop ro.product.model | tr -d '\r')
  ANDROID_VERSION=$(adb -s "${SERIAL}" shell getprop ro.build.version.release | tr -d '\r')
  echo "  Model:   ${DEVICE_MODEL}"
  echo "  Android: ${ANDROID_VERSION}"

  # Uninstall old version (if exists)
  if adb -s "${SERIAL}" shell pm list packages | grep -q "${APP_ID}"; then
    echo "  [INFO] Removing existing installation..."
    adb -s "${SERIAL}" uninstall "${APP_ID}" > /dev/null || true
  fi

  # Install
  echo "  [INFO] Installing..."
  if adb -s "${SERIAL}" install -r "${APK_PATH}"; then
    echo "  [ OK ] Installed on ${SERIAL}"
  else
    echo "  [FAIL] Install failed on ${SERIAL}"
    continue
  fi

  # Grant camera & storage permissions (saves user clicks)
  adb -s "${SERIAL}" shell pm grant "${APP_ID}" android.permission.CAMERA || true
  adb -s "${SERIAL}" shell pm grant "${APP_ID}" android.permission.WRITE_EXTERNAL_STORAGE || true
  adb -s "${SERIAL}" shell pm grant "${APP_ID}" android.permission.READ_EXTERNAL_STORAGE || true

  echo
done

echo "============================================================"
echo "  Bulk deploy complete."
echo "  Next: on each phone, open HemaPath, run the 20-slide"
echo "  calibration deck (one-time, ~10 minutes)."
echo "============================================================"
