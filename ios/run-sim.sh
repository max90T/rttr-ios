#!/usr/bin/env bash
# Installs the RttR app (built in Xcode for the simulator) and launches it with its console output
# in this terminal. Boots the simulator if necessary and, on first use, puts the game files into
# the Files app for the import screen (ios/sim-install-gamefiles.sh). All arguments are passed to the game.
#
# Usage: ios/run-sim.sh [game args...]      e.g. ios/run-sim.sh --version
#
# Environment:
#   RTTR_SIM_DEVICE   simulator name (default: "iPad Pro 11-inch (M5)")
#   RTTR_SIM_RUNTIME  runtime name   (default: "iOS 27.0")

set -euo pipefail
source "$(dirname "$0")/common.sh"

device_name="${RTTR_SIM_DEVICE:-iPad Pro 11-inch (M5)}"
runtime_name="${RTTR_SIM_RUNTIME:-iOS 27.0}"
bundle_id="de.maxot.RTTR"

udid="$(xcrun simctl list devices available -j | /usr/bin/python3 -c '
import json, sys
name, runtime = sys.argv[1], sys.argv[2]
data = json.load(sys.stdin)["devices"]
for key, devices in data.items():
    # key: com.apple.CoreSimulator.SimRuntime.iOS-27-0
    if key.rsplit(".", 1)[-1] != runtime.replace(" ", "-").replace(".", "-"):
        continue
    for d in devices:
        if d["name"] == name:
            print(d["udid"])
            sys.exit(0)
' "${device_name}" "${runtime_name}")" || true
[[ -n "${udid}" ]] || die "No simulator '${device_name}' with ${runtime_name} found (xcrun simctl list devices)"

if ! xcrun simctl list devices | grep -q "${udid}) (Booted)"; then
    log "Booting ${device_name} (${runtime_name})"
    xcrun simctl boot "${udid}"
fi

# The app is built by Xcode (Cmd+B, destination: any iPad simulator) into its DerivedData folder
app="$(ls -dt "${HOME}"/Library/Developer/Xcode/DerivedData/RttR-*/Build/Products/Debug-iphonesimulator/RttR.app \
    2>/dev/null | head -n 1)"
[[ -d "${app}" ]] || die "RttR.app not found, build it in Xcode first (Cmd+B with a simulator as destination)"

log "Installing on ${device_name}"
xcrun simctl install "${udid}" "${app}"
container="$(xcrun simctl get_app_container "${udid}" "${bundle_id}" data)"
group="$(xcrun simctl get_app_container "${udid}" com.apple.DocumentsApp groups \
    | awk -F'\t' '$1 == "group.com.apple.FileProvider.LocalStorage" { print $2 }')"
if [[ ! -d "${container}/Library/Application Support/S2" && ! -d "${group}/File Provider Storage/Siedler II" ]]; then
    # Offer the game files in the Files app, to be picked in the import screen
    RTTR_SIM_DEVICE="${udid}" "${IOS_DIR}/sim-install-gamefiles.sh"
fi

log "Running RttR $* in ${device_name}"
exec xcrun simctl launch --console-pty --terminate-running-process "${udid}" "${bundle_id}" "$@"
