#!/usr/bin/env bash
# Measure how long a fresh Wi-Fi scan takes to land on a real device.
#
# Why this exists
# ---------------
# The port has to ask the system for a scan and then wait for the results to
# appear in getScanInfoList(). The web app never waits: its desktop backend
# returns a finished scan synchronously. There is no documented latency for
# the HarmonyOS path, and an emulator has no Wi-Fi radio, so the value can
# only be measured on hardware.
#
# WifiScanner.scanWifi(true) polls the list every 150ms and stops as soon as
# the radios or their RSSI change, with SCAN_SETTLE_MS as the ceiling. This
# script reports the real latency so that ceiling can be justified or lowered.
#
# Usage
# -----
#   1. Connect a real device (USB, with hdc authorisation accepted).
#   2. Make sure the device is joined to a Wi-Fi network and that the app has
#      been granted the Location permission (Wi-Fi scan results need it).
#   3. Install and launch the app once, turn on Settings -> "Scan all access
#      points", then leave the app on the Floor plan tab.
#   4. Run:  bash scripts/ui-parity/measure-scan-latency.sh [serial]
#   5. Tap the floor plan repeatedly, leaving several seconds between taps.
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

echo "Watching the app's log for one scan line per measurement."
echo "Tap the floor plan several times now, with a few seconds between taps."
echo

# The app logs under the tag WHM/wifi (common/Log.ets prefixes every tag with
# "WHM/"). hilog matches the tag as printed, so the full name is needed - a
# bare "wifi" matches nothing. With no -x, hilog keeps printing as logs arrive,
# which is what a live measurement needs; timeout bounds it.
#
# One line per scan, three shapes:
#   scan settle 1600 ms (changed)    a scan landed after 1600ms
#   scan settle 3200 ms (TIMEOUT)    no change within the ceiling
#   scan settle 0 ms (REJECTED)      the system refused the request outright
timeout 90 "$HDC" -t "$SERIAL" shell "hilog -T WHM/wifi" 2>/dev/null | \
  grep -E 'scan settle|startScan' || true

cat <<'EOF'

How to read the result
----------------------
- "changed" lines are the usable samples: take their median, and set
  SCAN_SETTLE_MS in entry/src/main/ets/wifi/WifiScanner.ets to about twice
  that median (headroom for a busy radio). Record the numbers in
  docs/ui-parity-plan.md.
- "TIMEOUT" lines mean no change within the ceiling: raise SCAN_SETTLE_MS and
  record why. A TIMEOUT on every single attempt is usually not a timeout at
  all - check for a "Permission denied" line just above it.
- "REJECTED" lines are the system's scan throttle (BusinessError 1): the
  request never happened, so there is nothing to time. Space the taps further
  apart. The app reports these instead of saving the previous scan's results.
- If scans return an empty list every time, the cause is usually a missing
  permission rather than the timeout: the app shows LOCATION_MESSAGE in that
  case, and the value of SCAN_SETTLE_MS will not help.
EOF
