#!/usr/bin/env bash
# Scheme pre-action of the RttR app target.
#
# ios/xcode-build-rttr.sh builds the game with CMake/Ninja and passes the libraries to the app via
# build/<sdk>/rttr-link.rsp (@rttr-link.rsp in OTHER_LDFLAGS). Xcode does not see those libraries as
# inputs of the link step, so a build that only changes C++ code would keep the game code of the
# previous build in the app. Removing the app's debug dylib here (before Xcode computes the build)
# makes Xcode link it again in the same build.
#
# Usage: relink-app-if-cpp-changed.sh <build products dir> <repo dir>

set -euo pipefail

buildDir="${1:?Build products directory missing}"
repoDir="${2:?Repository directory missing}"
dylib="${buildDir}/RttR.app/RttR.debug.dylib"

# A fresh checkout has no dylib yet, the build creates it
[[ -f "${dylib}" ]] || exit 0

# Sources of the game executable. Ignore the RttR/ directory: Xcode tracks the Swift sources itself.
newerFile="$(find "${repoDir}/s25client/libs" "${repoDir}/s25client/extras" "${repoDir}/s25client/external" \
    "${repoDir}/ios" -type f \
    \( -name '*.c' -o -name '*.cpp' -o -name '*.h' -o -name '*.hpp' -o -name '*.m' -o -name '*.mm' \
    -o -name '*.cmake' -o -name 'CMakeLists.txt' -o -name '*.sh' -o -name '*.patch' \) \
    -newer "${dylib}" -print -quit 2>/dev/null || true)"

if [[ -n "${newerFile}" ]]; then
    rm -f "${dylib}"
fi

exit 0
