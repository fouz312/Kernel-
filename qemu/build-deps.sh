#!/usr/bin/env bash
# Builds the libraries QEMU needs (zlib, libffi, pcre2, glib, pixman, libslirp)
# for Android, as static libraries, into <work-dir>/prefix.
# A library that is already built (stamp file) is skipped, so the result can be cached.
# usage: bash qemu/build-deps.sh <downloads-dir> <work-dir>
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck disable=SC1091
source "$HERE/lib.sh"

if [ "$#" -ne 2 ]; then
  echo "usage: bash qemu/build-deps.sh <downloads-dir> <work-dir>" >&2
  exit 2
fi
DL="$(cd "$1" && pwd)"
mkdir -p "$2"
WORK="$(cd "$2" && pwd)"
export WORK
# shellcheck disable=SC1091
source "$HERE/../config/os.env"
# shellcheck disable=SC1091
source "$HERE/ndk-env.sh"

SRC="$WORK/src"
BLD="$WORK/build"
JOBS="$(nproc)"
LOCK="$HERE/deps.lock"
mkdir -p "$SRC" "$BLD"

tarball() { echo "$DL/$(basename "$(lock_field "$LOCK" "$1" 3)")"; }
version() { lock_field "$LOCK" "$1" 2; }
stamp() { echo "$PREFIX/.built-$1-$(version "$1")"; }

MESON_COMMON=(--cross-file "$WORK/android-aarch64.ini" --prefix="$PREFIX" --libdir=lib
              --buildtype=release --default-library=static)

build_zlib() {
  [ -f "$(stamp zlib)" ] && { log "zlib already built"; return; }
  log "building zlib"
  local dir; dir="$(extract_tarball "$(tarball zlib)" "$SRC")"
  ( cd "$dir" && ./configure --prefix="$PREFIX" --static && make -j"$JOBS" && make install )
  touch "$(stamp zlib)"
}

build_libffi() {
  [ -f "$(stamp libffi)" ] && { log "libffi already built"; return; }
  log "building libffi"
  local dir; dir="$(extract_tarball "$(tarball libffi)" "$SRC")"
  ( cd "$dir" && ./configure --host=aarch64-linux-android --prefix="$PREFIX" --libdir="$PREFIX/lib" \
      --disable-shared --enable-static --with-pic --disable-docs \
    && make -j"$JOBS" && make install )
  touch "$(stamp libffi)"
}

build_pcre2() {
  [ -f "$(stamp pcre2)" ] && { log "pcre2 already built"; return; }
  log "building pcre2"
  local dir; dir="$(extract_tarball "$(tarball pcre2)" "$SRC")"
  ( cd "$dir" && ./configure --host=aarch64-linux-android --prefix="$PREFIX" --libdir="$PREFIX/lib" \
      --disable-shared --enable-static --with-pic --disable-jit \
      --enable-pcre2-8 --disable-pcre2-16 --disable-pcre2-32 \
      --disable-pcre2grep-libz --disable-pcre2grep-libbz2 --disable-pcre2test-libedit \
    && make -j"$JOBS" && make install )
  touch "$(stamp pcre2)"
}

build_glib() {
  [ -f "$(stamp glib)" ] && { log "glib already built"; return; }
  log "building glib"
  local dir; dir="$(extract_tarball "$(tarball glib)" "$SRC")"
  rm -rf "$BLD/glib"
  local opts
  mapfile -t opts < <(keep_known_options "$dir" \
    -Dtests=false -Dnls=disabled -Dlibmount=disabled -Dselinux=disabled -Dxattr=false \
    -Dman-pages=disabled -Dintrospection=disabled -Dsysprof=disabled -Dlibelf=disabled \
    -Dglib_debug=disabled -Dgtk_doc=false -Ddocumentation=false)
  meson setup "$BLD/glib" "$dir" "${MESON_COMMON[@]}" "${opts[@]}"
  meson compile -C "$BLD/glib" -j "$JOBS"
  meson install -C "$BLD/glib"
  touch "$(stamp glib)"
}

build_pixman() {
  [ -f "$(stamp pixman)" ] && { log "pixman already built"; return; }
  log "building pixman"
  local dir; dir="$(extract_tarball "$(tarball pixman)" "$SRC")"
  rm -rf "$BLD/pixman"
  local opts
  mapfile -t opts < <(keep_known_options "$dir" \
    -Dtests=disabled -Ddemos=disabled -Dgtk=disabled -Dlibpng=disabled -Dopenmp=disabled)
  meson setup "$BLD/pixman" "$dir" "${MESON_COMMON[@]}" "${opts[@]}"
  meson compile -C "$BLD/pixman" -j "$JOBS"
  meson install -C "$BLD/pixman"
  touch "$(stamp pixman)"
}

build_libslirp() {
  [ -f "$(stamp libslirp)" ] && { log "libslirp already built"; return; }
  log "building libslirp"
  local dir; dir="$(extract_tarball "$(tarball libslirp)" "$SRC")"
  rm -rf "$BLD/libslirp"
  meson setup "$BLD/libslirp" "$dir" "${MESON_COMMON[@]}"
  meson compile -C "$BLD/libslirp" -j "$JOBS"
  meson install -C "$BLD/libslirp"
  touch "$(stamp libslirp)"
}

echo "::group::zlib, libffi, pcre2"
build_zlib
build_libffi
build_pcre2
echo "::endgroup::"
echo "::group::glib"
build_glib
echo "::endgroup::"
echo "::group::pixman, libslirp"
build_pixman
build_libslirp
echo "::endgroup::"

log "checking that pkg-config can see every library"
for pc in zlib libffi libpcre2-8 glib-2.0 gio-2.0 gthread-2.0 gmodule-no-export-2.0 pixman-1 slirp; do
  if "$CROSSBIN/${TRIPLE}-pkg-config" --exists "$pc"; then
    echo "found: $pc $("$CROSSBIN/${TRIPLE}-pkg-config" --modversion "$pc")"
  else
    echo "ERROR: pkg-config cannot find $pc in $PREFIX" >&2
    exit 1
  fi
done
echo "All libraries are ready in $PREFIX"
