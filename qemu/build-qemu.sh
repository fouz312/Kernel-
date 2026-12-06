#!/usr/bin/env bash
# Compiles QEMU (aarch64 system emulator + qemu-img) for Android.
# usage: bash qemu/build-qemu.sh <downloads-dir> <work-dir>
# Result: <work-dir>/dist/libqemu-system-aarch64.so and libqemu-img.so
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$HERE/lib.sh"
# shellcheck disable=SC1091
source "$HERE/../config/os.env"

if [ "$#" -ne 2 ]; then
  echo "usage: bash qemu/build-qemu.sh <downloads-dir> <work-dir>" >&2
  exit 2
fi
DL="$(cd "$1" && pwd)"
mkdir -p "$2"
WORK="$(cd "$2" && pwd)"
export WORK
# shellcheck disable=SC1091
source "$HERE/ndk-env.sh"

SRC="$WORK/src"
BUILD="$WORK/build-qemu"
DIST="$WORK/dist"
mkdir -p "$SRC" "$DIST"
rm -rf "$BUILD"
mkdir -p "$BUILD"

QSRC="$(extract_tarball "$DL/qemu-${QEMU_VERSION}.tar.xz" "$SRC")"

echo "::group::configure QEMU $QEMU_VERSION"
cd "$BUILD"
if ! "$QSRC/configure" \
    --cross-prefix="$CROSSBIN/${TRIPLE}-" \
    --cpu=aarch64 \
    --target-list=aarch64-softmmu \
    --with-coroutine=sigaltstack \
    --enable-slirp \
    --disable-kvm --disable-docs --disable-guest-agent \
    --disable-gtk --disable-sdl --disable-curses --disable-opengl \
    --disable-capstone --disable-werror --disable-debug-info \
    --disable-linux-aio --disable-linux-io-uring \
    --extra-cflags="-O2 -fPIC" \
    --extra-ldflags="-Wl,-z,max-page-size=16384"; then
  echo "::error::QEMU configure failed. Last lines of config.log:"
  tail -n 80 "$BUILD/config.log" 2>/dev/null || true
  exit 1
fi
echo "::endgroup::"

echo "::group::compile QEMU (the long step)"
ninja -C "$BUILD" qemu-system-aarch64 qemu-img
echo "::endgroup::"

echo "::group::collect"
cp "$BUILD/qemu-system-aarch64" "$DIST/libqemu-system-aarch64.so"
cp "$BUILD/qemu-img" "$DIST/libqemu-img.so"
"$STRIP" --strip-unneeded "$DIST/libqemu-system-aarch64.so" "$DIST/libqemu-img.so"
ls -lh "$DIST"
echo "::endgroup::"
