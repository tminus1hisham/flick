cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "main.cpp"
  "pip.cpp"
  "placement.cpp"
  "supervisor.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Torrent streaming (design/windows-torrents.md): libtorrent from vcpkg, built with
#   vcpkg install libtorrent:x64-windows-static-md
# in $VCPKG_ROOT (default C:/src/vcpkg). Its own library: libtorrent and boost need exceptions and warnings off,
# unlike apply_standard_settings.
if(DEFINED ENV{VCPKG_ROOT})
  set(FLICK_VCPKG "$ENV{VCPKG_ROOT}")
else()
  set(FLICK_VCPKG "C:/src/vcpkg")
endif()
list(APPEND CMAKE_PREFIX_PATH "${FLICK_VCPKG}/installed/x64-windows-static-md")
find_package(LibtorrentRasterbar CONFIG REQUIRED)
add_library(flick_torrents STATIC "torrents.cpp")
target_compile_features(flick_torrents PUBLIC cxx_std_17)
target_compile_options(flick_torrents PRIVATE /EHsc /bigobj)
target_compile_definitions(flick_torrents PRIVATE "NOMINMAX" "WIN32_LEAN_AND_MEAN")
target_link_libraries(flick_torrents PRIVATE flutter flutter_wrapper_app LibtorrentRasterbar::torrent-rasterbar)
target_include_directories(flick_torrents PRIVATE "${CMAKE_SOURCE_DIR}")
target_link_libraries(${BINARY_NAME} PRIVATE flick_torrents)

# System Media Transport Controls (C++/WinRT from the Windows SDK). Its own library like
# flick_torrents: C++/WinRT throws exceptions, which apply_standard_settings turns off.
add_library(flick_media STATIC "media.cpp")
target_compile_features(flick_media PUBLIC cxx_std_17)
target_compile_options(flick_media PRIVATE /EHsc /W4)
target_compile_definitions(flick_media PRIVATE "NOMINMAX" "WIN32_LEAN_AND_MEAN")
target_link_libraries(flick_media PRIVATE flutter flutter_wrapper_app "windowsapp.lib")
target_include_directories(flick_media PRIVATE "${CMAKE_SOURCE_DIR}")
target_link_libraries(${BINARY_NAME} PRIVATE flick_media)

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
