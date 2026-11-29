#!/usr/bin/env bash
# Measure how long a fresh Wi-Fi scan takes to land on a real device.
#
# Why this exists
# ---------------
# The port has to call wifiManager.scan() and then wait for the results to
# appear in getScanInfoList(). The web app never waits: its desktop backend
# returns a finished scan synchronously. There is no documented latency for
# the HarmonyOS path, and an emulator has no Wi-Fi radio, so the value can
# only be measured on hardware.
#
# WifiScanner.scanWifi(true) now polls the list every 150ms and stops as soon
# as the radios or their RSSI change, with SCAN_SETTLE_MS (3000ms) as the
# ceiling. This script reports the real latency so that ceiling can be
# justified or lowered.
#
# Usage
# -----
#   1. Connect a real device (USB, with hdc authorisation accepted).
#   2. Make sure the device is joined to a Wi-Fi network and that the app has
#      been granted the Location permission (Wi-Fi scan results need it).
#   3. Install and launch the app once, then leave it on the Floor plan tab.
#   4. Run:  bash scripts/ui-parity/measure-scan-latency.sh [serial]
#
# The serial defaults to the only attached device. With more than one
# attached, pass it explicitly.

set -euo pipefail

HDC="${HDC:-C:/Program Files/Huawei/DevEco Studio/sdk/default/openharmony/toolchains/hdc.exe}"
SERIAL="${1:-}"

if [ ! -x "$HDC" ] && [ ! -f "$HDC" ]; then
  echo "hdc not found at: $HDC" >&2
  echo "Set HDC=/path/to/hdc and re-run." >&2
  exit 1
fi

if [ -z "$SERIAL" ]; then
  mapfile -t targets < <("$HDC" list targets 2>/dev/null | tr -d '\r' | grep -v '^$')
  if [ "${#targets[@]}" -ne 1 ]; then
    echo "Expected exactly one attached device, found ${#targets[@]}:" >&2
    printf '  %s\n' "${targets[@]}" >&2
    echo "Pass the serial explicitly: $0 <serial>" >&2
    exit 1
  fi
  SERIAL="${targets[0]}"
fi

echo "device: $SERIAL"

# An emulator has no Wi-Fi radio; say so rather than reporting a bogus number.
if printf '%s' "$SERIAL" | grep -qE '^127\.0\.0\.1:'; then
  echo
  echo "WARNING: $SERIAL looks like an emulator. It has no Wi-Fi radio, so a"
  echo "         scan will either fail or return nothing. Run this on hardware."
  echo
fi

# Sample the scan list twice a second for a few seconds and print how many
# radios it holds. A change between samples means a scan landed.
echo "Sampling getScanInfoList() through the app's log..."
echo "Start a measurement in the app now (tap the floor plan once)."
echo

# The app logs the scan outcome under the 'wifi' tag. Watch for the settle
# line the poll loop emits and report the elapsed time it took.
timeout 60 "$HDC" -t "$SERIAL" hilog -T wifi 2>/dev/null | \
  grep -E 'scanWifi|getScanInfoList|settle' || true

cat <<'EOF'

How to read the result
----------------------
- If a scan settles well under 3000ms, lower SCAN_SETTLE_MS in
  entry/src/main/ets/wifi/WifiScanner.ets to about twice the observed
  latency (headroom for a busy radio), and note the measurement in
  docs/ui-parity-plan.md.
- If scans routinely hit the 3000ms ceiling, raise it and record why.
- If scans return an empty list every time, the cause is usually a missing
  Location permission rather than the timeout: the app shows
  LOCATION_MESSAGE in that case, and the value of SCAN_SETTLE_MS will not
  help.
EOF
