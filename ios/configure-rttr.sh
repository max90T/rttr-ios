#!/usr/bin/env bash
# Configures s25client with CMake + Ninja.
#
# Usage: ios/configure-rttr.sh <macos|macos-touch|sim|device> [extra cmake args...]
#   macos       -> build/macos       (desktop reference build like upstream, dependencies from Homebrew)
#   macos-touch -> build/macos-touch (like macos, with the touch UI module RTTR_TOUCH_UI for tests on the Mac)
#   sim         -> build/ios-sim     (iphonesimulator, dependencies from deps/iphonesimulator)
#   device      -> build/ios-device  (iphoneos, dependencies from deps/iphoneos)

set -euo pipefail
source "$(dirname "$0")/common.sh"

target="${1:-}"
[[ -n "${target}" ]] || die "Usage: $0 <macos|macos-touch|sim|device> [extra cmake args...]"
shift

common_args=(
    -G Ninja
    -DCMAKE_BUILD_TYPE=RelWithDebInfo
    -DRTTR_BUILD_UPDATER=OFF
    -DRTTR_BUNDLE=OFF
)

case "${target}" in
    macos)
        cmake -S "${REPO_DIR}/s25client" -B "${REPO_DIR}/build/macos" "${common_args[@]}" \
            -DCMAKE_PREFIX_PATH=/opt/homebrew "$@"
        ;;
    macos-touch)
        cmake -S "${REPO_DIR}/s25client" -B "${REPO_DIR}/build/macos-touch" "${common_args[@]}" \
            -DCMAKE_PREFIX_PATH=/opt/homebrew -DRTTR_TOUCH_UI=ON "$@"
        ;;
    sim | device)
        platform=SIMULATOR bdir=ios-sim sdk=iphonesimulator
        [[ "${target}" == device ]] && platform=OS bdir=ios-device sdk=iphoneos
        [[ -f "${DEPS_DIR}/${sdk}/lib/libgl4es.a" ]] || die "Dependencies missing, run ios/build-deps.sh first"
        # CMAKE_PROJECT_RTTR_INCLUDE: imported targets for SDL2 and gl4es from deps/ (see ios/ios-targets.cmake)
        # RTTR_INCLUDE_DEVTOOLS=OFF: dev-tools contains a macOS Lua which must not be picked up
        # RTTR_STATIC_DRIVERS=ON: iOS apps cannot dlopen the driver libraries
        # RTTR_TOUCH_UI=ON: touch screen user interface (libs/s25main/touch)
        # RTTR_BINDIR=.: the executable sits directly in RttR.app, so the app bundle is the prefix path
        #                (data in RttR.app/share/s25rttr, copied by ios/xcode-copy-data.sh)
        # RTTR_REVISION / RTTR_VERSION: git hash and official build date of the upstream nightly,
        #                so iOS clients match the official build (see common.sh)
        version_args=()
        ver="$(upstream_version)"
        [[ -n "${ver}" ]] && version_args+=(-DRTTR_VERSION="${ver}")
        cmake -S "${REPO_DIR}/s25client" -B "${REPO_DIR}/build/${bdir}" "${common_args[@]}" \
            "${version_args[@]}" \
            -DRTTR_REVISION="$(upstream_revision)" \
            -DCMAKE_TOOLCHAIN_FILE="${TOOLCHAIN_FILE}" \
            -DCMAKE_PROJECT_RTTR_INCLUDE="${IOS_DIR}/ios-targets.cmake" \
            -DRTTR_IOS_PLATFORM="${platform}" \
            -DRTTR_OPENGL=GL4ES \
            -DRTTR_STATIC_DRIVERS=ON \
            -DRTTR_TOUCH_UI=ON \
            -DRTTR_BINDIR=. \
            -DRTTR_INCLUDE_DEVTOOLS=OFF \
            -DRTTR_USE_STATIC_BOOST=ON \
            -DBUILD_TESTING=OFF \
            "$@"
        ;;
    *)
        die "Unknown target '${target}'. Use macos, macos-touch, sim or device."
        ;;
esac
