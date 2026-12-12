#!/usr/bin/env bash
# Xcode "Run Script" build phase of the RttR app target (runs before "Compile Sources").
#
# Builds s25client with CMake + Ninja for the SDK Xcode is building for and writes the linker inputs
# (static libraries, frameworks) to build/<dir>/rttr-link.rsp. The app links them via
# OTHER_LDFLAGS = @rttr-link.rsp (see ios/RttRApp.xcconfig), read by clang at link time.
#
# Can also be run by hand: ios/xcode-build-rttr.sh <iphonesimulator|iphoneos>

set -euo pipefail
source "$(dirname "$0")/common.sh"

sdk="${1:-${PLATFORM_NAME:-}}"
case "${sdk}" in
    iphonesimulator) target=sim bdir=ios-sim ;;
    iphoneos) target=device bdir=ios-device ;;
    *) die "Unsupported platform '${sdk}' (expected iphonesimulator or iphoneos)" ;;
esac
build_dir="${REPO_DIR}/build/${bdir}"
mkdir -p "${LOG_DIR}"

# Run CMake/Ninja without Xcode's build environment (SDKROOT, *_DEPLOYMENT_TARGET, ...), which would
# interfere with the toolchain file. Keep DEVELOPER_DIR so the same Xcode is used.
clean_env=(env -i HOME="${HOME}" PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    TERM=dumb ${DEVELOPER_DIR:+DEVELOPER_DIR="${DEVELOPER_DIR}"})

# Reconfigure when ios/upstream-revision.txt changed since the last configure (hash and version are baked in by CMake)
cached_revision="$(sed -n 's/^RTTR_REVISION:[A-Z]*=//p' "${build_dir}/CMakeCache.txt" 2>/dev/null || true)"
cached_version="$(sed -n 's/^RTTR_VERSION:[A-Z]*=//p' "${build_dir}/CMakeCache.txt" 2>/dev/null || true)"
expected_version="$(upstream_version)"

# CMake caches the SDK libraries it found (libiconv.tbd, ...) with the versioned SDK path, e.g. iPhoneSimulator27.1.sdk.
# After an Xcode update that directory is gone ("missing and no known rule to make it"), so drop the cache to find them again.
if [[ -f "${build_dir}/CMakeCache.txt" ]]; then
    while IFS= read -r cached_sdk; do
        if [[ ! -d "${cached_sdk}" ]]; then
            log "SDK ${cached_sdk##*/} no longer exists, resetting the CMake cache of ${bdir}"
            rm -f "${build_dir}/CMakeCache.txt"
            break
        fi
    done < <(grep -o '/[^;=\[]*/SDKs/iPhone[A-Za-z]*[0-9.]*\.sdk' "${build_dir}/CMakeCache.txt" | sort -u)
fi

# Build directories configured before the touch UI option existed need RTTR_TOUCH_UI=ON
touch_ui_on=true
grep -q '^RTTR_TOUCH_UI:BOOL=ON$' "${build_dir}/CMakeCache.txt" 2>/dev/null || touch_ui_on=false

if [[ ! -f "${build_dir}/CMakeCache.txt" || ! -f "${build_dir}/build.ninja" || "${cached_revision}" != "$(upstream_revision)" || ( -n "${expected_version}" && "${cached_version}" != "${expected_version}" ) ]] \
    || ! ${touch_ui_on}; then
    log "Configuring ${bdir} (log: build/logs/configure-${target}.log)"
    "${clean_env[@]}" "${IOS_DIR}/configure-rttr.sh" "${target}" >"${LOG_DIR}/configure-${target}.log" 2>&1 \
        || die "CMake configure failed, see build/logs/configure-${target}.log"
fi

log "Building s25client for ${sdk} (log: build/logs/xcode-ninja-${target}.log)"
if ! "${clean_env[@]}" ninja -C "${build_dir}" s25client translations >"${LOG_DIR}/xcode-ninja-${target}.log" 2>&1; then
    # Show the compiler errors in Xcode's issue navigator
    grep -E "error:|FAILED:" "${LOG_DIR}/xcode-ninja-${target}.log" >&2 || true
    die "Ninja build failed, see build/logs/xcode-ninja-${target}.log"
fi

# Turn the link command of the s25client executable into a response file for the app:
# keep objects, libraries and frameworks, drop compiler flags, the output and SDL2main (its main()
# would clash with the app's @main).
link_cmd="$("${clean_env[@]}" ninja -C "${build_dir}" -t commands s25client | tail -n 1)"
rsp="${build_dir}/rttr-link.rsp"
/usr/bin/python3 -I - "${build_dir}" "${rsp}" "${link_cmd}" <<'EOF'
import os, shlex, sys

build_dir, rsp, cmd = sys.argv[1:4]
args = shlex.split(cmd)
out = []
i = 0
while i < len(args):
    arg = args[i]
    i += 1
    if arg in ("-o", "-arch", "-isysroot"):
        i += 1  # skip value
    elif arg.startswith("-Wl,-framework,") or arg.startswith("-Wl,-weak_framework,") or arg.startswith("-l"):
        out.append(arg)
    elif arg.endswith((".o", ".a", ".tbd")):
        if os.path.basename(arg) == "libSDL2main.a":
            continue
        out.append(os.path.normpath(os.path.join(build_dir, arg)))
content = "".join('"%s"\n' % a.replace('"', '\\"') for a in out)
if not any(a.endswith("s25client.cpp.o") for a in out):
    sys.exit("error: s25client.cpp.o missing in link command")
old = open(rsp).read() if os.path.exists(rsp) else None
if content != old:
    with open(rsp, "w") as f:
        f.write(content)
EOF
log "Linker inputs: ${rsp#"${REPO_DIR}/"}"
