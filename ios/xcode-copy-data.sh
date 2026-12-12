#!/usr/bin/env bash
# Xcode "Run Script" build phase of the RttR app target (runs after linking).
#
# Copies RttR's own data (build/<dir>/share/s25rttr/RTTR incl. translations, created by the
# "translations" target) into the app bundle. With RTTR_BINDIR=. the bundle is RttR's prefix path,
# so the game finds it at RttR.app/share/s25rttr/RTTR.

set -euo pipefail
source "$(dirname "$0")/common.sh"

case "${PLATFORM_NAME:-}" in
    iphonesimulator) bdir=ios-sim ;;
    iphoneos) bdir=ios-device ;;
    *) die "Unsupported platform '${PLATFORM_NAME:-}'" ;;
esac
src="${REPO_DIR}/build/${bdir}/share/s25rttr/RTTR"
dst="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/share/s25rttr/RTTR"
[[ -d "${src}" ]] || die "${src} missing, the RttR build phase should have created it"

mkdir -p "${dst}"
# iCloud Drive makes conflict copies ("foo 2.bmp", "foo 2") when two builds write into build/ at the same time.
# The game loads folders like assets/base/io_new by the number in the file name and crashes on a second file
# with the same number, so those copies must never get into the app (--delete-excluded also removes old ones).
rsync -a --delete --delete-excluded --exclude '.DS_Store' --exclude '* [2-9]' --exclude '* [2-9].*' "${src}/" "${dst}/"
