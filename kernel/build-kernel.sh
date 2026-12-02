#!/usr/bin/env bash
# Cross-compile the aarch64 kernel for the QEMU "virt" machine.
# usage: bash kernel/build-kernel.sh <kernel-source-dir> <output-dir>
# env:   CONFIG_ONLY=1  -> stop after the config is made and verified (fast)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(dirname "$HERE")"
# shellcheck disable=SC1091
source "$ROOT/config/os.env"

if [ "$#" -ne 2 ]; then
  echo "usage: bash kernel/build-kernel.sh <kernel-source-dir> <output-dir>" >&2
  exit 2
fi
SRC="$(cd "$1" && pwd)"
mkdir -p "$2"
OUT="$(cd "$2" && pwd)"
BUILD="$OUT/build"
DIST="$OUT/dist"
mkdir -p "$BUILD" "$DIST"

export ARCH=arm64
export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
export KBUILD_BUILD_USER="$OS_ID"
export KBUILD_BUILD_HOST="github-actions"
CONFIG_ONLY="${CONFIG_ONLY:-0}"

MAKE=(make -C "$SRC" "O=$BUILD" "-j$(nproc)")

echo "::group::1/5 defconfig"
"${MAKE[@]}" defconfig
echo "::endgroup::"

echo "::group::2/5 merge virt.config + our fragment, apply branding"
cat "$SRC/arch/arm64/configs/virt.config" "$HERE/os.fragment" >> "$BUILD/.config"
bash "$SRC/scripts/config" --file "$BUILD/.config" \
  --set-str LOCALVERSION "-$OS_ID" \
  --set-str DEFAULT_HOSTNAME "$OS_ID"
"${MAKE[@]}" olddefconfig
echo "::endgroup::"

echo "::group::3/5 verify config"
bash "$HERE/verify-config.sh" "$BUILD/.config" "$HERE/os.fragment"
echo "::endgroup::"

if [ "$CONFIG_ONLY" = "1" ]; then
  cp "$BUILD/.config" "$DIST/kernel-config"
  echo "CONFIG_ONLY=1: stopping before the compile."
  exit 0
fi

CC_ARG=()
if command -v ccache >/dev/null 2>&1; then
  ccache -M 3G >/dev/null 2>&1 || true
  CC_ARG=("CC=ccache ${CROSS_COMPILE}gcc")
fi

echo "::group::4/5 compile Image + modules (this is the long step)"
"${MAKE[@]}" ${CC_ARG[@]+"${CC_ARG[@]}"} Image modules
echo "::endgroup::"

echo "::group::5/5 collect outputs"
rm -rf "$OUT/mods"
"${MAKE[@]}" modules_install INSTALL_MOD_PATH="$OUT/mods" INSTALL_MOD_STRIP=1
rm -f "$OUT"/mods/lib/modules/*/build "$OUT"/mods/lib/modules/*/source

REL="$(make -s -C "$SRC" "O=$BUILD" kernelrelease)"
cp "$BUILD/arch/arm64/boot/Image" "$DIST/Image"
cp "$BUILD/.config" "$DIST/kernel-config"
echo "$REL" > "$DIST/kernel-release.txt"
tar -C "$OUT/mods" -cf - . | zstd -12 -T0 -q -o "$DIST/modules.tar.zst"
( cd "$DIST" && sha256sum Image kernel-config kernel-release.txt modules.tar.zst > SHA256SUMS )
echo "::endgroup::"

echo "Kernel release: $REL"
ls -lh "$DIST"
