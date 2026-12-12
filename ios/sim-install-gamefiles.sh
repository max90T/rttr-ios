#!/usr/bin/env bash
# Puts the original Settlers II files into a simulator.
#
# Default: copies the folder unchanged into the Files app ("On My iPad/Siedler II"), so it can be
# picked in the app's import screen (RttR/ImportView.swift), like a user would do it.
#
# If the source is a file (the GOG installer setup_*.exe), it is copied into the Files app as it is
# ("On My iPad/<file name>"), to be picked with "GOG-Installer (.exe) auswählen".
#
# --direct: skips the import screen and copies the files straight into the app container
# (Library/Application Support/S2, see RttR/GameData.swift). iOS (and the simulator) has a
# case-sensitive file system and RttR expects upper case names (GFX/PALETTE/PAL5.BBM), so all names
# are converted to upper case while copying, like the import does. The app must have been installed
# once (run it from Xcode).
#
# Usage: ios/sim-install-gamefiles.sh [--direct] [source dir | installer .exe]     (default: GAMEFILES)
#
# Environment:
#   RTTR_SIM_DEVICE   simulator UDID (default: "booted", i.e. the only booted simulator)

set -euo pipefail
source "$(dirname "$0")/common.sh"

direct=false
if [[ "${1:-}" == "--direct" ]]; then
    direct=true
    shift
fi
src="${1:-${REPO_DIR}/GAMEFILES}"
bundle_id="de.maxot.RTTR"
device="${RTTR_SIM_DEVICE:-booted}"
[[ -e "${src}" ]] || die "${src} not found"

[[ -d "${src}" || -f "${src}" ]] || die "${src} is neither a folder nor a file"
[[ "${direct}" == false || -d "${src}" ]] || die "--direct needs a folder"
if [[ "${direct}" == false ]]; then
    # Local storage of the Files app ("On My iPad")
    group="$(xcrun simctl get_app_container "${device}" com.apple.DocumentsApp groups 2>/dev/null \
        | awk -F'\t' '$1 == "group.com.apple.FileProvider.LocalStorage" { print $2 }')"
    [[ -n "${group}" ]] || die "Files app storage not found in simulator '${device}'"
    if [[ -f "${src}" ]]; then
        mkdir -p "${group}/File Provider Storage"
        cp "${src}" "${group}/File Provider Storage/"
        log "Copied $(basename "${src}") to the Files app (On My iPad), pick it in the app"
        exit 0
    fi
    dest="${group}/File Provider Storage/Siedler II"
    log "Copying ${src} to the Files app: On My iPad/Siedler II"
    rm -rf "${dest}"
    mkdir -p "${dest}"
    rsync -a --exclude '.*' "${src}/" "${dest}/"
    log "Done: $(find "${dest}" -type f | wc -l | tr -d ' ') files, pick the folder in the app"
    exit 0
fi

container="$(xcrun simctl get_app_container "${device}" "${bundle_id}" data 2>/dev/null)" \
    || die "${bundle_id} is not installed in simulator '${device}', run the app from Xcode first"
dest="${container}/Library/Application Support/S2"

log "Copying ${src} to ${dest} (upper case names)"
rm -rf "${dest}"
/usr/bin/python3 -I - "${src}" "${dest}" <<'EOF'
import os, shutil, sys

src, dest = sys.argv[1:3]
for root, dirs, files in os.walk(src):
    rel = os.path.relpath(root, src)
    target = os.path.join(dest, rel.upper()) if rel != "." else dest
    os.makedirs(target, exist_ok=True)
    for name in files:
        if not name.startswith("."):
            shutil.copy2(os.path.join(root, name), os.path.join(target, name.upper()))
EOF
log "Done: $(find "${dest}" -type f | wc -l | tr -d ' ') files"
