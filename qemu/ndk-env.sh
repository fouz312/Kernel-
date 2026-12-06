#!/usr/bin/env bash
# Sets up the Android NDK compiler for the build scripts. This file is sourced.
# needs: WORK (absolute path), NDK_VERSION, ANDROID_API
# the NDK folder is NDK_DIR if set, else $ANDROID_SDK_ROOT/ndk/$NDK_VERSION
: "${WORK:?WORK must be set}"
: "${NDK_VERSION:?NDK_VERSION must be set}"
: "${ANDROID_API:?ANDROID_API must be set}"

if [ -n "${NDK_DIR:-}" ]; then
  NDK="$NDK_DIR"
elif [ -d "${ANDROID_SDK_ROOT:-/nonexistent}/ndk/$NDK_VERSION" ]; then
  NDK="$ANDROID_SDK_ROOT/ndk/$NDK_VERSION"
else
  echo "ERROR: Android NDK $NDK_VERSION not found" >&2
  return 1
fi
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64"
TRIPLE=aarch64-linux-android
CC_BIN="$TOOLCHAIN/bin/${TRIPLE}${ANDROID_API}-clang"
if [ ! -x "$CC_BIN" ]; then
  echo "ERROR: compiler not found: $CC_BIN" >&2
  return 1
fi

PREFIX="$WORK/prefix"
CROSSBIN="$WORK/crossbin"
mkdir -p "$PREFIX/lib/pkgconfig" "$CROSSBIN"

# Small launcher scripts so tools whose names are "<prefix>-gcc", "<prefix>-ar" ... work.
mkwrap() { # <name> <real program>
  printf '#!/bin/sh\nexec "%s" "$@"\n' "$2" > "$CROSSBIN/$1"
  chmod +x "$CROSSBIN/$1"
}
mkwrap "${TRIPLE}-gcc" "$CC_BIN"
mkwrap "${TRIPLE}-clang" "$CC_BIN"
mkwrap "${TRIPLE}-g++" "${CC_BIN}++"
mkwrap "${TRIPLE}-ar" "$TOOLCHAIN/bin/llvm-ar"
mkwrap "${TRIPLE}-nm" "$TOOLCHAIN/bin/llvm-nm"
mkwrap "${TRIPLE}-ranlib" "$TOOLCHAIN/bin/llvm-ranlib"
mkwrap "${TRIPLE}-strip" "$TOOLCHAIN/bin/llvm-strip"
mkwrap "${TRIPLE}-objcopy" "$TOOLCHAIN/bin/llvm-objcopy"
mkwrap "${TRIPLE}-readelf" "$TOOLCHAIN/bin/llvm-readelf"
mkwrap "${TRIPLE}-ld" "$TOOLCHAIN/bin/ld.lld"

# pkg-config that only looks inside our own library folder, and always asks for
# the static link line (so the libraries that glib needs are included).
cat > "$CROSSBIN/${TRIPLE}-pkg-config" <<PKG
#!/bin/sh
unset PKG_CONFIG_PATH
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig:$PREFIX/share/pkgconfig"
exec pkg-config --static "\$@"
PKG
chmod +x "$CROSSBIN/${TRIPLE}-pkg-config"

# Meson cross file (used for glib, pixman, libslirp)
cat > "$WORK/android-aarch64.ini" <<INI
[binaries]
c = '$CC_BIN'
cpp = '${CC_BIN}++'
ar = '$TOOLCHAIN/bin/llvm-ar'
strip = '$TOOLCHAIN/bin/llvm-strip'
pkg-config = '$CROSSBIN/${TRIPLE}-pkg-config'

[built-in options]
c_args = ['-O2', '-fPIC', '-I$PREFIX/include']
cpp_args = ['-O2', '-fPIC', '-I$PREFIX/include']
c_link_args = ['-L$PREFIX/lib', '-Wl,-z,max-page-size=16384']
cpp_link_args = ['-L$PREFIX/lib', '-Wl,-z,max-page-size=16384']

[host_machine]
system = 'android'
cpu_family = 'aarch64'
cpu = 'armv8-a'
endian = 'little'

[properties]
needs_exe_wrapper = true
INI

export CC="$CC_BIN" CXX="${CC_BIN}++"
export AR="$TOOLCHAIN/bin/llvm-ar" RANLIB="$TOOLCHAIN/bin/llvm-ranlib"
export STRIP="$TOOLCHAIN/bin/llvm-strip" NM="$TOOLCHAIN/bin/llvm-nm"
export READELF="$TOOLCHAIN/bin/llvm-readelf"
export CFLAGS="-O2 -fPIC -I$PREFIX/include"
export LDFLAGS="-L$PREFIX/lib -Wl,-z,max-page-size=16384"
echo "NDK: $NDK (compiler $(basename "$CC_BIN"))"
