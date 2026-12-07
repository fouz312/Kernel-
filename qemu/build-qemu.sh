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

echo "::group::stand-in libraries (Android keeps rt, util and pthread inside libc)"
# QEMU's setup looks for libraries named rt, util and pthread. Android has no files
# with those names (their functions live in libc), so we give it tiny empty ones.
STUBDIR="$WORK/stubs"
mkdir -p "$STUBDIR"
printf 'int qemu_android_stub_unused;\n' > "$STUBDIR/stub.c"
"$CC" -c -fPIC -O2 -o "$STUBDIR/stub.o" "$STUBDIR/stub.c"
for lib in rt util pthread; do
  rm -f "$PREFIX/lib/lib$lib.a"
  "$AR" rcs "$PREFIX/lib/lib$lib.a" "$STUBDIR/stub.o"
done
ls -l "$PREFIX/lib"/lib{rt,util,pthread}.a
echo "::endgroup::"

echo "::group::Android compatibility file (shm_open and shm_unlink)"
# Android has no POSIX shared-memory calls. QEMU contains code that mentions them,
# so we declare them and provide versions that simply report "not supported".
# (Nothing we use calls them.)
cat > "$STUBDIR/android-compat.h" <<'HDR'
#ifndef ANDROID_COMPAT_H
#define ANDROID_COMPAT_H
#include <sys/types.h>
int shm_open(const char *name, int oflag, mode_t mode);
int shm_unlink(const char *name);
#endif
HDR
cat > "$STUBDIR/android-compat.c" <<'SRC'
#include <errno.h>
#include <sys/types.h>
int shm_open(const char *name, int oflag, mode_t mode)
{
    (void)name; (void)oflag; (void)mode;
    errno = ENOSYS;
    return -1;
}
int shm_unlink(const char *name)
{
    (void)name;
    errno = ENOSYS;
    return -1;
}
SRC
"$CC" -c -fPIC -O2 -o "$STUBDIR/android-compat.o" "$STUBDIR/android-compat.c"
ls -l "$STUBDIR"/android-compat.*
echo "::endgroup::"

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
    --disable-vhost-user --disable-vhost-user-blk-server --disable-vhost-kernel \
    --disable-vhost-net --disable-vhost-crypto --disable-vhost-vdpa \
    --disable-vduse-blk-export --disable-virtfs \
    --extra-cflags="-O2 -fPIC -include $STUBDIR/android-compat.h" \
    --extra-ldflags="-Wl,-z,max-page-size=16384 $STUBDIR/android-compat.o"; then
  echo "::error::QEMU configure failed."
  echo "---- lines that say ERROR in config.log:"
  grep -n "ERROR" "$BUILD/config.log" 2>/dev/null | tail -n 30 || true
  echo "---- end of meson-log.txt:"
  tail -n 40 "$BUILD/meson-logs/meson-log.txt" 2>/dev/null || true
  exit 1
fi
echo "::endgroup::"

echo "::group::compile QEMU (the long step)"
mkdir -p "$WORK/logs"
NINJA_LOG="$WORK/logs/ninja.log"
set +e
# -k 0 = keep going after a failure, so one run shows every problem, not just the first
ninja -k 0 -C "$BUILD" qemu-system-aarch64 qemu-img 2>&1 | tee "$NINJA_LOG"
status="${PIPESTATUS[0]}"
set -e
echo "::endgroup::"
if [ "$status" -ne 0 ]; then
  echo "::error::QEMU compile failed. Every command that failed, with its error lines:"
  grep -n -E "^FAILED:|error:|undefined (symbol|reference)" "$NINJA_LOG" | head -n 80 || true
  echo "---- last 25 lines of the build:"
  tail -n 25 "$NINJA_LOG"
  exit 1
fi

echo "::group::collect"
cp "$BUILD/qemu-system-aarch64" "$DIST/libqemu-system-aarch64.so"
cp "$BUILD/qemu-img" "$DIST/libqemu-img.so"
"$STRIP" --strip-unneeded "$DIST/libqemu-system-aarch64.so" "$DIST/libqemu-img.so"
ls -lh "$DIST"
echo "::endgroup::"
