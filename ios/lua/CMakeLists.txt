# Minimal CMake build for Lua 5.2 as a static library (Lua itself only ships Makefiles).
# Configure with -DLUA_SOURCE_DIR=<extracted lua-5.2.x>.

cmake_minimum_required(VERSION 3.20)
project(lua52 C)

if(NOT LUA_SOURCE_DIR)
    message(FATAL_ERROR "Set LUA_SOURCE_DIR to the extracted Lua source folder")
endif()

file(GLOB LUA_SRC ${LUA_SOURCE_DIR}/src/*.c)
list(REMOVE_ITEM LUA_SRC ${LUA_SOURCE_DIR}/src/lua.c ${LUA_SOURCE_DIR}/src/luac.c)

add_library(lua52 STATIC ${LUA_SRC})
target_include_directories(lua52 PUBLIC ${LUA_SOURCE_DIR}/src)
# What LUA_USE_MACOSX would enable, minus dlopen (not allowed on iOS) and popen (unavailable on iOS)
target_compile_definitions(lua52 PRIVATE
    LUA_COMPAT_ALL
    LUA_USE_MKSTEMP
    LUA_USE_ULONGJMP
    LUA_USE_GMTIME_R
    LUA_USE_STRTODHEX
    LUA_USE_AFORMAT
    LUA_USE_LONGLONG
)
# system() is unavailable on iOS, os.execute just reports failure there
set_source_files_properties(${LUA_SOURCE_DIR}/src/loslib.c PROPERTIES
    COMPILE_OPTIONS "-include;${CMAKE_CURRENT_SOURCE_DIR}/ios_no_system.h")

install(TARGETS lua52 ARCHIVE DESTINATION lib)
install(FILES
    ${LUA_SOURCE_DIR}/src/lua.h
    ${LUA_SOURCE_DIR}/src/luaconf.h
    ${LUA_SOURCE_DIR}/src/lualib.h
    ${LUA_SOURCE_DIR}/src/lauxlib.h
    ${LUA_SOURCE_DIR}/src/lua.hpp
    DESTINATION include)
