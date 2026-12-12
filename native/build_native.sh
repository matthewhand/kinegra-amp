#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p native/build
# Isolated host proof; no writes to Android SDK or existing application.
# FLAC uses the pinned micro-flac C++ sources behind a C ABI bridge.
NDK="${ANDROID_NDK_ROOT:?Set ANDROID_NDK_ROOT}"
test -f "$NDK/source.properties"
test -x "$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android23-clang"
CXX_HOST=g++
CXX_ANDROID="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android23-clang++"
test -x "$CXX_ANDROID"
root="$(pwd)"
micro="$root/native/vendor/micro-flac"
c_sources=(native/tegra_codec.c native/minimp3_impl.c native/stb_vorbis_impl.c)
cxx_sources=(native/flac_bridge.cpp
  native/vendor/micro-flac/src/crc.cpp
  native/vendor/micro-flac/src/frame_header.cpp
  native/vendor/micro-flac/src/pcm_packing.cpp
  native/vendor/micro-flac/src/flac_decoder.cpp
  native/vendor/micro-flac/src/decorrelation.cpp
  native/vendor/micro-flac/src/lpc.cpp)
build_target() {
  local cc="$1" cxx="$2" shared="$3" output="$4" objdir="$5"
  shift 5
  mkdir -p "$objdir"
  local objects=()
  local source
  for source in "${c_sources[@]}"; do
    local target="$objdir/$(echo "$source" | tr / _).o"
    "$cc" -std=c11 -O2 -fPIC -Wall -Wextra -Wno-unused-function -Werror -I"$root/native" -c "$source" -o "$target"
    objects+=("$target")
  done
  for source in "${cxx_sources[@]}"; do
    local target="$objdir/$(echo "$source" | tr / _).o"
    "$cxx" -std=c++17 -O2 -fPIC -DMICRO_FLAC_DISABLE_OGG -I"$micro/include" -I"$micro/src" -c "$source" -o "$target"
    objects+=("$target")
  done
  "$cxx" -shared $shared -o "$output" "${objects[@]}" -lm
}
build_target cc "$CXX_HOST" "" native/build/libtegra_codec_host.so native/build/obj-host
build_target "$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android23-clang" "$CXX_ANDROID" \
  '-static-libstdc++ -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384' \
  native/build/libtegra_codec_arm64.so native/build/obj-android
echo "ARM64 HEADER"
readelf -h native/build/libtegra_codec_arm64.so | grep -E "Class:|Machine:|Type:"
sha256sum native/build/libtegra_codec_{host,arm64}.so
