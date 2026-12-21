#!/bin/sh
# Builds the current code and installs it on a connected iPhone, then opens it.
#
# Installs on the iPhone remembered in build/device/phone. On the first run it
# remembers the only iPhone paired with this Mac, or asks for DEVICE=<udid> if
# there are several. DEVICE=<udid> also switches to another phone. Build
# products stay in build/ so later runs are incremental.
#
#     sh Senku/install_phone.sh              # from the repository root
#     DEVICE=<udid> sh Senku/install_phone.sh
set -eu

REPO=$(cd "$(dirname "$0")/.." && pwd)
DD="$REPO/build/device"

SAVED="$DD/phone"
LIST=$(xcrun devicectl list devices 2>/dev/null)

# Physical iPhones paired with this Mac: "<udid> <state>" per line.
phones=$(echo "$LIST" | awk '/iPhone[0-9]/ && /physical/ {
  for (i = 1; i <= NF; i++) if ($i == "(UDID)") print $(i-1), ($0 ~ /available \(paired\)|connected/ ? "available" : "away") }')

if [ -z "${DEVICE:-}" ] && [ -f "$SAVED" ]; then
  DEVICE=$(cat "$SAVED")
fi
if [ -z "${DEVICE:-}" ]; then
  count=$(echo "$phones" | grep -c . || true)
  if [ "$count" -ne 1 ]; then
    echo "Found $count paired iPhones. Choose one with DEVICE=<udid>:" >&2
    echo "$LIST" | awk 'NR <= 2 || (/iPhone[0-9]/ && /physical/)' >&2
    exit 1
  fi
  DEVICE=${phones%% *}
fi
if ! echo "$LIST" | grep -F "$DEVICE" | grep -Eq "available \(paired\)|connected"; then
  echo "Your iPhone ($DEVICE) isn't reachable. Unlock it and keep it on the same Wi-Fi or plugged in." >&2
  exit 1
fi
mkdir -p "$DD"
echo "$DEVICE" >"$SAVED"

# ENABLE_DEBUG_DYLIB=NO: a Debug build otherwise puts the code in a separate
# dylib behind a stub, and Xcode then skips the App Intents metadata for the
# app and its widgets. Without it the Live Activity's +30s and End buttons,
# widget buttons and Siri phrases all do nothing.
echo "Building..."
cd "$REPO/Senku"
LOG="$DD/build.log"
mkdir -p "$DD"
if ! xcodebuild -project Senku.xcodeproj -scheme Senku -configuration Debug \
    -destination 'generic/platform=iOS' -derivedDataPath "$DD" \
    -allowProvisioningUpdates ENABLE_DEBUG_DYLIB=NO build >"$LOG" 2>&1; then
  grep -E "error:" "$LOG" | sort -u || tail -20 "$LOG"
  echo "Build failed. Full log: $LOG" >&2
  exit 1
fi

APP="$DD/Build/Products/Debug-iphoneos/Senku.app"
echo "Installing on ${DEVICE}..."
xcrun devicectl device install app --device "$DEVICE" "$APP" >/dev/null
xcrun devicectl device process launch --device "$DEVICE" \
  --terminate-existing pk.Senku >/dev/null 2>&1 || true
echo "Installed."
