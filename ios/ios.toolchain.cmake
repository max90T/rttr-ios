# CMake toolchain file for iPadOS (device and simulator), arm64 only.
#
# Usage:
#   cmake -G Ninja -DCMAKE_TOOLCHAIN_FILE=<repo>/ios/ios.toolchain.cmake -DRTTR_IOS_PLATFORM=SIMULATOR ...
#
# RTTR_IOS_PLATFORM:
#   OS        -> iphoneos SDK (real device)
#   SIMULATOR -> iphonesimulator SDK
#
# Libraries and headers are only searched in <repo>/deps/<sdk> and the selected SDK.
# Programs (e.g. msgfmt from gettext) are taken from the host.

set(RTTR_IOS_PLATFORM "SIMULATOR" CACHE STRING "Target platform: OS (device) or SIMULATOR")
set_property(CACHE RTTR_IOS_PLATFORM PROPERTY STRINGS OS SIMULATOR)
# try_compile projects re-read this file, so forward the selection to them
list(APPEND CMAKE_TRY_COMPILE_PLATFORM_VARIABLES RTTR_IOS_PLATFORM)

if(RTTR_IOS_PLATFORM STREQUAL "OS")
    set(RTTR_IOS_SDK iphoneos)
elseif(RTTR_IOS_PLATFORM STREQUAL "SIMULATOR")
    set(RTTR_IOS_SDK iphonesimulator)
else()
    message(FATAL_ERROR "Invalid RTTR_IOS_PLATFORM '${RTTR_IOS_PLATFORM}'. Use OS or SIMULATOR.")
endif()

set(CMAKE_SYSTEM_NAME iOS)
set(CMAKE_SYSTEM_PROCESSOR arm64)
set(CMAKE_OSX_SYSROOT ${RTTR_IOS_SDK} CACHE STRING "")
set(CMAKE_OSX_ARCHITECTURES arm64 CACHE STRING "")
set(CMAKE_OSX_DEPLOYMENT_TARGET "26.0" CACHE STRING "")

execute_process(COMMAND xcrun --sdk ${RTTR_IOS_SDK} --show-sdk-path
                OUTPUT_VARIABLE RTTR_IOS_SDK_PATH
                OUTPUT_STRIP_TRAILING_WHITESPACE
                COMMAND_ERROR_IS_FATAL ANY)

get_filename_component(_rttrIosRepoRoot "${CMAKE_CURRENT_LIST_DIR}/.." ABSOLUTE)
set(RTTR_IOS_DEPS_DIR "${_rttrIosRepoRoot}/deps/${RTTR_IOS_SDK}" CACHE PATH "Prebuilt dependencies for this SDK")

list(APPEND CMAKE_FIND_ROOT_PATH "${RTTR_IOS_DEPS_DIR}" "${RTTR_IOS_SDK_PATH}")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)
# Frameworks (OpenGLES, UIKit, ...) come from the SDK
set(CMAKE_FIND_FRAMEWORK LAST)

# CMake turns every iOS executable into an app bundle by default. The app bundle is built by the
# Xcode project (RttR.xcodeproj), so keep RttR's executables plain (their install rules expect that).
set(CMAKE_MACOSX_BUNDLE OFF CACHE BOOL "")

# Keep pkg-config away from the host's (Homebrew) packages
set(ENV{PKG_CONFIG_LIBDIR} "${RTTR_IOS_DEPS_DIR}/lib/pkgconfig")
set(ENV{PKG_CONFIG_PATH} "")
