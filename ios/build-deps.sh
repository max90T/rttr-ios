#!/usr/bin/env bash
# Builds the third-party dependencies of RttR for iPadOS (iphoneos + iphonesimulator, arm64)
# as static libraries into deps/<sdk>/{include,lib} and bundles them as deps/xcframeworks/*.xcframework.
#
# Usage: ios/build-deps.sh [all | lua miniupnpc samplerate sdl2 sdl2_mixer boost gl4es xz innoextract ...]

set -euo pipefail
source "$(dirname "$0")/common.sh"

build_lua() {
    local src
    src="$(fetch_source "${DEP_LUA}")"
    for sdk in "${IOS_SDKS[@]}"; do
        cmake_dep lua "${IOS_DIR}/lua" "${sdk}" -DLUA_SOURCE_DIR="${src}"
    done
    make_xcframework liblua52.a
}

build_miniupnpc() {
    local src
    src="$(fetch_source "${DEP_MINIUPNPC}")"
    for sdk in "${IOS_SDKS[@]}"; do
        cmake_dep miniupnpc "${src}" "${sdk}" \
            -DUPNPC_BUILD_STATIC=ON -DUPNPC_BUILD_SHARED=OFF \
            -DUPNPC_BUILD_TESTS=OFF -DUPNPC_BUILD_SAMPLE=OFF
    done
    make_xcframework libminiupnpc.a
}

build_samplerate() {
    local src
    src="$(fetch_source "${DEP_SAMPLERATE}")"
    for sdk in "${IOS_SDKS[@]}"; do
        cmake_dep libsamplerate "${src}" "${sdk}" \
            -DBUILD_TESTING=OFF -DLIBSAMPLERATE_EXAMPLES=OFF -DLIBSAMPLERATE_INSTALL=ON
    done
    make_xcframework libsamplerate.a
}

# apply_patch <source dir> <patch file>: applies the patch once (source dirs are reused between runs)
apply_patch() {
    if patch -d "$1" -p1 -R --dry-run -s -f <"$2" >/dev/null 2>&1; then
        return
    fi
    log "Applying $(basename "$2")"
    patch -d "$1" -p1 -N -s <"$2" || die "Patch $2 does not apply"
}

build_xz() {
    local src
    src="$(fetch_source "${DEP_XZ}")"
    # Only liblzma (innoextract needs it to read LZMA streams), no command line tools
    for sdk in "${IOS_SDKS[@]}"; do
        cmake_dep xz "${src}" "${sdk}" \
            -DXZ_TOOL_XZ=OFF -DXZ_TOOL_XZDEC=OFF -DXZ_TOOL_LZMADEC=OFF -DXZ_TOOL_LZMAINFO=OFF \
            -DXZ_TOOL_SYMLINKS=OFF -DXZ_TOOL_SCRIPTS=OFF -DXZ_DOC=OFF -DXZ_NLS=OFF -DXZ_SMALL=ON \
            -DXZ_THREADS=no
    done
    make_xcframework liblzma.a
}

build_innoextract() {
    local src
    src="$(fetch_source "${DEP_INNOEXTRACT}")"
    for sdk in "${IOS_SDKS[@]}"; do
        cmake_dep innoextract "${IOS_DIR}/innoextract" "${sdk}" -DINNOEXTRACT_SOURCE_DIR="${src}"
    done
    make_xcframework libinnoextract.a
}

build_sdl2() {
    local src
    src="$(fetch_source "${DEP_SDL2}")"
    apply_patch "${src}" "${IOS_DIR}/sdl2/uikit-windowscene.patch"
    apply_patch "${src}" "${IOS_DIR}/sdl2/uikit-scene-orientation.patch"
    apply_patch "${src}" "${IOS_DIR}/sdl2/uikit-home-indicator-bottom-edge.patch"
    apply_patch "${src}" "${IOS_DIR}/sdl2/uikit-defer-top-edge.patch"
    apply_patch "${src}" "${IOS_DIR}/sdl2/coreaudio-session-background.patch"
    apply_patch "${src}" "${IOS_DIR}/sdl2/uikit-preferred-frame-rate.patch"
    apply_patch "${src}" "${IOS_DIR}/sdl2/uikit-textinput-performance.patch"
    apply_patch "${src}" "${IOS_DIR}/sdl2/uikit-hardware-keyboard-text.patch"
    for sdk in "${IOS_SDKS[@]}"; do
        cmake_dep SDL2 "${src}" "${sdk}" \
            -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF
    done
    make_xcframework libSDL2.a
    make_xcframework libSDL2main.a
}

build_sdl2_mixer() {
    local src
    src="$(fetch_source "${DEP_SDL2_MIXER}")"
    # Only codecs that need no external libraries: WAV, OGG (stb_vorbis), MIDI (Timidity)
    for sdk in "${IOS_SDKS[@]}"; do
        cmake_dep SDL2_mixer "${src}" "${sdk}" \
            -DSDL2MIXER_VENDORED=OFF -DSDL2MIXER_SAMPLES=OFF -DSDL2MIXER_DEPS_SHARED=OFF \
            -DSDL2MIXER_WAVE=ON -DSDL2MIXER_VORBIS=STB \
            -DSDL2MIXER_MIDI=ON -DSDL2MIXER_MIDI_TIMIDITY=ON -DSDL2MIXER_MIDI_FLUIDSYNTH=OFF -DSDL2MIXER_MIDI_NATIVE=OFF \
            -DSDL2MIXER_FLAC=OFF -DSDL2MIXER_MOD=OFF -DSDL2MIXER_MP3=OFF -DSDL2MIXER_OPUS=OFF \
            -DSDL2MIXER_WAVPACK=OFF -DSDL2MIXER_GME=OFF
    done
    make_xcframework libSDL2_mixer.a
}

