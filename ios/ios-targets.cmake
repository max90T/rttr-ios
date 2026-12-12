# Included right after project(RttR) for iOS builds (CMAKE_PROJECT_RTTR_INCLUDE, set by ios/configure-rttr.sh).
#
# Predefines imported targets for the prebuilt dependencies in deps/<sdk>. RttR only creates these
# targets if they do not exist yet, so this needs no change to RttR's CMake files.

if(NOT RTTR_IOS_DEPS_DIR)
    message(FATAL_ERROR "ios-targets.cmake requires the iOS toolchain (ios/ios.toolchain.cmake)")
endif()

# SDL2: RttR's FindSDL2 links Cocoa on Apple platforms. The static iOS SDL2 needs these frameworks instead
# (taken from deps/<sdk>/lib/pkgconfig/sdl2.pc).
add_library(SDL2::SDL2 STATIC IMPORTED)
set_target_properties(SDL2::SDL2 PROPERTIES
    IMPORTED_LOCATION "${RTTR_IOS_DEPS_DIR}/lib/libSDL2.a"
    INTERFACE_INCLUDE_DIRECTORIES "${RTTR_IOS_DEPS_DIR}/include/SDL2"
    INTERFACE_LINK_LIBRARIES "-Wl,-framework,CoreVideo;-Wl,-framework,CoreAudio;-Wl,-framework,AudioToolbox;\
-Wl,-framework,AVFoundation;-Wl,-framework,CoreBluetooth;-Wl,-framework,CoreGraphics;-Wl,-framework,CoreMotion;\
-Wl,-framework,Foundation;-Wl,-weak_framework,GameController;-Wl,-framework,Metal;-Wl,-framework,OpenGLES;\
-Wl,-framework,QuartzCore;-Wl,-framework,UIKit;-Wl,-weak_framework,CoreHaptics"
)

# gl4es: the SDL2 video driver would fetch and build gl4es itself (target "GL"), which fails on Apple
# (no symbol aliases). Use the static library from ios/build-deps.sh, built with ios/gl4es/apple_alias.h.
add_library(GL STATIC IMPORTED)
set_target_properties(GL PROPERTIES
    IMPORTED_LOCATION "${RTTR_IOS_DEPS_DIR}/lib/libgl4es.a"
    INTERFACE_INCLUDE_DIRECTORIES "${RTTR_IOS_DEPS_DIR}/include/gl4es"
    INTERFACE_LINK_LIBRARIES "-Wl,-framework,OpenGLES"
)
