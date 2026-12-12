# Minimal CMake build of innoextract (https://constexpr.org/innoextract, zlib license) as a static library for iOS.
# Configure with -DINNOEXTRACT_SOURCE_DIR=<extracted innoextract source> and the iOS toolchain file.
#
# Contains everything but the command line parser (src/cli/main.cpp), plus RttRInstaller.cpp, a small C interface
# that the app calls. Needs Boost (filesystem, iostreams) and liblzma, both from deps/<sdk>.

cmake_minimum_required(VERSION 3.20)
project(innoextract CXX)

if(NOT INNOEXTRACT_SOURCE_DIR)
    message(FATAL_ERROR "Set INNOEXTRACT_SOURCE_DIR to the extracted innoextract source folder")
endif()
set(src ${INNOEXTRACT_SOURCE_DIR}/src)

file(GLOB INNOEXTRACT_SRC ${src}/cli/*.cpp ${src}/crypto/*.cpp ${src}/loader/*.cpp ${src}/setup/*.cpp
     ${src}/stream/*.cpp ${src}/util/*.cpp)
# main.cpp: command line parser; windows.cpp: Windows only; test.cpp: unit test support
list(REMOVE_ITEM INNOEXTRACT_SRC ${src}/cli/main.cpp ${src}/util/windows.cpp ${src}/util/test.cpp)

add_library(innoextract STATIC ${INNOEXTRACT_SRC} RttRInstaller.cpp)
set_target_properties(innoextract PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)
# configure.hpp: our own, instead of the one innoextract's CMake build would generate
target_include_directories(innoextract PRIVATE ${CMAKE_CURRENT_SOURCE_DIR} ${src})
target_include_directories(innoextract SYSTEM PRIVATE ${RTTR_IOS_DEPS_DIR}/include)
# iconv comes with the SDK
target_compile_definitions(innoextract PRIVATE _FILE_OFFSET_BITS=64)

install(TARGETS innoextract ARCHIVE DESTINATION lib)
install(FILES RttRInstaller.h DESTINATION include)