build_boost() {
    local src
    src="$(fetch_source "${DEP_BOOST}")"
    local libs=(filesystem iostreams locale program_options nowide test)
    if [[ ! -x "${src}/b2" ]]; then
        log "Bootstrapping b2 (host tool)"
        (cd "${src}" && ./bootstrap.sh >"${LOG_DIR}/boost-bootstrap.log" 2>&1)
    fi
    for sdk in "${IOS_SDKS[@]}"; do
        local target="arm64-apple-ios${IOS_DEPLOYMENT_TARGET}"
        [[ "${sdk}" == iphonesimulator ]] && target="${target}-simulator"
        local sysroot
        sysroot="$(sdk_path "${sdk}")"
        local jam="${DEPS_BUILD_DIR}/boost-${sdk}.jam"
        mkdir -p "${DEPS_BUILD_DIR}"
        cat >"${jam}" <<EOF
using clang : ${sdk} : $(xcrun --sdk "${sdk}" --find clang++) :
    <compileflags>"-target ${target}" <compileflags>"-isysroot ${sysroot}"
    <linkflags>"-target ${target}" <linkflags>"-isysroot ${sysroot}"
    <archiver>$(xcrun --sdk "${sdk}" --find ar)
    <ranlib>$(xcrun --sdk "${sdk}" --find ranlib) ;
EOF
        local with=()
        for l in "${libs[@]}"; do with+=("--with-${l}"); done
        log "Building Boost for ${sdk}"
        # b2 does not cope well with spaces in paths ("Mobile Documents"), so pass relative paths
        (
            cd "${src}"
            local rel_build rel_prefix rel_jam
            rel_build="$(python3 -c 'import os,sys;print(os.path.relpath(sys.argv[1]))' "${DEPS_BUILD_DIR}/boost-${sdk}")"
            rel_prefix="$(python3 -c 'import os,sys;print(os.path.relpath(sys.argv[1]))' "${DEPS_DIR}/${sdk}")"
            rel_jam="$(python3 -c 'import os,sys;print(os.path.relpath(sys.argv[1]))' "${jam}")"
            ./b2 -j"${JOBS}" -q \
                --user-config="${rel_jam}" --build-dir="${rel_build}" --prefix="${rel_prefix}" \
                toolset="clang-${sdk}" target-os=iphone architecture=arm address-model=64 \
                binary-format=mach-o abi=aapcs \
                link=static runtime-link=shared threading=multi variant=release cxxstd=17 \
                boost.locale.icu=off boost.locale.iconv=on boost.locale.posix=on \
                -sNO_LZMA=1 -sNO_ZSTD=1 \
                "${with[@]}" install
        )
    done
    local l
    for l in "${DEPS_DIR}/iphoneos/lib/"libboost_*.a; do
        make_xcframework "$(basename "${l}")"
    done
}

build_gl4es() {
    local src
    src="$(fetch_source "${DEP_GL4ES}")"
    # Static gl4es on top of Apple's OpenGLES.framework; the GL context comes from SDL2
    for sdk in "${IOS_SDKS[@]}"; do
        cmake_dep gl4es "${src}" "${sdk}" \
            -DNOX11=ON -DNOEGL=ON -DSTATICLIB=ON -DNO_LOADER=ON -DNO_INIT_CONSTRUCTOR=ON -DUSE_CLOCK=ON \
            -DCMAKE_C_FLAGS="-include \"${IOS_DIR}/gl4es/apple_alias.h\""
        # gl4es writes its library into <source>/lib and only installs the shared variant,
        # so install the static one manually (before the next SDK overwrites it)
        mkdir -p "${DEPS_DIR}/${sdk}/lib" "${DEPS_DIR}/${sdk}/include/gl4es"
        mv "${src}/lib/libGL.a" "${DEPS_DIR}/${sdk}/lib/libgl4es.a"
        cp "${src}/include/gl4esinit.h" "${src}/include/gl4eshint.h" "${DEPS_DIR}/${sdk}/include/gl4es/"
    done
    make_xcframework libgl4es.a
}

ALL=(lua miniupnpc samplerate sdl2 sdl2_mixer boost gl4es xz innoextract)
targets=("$@")
[[ ${#targets[@]} -eq 0 || "${targets[0]}" == all ]] && targets=("${ALL[@]}")

mkdir -p "${LOG_DIR}"
for t in "${targets[@]}"; do
    declare -F "build_${t}" >/dev/null || die "Unknown dependency '${t}'. Known: ${ALL[*]}"
    log "Building ${t} (log: build/logs/deps-${t}.log)"
    # Not inside "if": bash ignores set -e in conditional contexts, even in subshells
    set +e
    ("build_${t}") >"${LOG_DIR}/deps-${t}.log" 2>&1
    rc=$?
    set -e
    if [[ ${rc} -ne 0 ]]; then
        tail -30 "${LOG_DIR}/deps-${t}.log" >&2
        die "Building ${t} failed, see build/logs/deps-${t}.log"
    fi
done
log "Done: ${targets[*]}"
