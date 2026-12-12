# Shared settings for the iOS build scripts. Source this file from bash, do not run it.

[[ -n "${BASH_SOURCE[0]:-}" ]] || { echo "ios/common.sh must be sourced from bash" >&2; return 1; }
IOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "${IOS_DIR}/ios.toolchain.cmake" ]] || { echo "Cannot locate ios/ directory" >&2; return 1; }
REPO_DIR="$(cd "${IOS_DIR}/.." && pwd)"
DEPS_DIR="${REPO_DIR}/deps"
SRC_DIR="${REPO_DIR}/build/deps-src"
DL_DIR="${SRC_DIR}/_dl"
DEPS_BUILD_DIR="${REPO_DIR}/build/deps"
LOG_DIR="${REPO_DIR}/build/logs"
TOOLCHAIN_FILE="${IOS_DIR}/ios.toolchain.cmake"

IOS_DEPLOYMENT_TARGET="26.0"
IOS_SDKS=(iphoneos iphonesimulator)
JOBS="$(sysctl -n hw.ncpu)"

# name|version|url|sha256
DEP_LUA="lua|5.2.4|https://www.lua.org/ftp/lua-5.2.4.tar.gz|b9e2e4aad6789b3b63a056d442f7b39f0ecfca3ae0f1fc0ae4e9614401b69f4b"
DEP_MINIUPNPC="miniupnpc|2.3.3|https://github.com/miniupnp/miniupnp/releases/download/miniupnpc_2_3_3/miniupnpc-2.3.3.tar.gz|d52a0afa614ad6c088cc9ddff1ae7d29c8c595ac5fdd321170a05f41e634bd1a"
DEP_SAMPLERATE="libsamplerate|0.2.2|https://github.com/libsndfile/libsamplerate/releases/download/0.2.2/libsamplerate-0.2.2.tar.xz|3258da280511d24b49d6b08615bbe824d0cacc9842b0e4caf11c52cf2b043893"
DEP_SDL2="SDL2|2.32.10|https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10.tar.gz|5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165"
DEP_SDL2_MIXER="SDL2_mixer|2.8.2|https://github.com/libsdl-org/SDL_mixer/releases/download/release-2.8.2/SDL2_mixer-2.8.2.tar.gz|938dff531d00ace2296557a6599abe6f34599e2f34f0a4a08a397e2ccac8b8f7"
DEP_BOOST="boost|1.92.0|https://github.com/boostorg/boost/releases/download/boost-1.92.0/boost-1.92.0-b2-nodocs.tar.xz|ea7b982002cc9dfbe59b0b217b206f470dc75f3de0bb2973d844118934d82411"
DEP_XZ="xz|5.8.1|https://github.com/tukaani-project/xz/releases/download/v5.8.1/xz-5.8.1.tar.xz|0b54f79df85912504de0b14aec7971e3f964491af1812d83447005807513cd9e"
# innoextract unpacks the GOG installer (Inno Setup 5.6.2 up to 6.4.0) inside the app. Release 1.9 (2020) is too old for
# newer installers (Inno Setup 6.3/6.4, fixes for GOG Galaxy installers), so pin a commit of the development branch
# (Feb 2025, "1.10-dev"). GitHub archive of that commit.
DEP_INNOEXTRACT="innoextract|1.10-dev-6e9e34e|https://github.com/dscharrer/innoextract/archive/6e9e34ed0876014fdb46e684103ef8c3605e382e.tar.gz|4d885b27e452dcb137a9d97736b19478447f172bcfed1aa98d80138e9a4c08ae"
# gl4es has no releases, pin a commit (same repository upstream RttR fetches for RTTR_OPENGL=GL4ES)
DEP_GL4ES="gl4es|2037865590d410bcd7b8d1f22b841472ed6d39ac|https://github.com/ptitSeb/gl4es/archive/2037865590d410bcd7b8d1f22b841472ed6d39ac.tar.gz|eaee3043a95eab40570539592f3f85f23d855286418dfacd961fa91d5211560d"

