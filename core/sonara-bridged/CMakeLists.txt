cmake_minimum_required(VERSION 3.16)
project(sonara-bridged LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(WL REQUIRED IMPORTED_TARGET wayland-client)
pkg_check_modules(SD REQUIRED IMPORTED_TARGET libsystemd)
pkg_check_modules(PA REQUIRED IMPORTED_TARGET libpulse)
pkg_check_modules(SQL3 REQUIRED IMPORTED_TARGET sqlite3)
pkg_check_modules(JSON REQUIRED IMPORTED_TARGET nlohmann_json)

find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)
if(EXISTS "/usr/share/wlr-protocols/unstable/wlr-screencopy-unstable-v1.xml")
  set(SC_XML "/usr/share/wlr-protocols/unstable/wlr-screencopy-unstable-v1.xml")
else()
  set(SC_XML "${CMAKE_CURRENT_SOURCE_DIR}/protocols/wlr-screencopy-unstable-v1.xml")
endif()
set(SC_HDR "${CMAKE_CURRENT_BINARY_DIR}/wlr-screencopy-unstable-v1-client-protocol.h")
set(SC_SRC "${CMAKE_CURRENT_BINARY_DIR}/wlr-screencopy-unstable-v1-protocol.c")

add_custom_command(
    OUTPUT "${SC_HDR}" "${SC_SRC}"
    COMMAND "${WAYLAND_SCANNER}" client-header "${SC_XML}" "${SC_HDR}"
    COMMAND "${WAYLAND_SCANNER}" private-code "${SC_XML}" "${SC_SRC}"
    DEPENDS "${SC_XML}"
)

add_executable(sonara-bridged
    src/main.cpp
    src/audio_pulse.cpp
    src/sys_dbus.cpp
    src/hypr_ipc.cpp
    src/ambi_engine.cpp
    src/content_store.cpp
    "${SC_SRC}"
)

target_include_directories(sonara-bridged PRIVATE src "${CMAKE_CURRENT_BINARY_DIR}")
target_compile_options(sonara-bridged PRIVATE -O2 -Wall -Wextra)
target_link_libraries(sonara-bridged PRIVATE
    PkgConfig::WL
    PkgConfig::SD
    PkgConfig::PA
    PkgConfig::SQL3
    PkgConfig::JSON
    pthread
)