log() { printf '\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

# fetch_source <DEP_* string> -> prints the extracted source directory
fetch_source() {
    local name version url sha
    IFS='|' read -r name version url sha <<<"$1"
    local archive="${DL_DIR}/$(basename "${url}")"
    local dest="${SRC_DIR}/${name}-${version}"
    mkdir -p "${DL_DIR}"
    if [[ ! -f "${archive}" ]]; then
        log "Downloading ${name} ${version}" >&2
        curl -fL --retry 3 -o "${archive}.part" "${url}" >&2
        mv "${archive}.part" "${archive}"
    fi
    echo "${sha}  ${archive}" | shasum -a 256 -c --status - || die "Checksum mismatch for ${archive}"
    if [[ ! -d "${dest}" ]]; then
        local tmp="${dest}.extract"
        rm -rf "${tmp}" && mkdir -p "${tmp}"
        tar -xf "${archive}" -C "${tmp}"
        # Archives contain a single top-level folder
        mv "${tmp}"/* "${dest}"
        rm -rf "${tmp}"
    fi
    echo "${dest}"
}

# The multiplayer handshake compares the full git hash (RTTR_REVISION) of server and client. iOS builds report the
# hash of the official upstream build instead of our ios-port commit, so they can play with official clients.
# Source: $RTTR_REVISION (override) or ios/upstream-revision.txt.
upstream_revision() {
    local rev="${RTTR_REVISION:-}"
    [[ -n "${rev}" ]] || rev="$(head -n 1 "${IOS_DIR}/upstream-revision.txt" 2>/dev/null | tr -d '[:space:]')"
    [[ "${rev}" =~ ^[0-9a-f]{40}$ ]] || die "No valid 40-digit git hash in ios/upstream-revision.txt (or \$RTTR_REVISION)"
    echo "${rev}"
}

# Optional official nightly/release version (e.g. 20261201) from $RTTR_VERSION or line 2 of ios/upstream-revision.txt,
# so the displayed version matches the official build on siedler25.org.
upstream_version() {
    local ver="${RTTR_VERSION:-}"
    [[ -n "${ver}" ]] || ver="$(sed -n '2p' "${IOS_DIR}/upstream-revision.txt" 2>/dev/null | tr -d '[:space:]')"
    echo "${ver}"
}

sdk_path() { xcrun --sdk "$1" --show-sdk-path; }

ios_platform_for_sdk() {
    case "$1" in
        iphoneos) echo OS ;;
        iphonesimulator) echo SIMULATOR ;;
        *) die "Unknown SDK $1" ;;
    esac
}

# cmake_dep <name> <source dir> <sdk> [extra cmake args...]
# Configures, builds and installs a CMake project into deps/<sdk>.
cmake_dep() {
    local name="$1" src="$2" sdk="$3"
    shift 3
    local bdir="${DEPS_BUILD_DIR}/${name}-${sdk}"
    rm -rf "${bdir}"
    cmake -S "${src}" -B "${bdir}" -G Ninja \
        -DCMAKE_TOOLCHAIN_FILE="${TOOLCHAIN_FILE}" \
        -DRTTR_IOS_PLATFORM="$(ios_platform_for_sdk "${sdk}")" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="${DEPS_DIR}/${sdk}" \
        -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
        -DBUILD_SHARED_LIBS=OFF \
        "$@"
    cmake --build "${bdir}" -j "${JOBS}"
    cmake --install "${bdir}"
}

# make_xcframework <lib file name, e.g. libSDL2.a>
# Bundles deps/<sdk>/lib/<lib> of both SDKs into deps/xcframeworks/<Name>.xcframework.
make_xcframework() {
    local lib="$1"
    local fwname="${lib#lib}"
    fwname="${fwname%.a}"
    local out="${DEPS_DIR}/xcframeworks/${fwname}.xcframework"
    local args=()
    local sdk
    for sdk in "${IOS_SDKS[@]}"; do
        [[ -f "${DEPS_DIR}/${sdk}/lib/${lib}" ]] || die "Missing ${DEPS_DIR}/${sdk}/lib/${lib}"
        args+=(-library "${DEPS_DIR}/${sdk}/lib/${lib}")
    done
    rm -rf "${out}"
    mkdir -p "${DEPS_DIR}/xcframeworks"
    xcodebuild -create-xcframework "${args[@]}" -output "${out}" >/dev/null
    log "Created ${out#"${REPO_DIR}/"}"
}
